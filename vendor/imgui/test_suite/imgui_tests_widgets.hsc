package imgui_test_suite

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import imgui_demo from "vendor:imgui/demo"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_widgets.cpp: Copyright (c) 2018-2026 Omar Cornut,
 * MIT license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. A test first skips
 * itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM) keep the branch for the version the port is of.
 */

// [SECTION] Helpers

/**
 * What every widget test needs: the window tests' sections (imgui_tests_core.hsc), and the IO queue it acts through.
 */
WIDGET_TESTS_PORTED :: WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED

/** *(TYPE*)(void*)storage = value: a value of a data type, written into a storage's first bytes. */
data_type_storage_set :: fn[TYPE](storage : ptr[mut imgui.ImGuiDataTypeStorage], value : TYPE) {
    #assert size_of(TYPE) <= 8
    cast[ptr[mut TYPE]](cast[rawptr](&storage.data))^ = value
}

/** *(TYPE*)(void*)storage: the value of a data type a storage holds. */
data_type_storage_get :: fn[TYPE](storage : ptr[imgui.ImGuiDataTypeStorage]) -> TYPE {
    #assert size_of(TYPE) <= 8
    return cast[ptr[TYPE]](cast[rawptr](&storage.data))^
}

/** GetSliderTestRanges(): the range the slider tests give each data type's widgets. */
get_slider_test_ranges :: fn(
    data_type : imgui.ImGuiDataType,
    min_p : ptr[mut imgui.ImGuiDataTypeStorage],
    max_p : ptr[mut imgui.ImGuiDataTypeStorage]
) {
    match data_type {
        case .S8 => {
            data_type_storage_set(min_p, cast[i8](-128))
            data_type_storage_set(max_p, cast[i8](127))
        }
        case .U8 => {
            data_type_storage_set(min_p, cast[u8](0))
            data_type_storage_set(max_p, cast[u8](255))
        }
        case .S16 => {
            data_type_storage_set(min_p, cast[i16](-32768))
            data_type_storage_set(max_p, cast[i16](32767))
        }
        case .U16 => {
            data_type_storage_set(min_p, cast[u16](0))
            data_type_storage_set(max_p, cast[u16](65535))
        }
        case .S32 => {
            data_type_storage_set(min_p, cast[i32](-2147483647 - 1) / 2)
            data_type_storage_set(max_p, cast[i32](2147483647) / 2)
        }
        case .U32 => {
            data_type_storage_set(min_p, cast[u32](0))
            data_type_storage_set(max_p, cast[u32](4294967295) / 2)
        }
        case .S64 => {
            data_type_storage_set(min_p, cast[i64](-9223372036854775807 - 1) / 2)
            data_type_storage_set(max_p, cast[i64](9223372036854775807) / 2)
        }
        case .U64 => {
            data_type_storage_set(min_p, cast[u64](0))
            data_type_storage_set(max_p, cast[u64](18446744073709551615) / 2)
        }
        /*
         * Floating point types do not use their min/max supported values because widgets may not be able to display
         * them due to lossy RoundScalarWithFormatT().
         */
        case .Float => {
            data_type_storage_set(min_p, cast[f32](-1000000000.0))
            data_type_storage_set(max_p, cast[f32](1000000000.0))
        }
        case .Double => {
            data_type_storage_set(min_p, cast[f64](-1000000000.0))
            data_type_storage_set(max_p, cast[f64](1000000000.0))
        }
        case _ => assert(false, "GetSliderTestRanges: not a number type")
    }
}

/** DragWrap(): where a value dragged past a wrapping range's end lands, wrapped into [v_min, v_max]. */
drag_wrap :: fn[TYPE](data_type : imgui.ImGuiDataType, v_cur : TYPE, v_min : TYPE, v_max : TYPE) -> TYPE {
    is_floating_point :: data_type == .Float || data_type == .Double
    range :: v_max - v_min + (if is_floating_point { cast[TYPE](0) } else { cast[TYPE](1) })
    offset := imgui.im_mod(cast[TYPE](v_cur - v_min), range)
    if offset < 0 {
        offset += range
    }
    return cast[TYPE](v_min + offset)
}

/** A byte of a buffer, or 0 past its end: a read the bounds checks can follow across calls. */
byte_at :: fn(buf : u8[], index : usize) -> u8 {
    if index < buf.count {
        return buf[index]
    }
    return 0
}

/** What the tab bar tests reach: tab bars and tab items, and the buttons and scrollbars around them. */
TAB_BAR_TESTS_PORTED :: WIDGET_TESTS_PORTED
    && imgui.WIDGETS_TAB_BAR_PORTED
    && imgui.WIDGETS_TAB_ITEM_PORTED
    && imgui.WIDGETS_MAIN_PORTED

/**
 * BeginTabItem(label, NULL, flags): a tab item with no close button.
 *
 * begin_tab_item's p_open is optional now: callers can pass null themselves, and this helper can go.
 */
begin_tab_item_no_close :: fn(
    g : ptr[mut imgui.ImGuiContext],
    label : string,
    flags : imgui.ImGuiTabItemFlags
) -> bool {
    return imgui.begin_tab_item(g, label, null, flags)
}

/** The name of a tab bar's tab n, or "" if it has no tab n. */
tab_name_at :: fn(tab_bar : ptr[mut imgui.ImGuiTabBar], n : usize) -> string {
    if n >= tab_bar.tabs.count {
        return ""
    }
    return imgui.tab_bar_get_tab_name(tab_bar, &tab_bar.tabs[n])
}

/** The ID of a tab bar's tab n, or 0 if it has no tab n. */
tab_id_at :: fn(tab_bar : ptr[mut imgui.ImGuiTabBar], n : usize) -> imgui.ImGuiID {
    if n >= tab_bar.tabs.count {
        return 0
    }
    return tab_bar.tabs[n].id
}

/** g.CurrentTabBar's ID, the key it's kept by in g.tab_bars; 0 if there's none. */
current_tab_bar_id :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiID {
    match g.current_tab_bar {
        case Some(tab_bar) => return tab_bar.id
        case None => return 0
    }
}

/** What a drag and drop test needs: drag and drop, and the tooltip a drag source shows. */
DRAG_DROP_TESTS_PORTED :: imgui.IMGUI_DRAG_AND_DROP_PORTED && imgui.IMGUI_TOOLTIPS_PORTED

/** ImVec4(ImColor(r, g, b, a)): a color of four 0-255 components, as floats. */
color_of_bytes :: fn(r : i32, g : i32, b : i32, a : i32) -> imgui.ImVec4 {
    sc : f32 : 1.0 / 255.0
    return f32.[cast[f32](r) * sc, cast[f32](g) * sc, cast[f32](b) * sc, cast[f32](a) * sc]
}

/** A text field the user edits in place by double-clicking a selectable or pressing Enter on it. */
selectable_input_no_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    return 0
}

/**
 * SelectableInput() from #2718, for "widgets_selectable_input": a selectable showing buf, which turns into a text field
 * on a double-click or Enter.
 */
selectable_input :: fn(
    g : ptr[mut imgui.ImGuiContext],
    str_id : string,
    selected : bool,
    flags : imgui.ImGuiSelectableFlags,
    buf : mut u8[]
) -> bool {
    window :: imgui.current_window_must(g)
    pos :: window.dc.cursor_pos

    imgui.push_id(g, str_id)
    imgui.push_style_var(g, .ItemSpacing, f32.[g.style.item_spacing.x, g.style.frame_padding.y * 2.0])
    ret := imgui.selectable(
        g,
        "",
        selected,
        flags | imgui.ImGuiSelectableFlags_AllowDoubleClick | imgui.ImGuiSelectableFlags_AllowOverlap,
        f32.[0, 0]
    )
    id_selectable :: g.last_item_data.id
    imgui.pop_style_var(g)

    id :: imgui.window_get_id(g, window, "##Input")
    temp_input_is_active :: imgui.temp_input_is_active(g, id)
    temp_input_start :: ret && imgui.is_mouse_double_clicked(g, .Left)
    temp_input_start_by_enter_pressed :: imgui.is_item_focused(g)
        && (imgui.is_key_pressed(g, .Enter) || imgui.is_key_pressed(g, .KeypadEnter))
    if temp_input_is_active || temp_input_start || temp_input_start_by_enter_pressed {
        if temp_input_start_by_enter_pressed && !temp_input_is_active {
            g.nav_activate_id = id
            g.nav_activate_flags = imgui.ImGuiActivateFlags_PreferInput
        }
        ret = imgui.temp_input_text(
            g,
            g.last_item_data.rect,
            id,
            "##Input",
            buf,
            imgui.ImGuiInputTextFlags_None,
            selectable_input_no_callback,
            null
        )
        if temp_input_is_active && !imgui.temp_input_is_active(g, id) {
            imgui.set_focus_id(g, id_selectable, window)
        }
    }
    else {
        imgui.draw_list_add_text(window.draw_list, pos, imgui.get_color_u32(g, .Text), c_string(buf))
    }
    imgui.pop_id(g)
    imgui.imgui_test_engine_item_info(
        g,
        id,
        str_id,
        g.last_item_data.status_flags | imgui.ImGuiItemStatusFlags_Inputable
    )
    return ret
}

// [SECTION] widgets_button_press

/** widgets_button_press's and widgets_button_mouse_buttons' variables. */
ButtonPressTestVars :: struct {
    button_press_count : i32[6],
}

/** Test basic button presses. */
widgets_button_press #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_NAV_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_button_press",
            gui_func = widgets_button_press_gui,
            test_func = widgets_button_press_test,
        },
        ButtonPressTestVars.{}
    )
}

widgets_button_press_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ButtonPressTestVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.button(g, "Button0") {
        vars.button_press_count[0] += 1
    }
    if imgui.button_ex(g, "Button1", f32.[0, 0], imgui.ImGuiButtonFlags_PressedOnDoubleClick) {
        vars.button_press_count[1] += 1
    }
    if imgui.button_ex(
        g,
        "Button2",
        f32.[0, 0],
        imgui.ImGuiButtonFlags_PressedOnClickRelease | imgui.ImGuiButtonFlags_PressedOnDoubleClick
    ) {
        vars.button_press_count[2] += 1
    }
    if imgui.button_ex(g, "Button3", f32.[0, 0], imgui.ImGuiButtonFlags_PressedOnClickReleaseAnywhere) {
        vars.button_press_count[3] += 1
    }
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_ButtonRepeat, true)
    if imgui.button_ex(g, "Button4", f32.[0, 0]) {
        vars.button_press_count[4] += 1
    }
    imgui.pop_item_flag(g)
    imgui.end(g)
    return .Ok
}

widgets_button_press_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[ButtonPressTestVars](ctx)
    g :: ctx.ui_context

    set_ref(ctx, "Test Window")
    item_click(ctx, "Button0")
    im_check_eq(ctx, vars.button_press_count[0], 1)?
    item_double_click(ctx, "Button1")
    im_check_eq(ctx, vars.button_press_count[1], 1)?
    item_double_click(ctx, "Button2")
    im_check_eq(ctx, vars.button_press_count[2], 2)?

    // Test ImGuiButtonFlags_PressedOnClickRelease vs ImGuiButtonFlags_PressedOnClickReleaseAnywhere
    vars.button_press_count[2] = 0
    mouse_move(ctx, "Button2")
    mouse_down(ctx, .Left)
    mouse_move(ctx, "Button0")
    mouse_up(ctx, .Left)
    im_check_eq(ctx, vars.button_press_count[2], 0)?
    mouse_move(ctx, "Button3")
    mouse_down(ctx, .Left)
    mouse_move(ctx, "Button0")
    mouse_up(ctx, .Left)
    im_check_eq(ctx, vars.button_press_count[3], 1)?

    // Test ImGuiButtonFlags_Repeat
    step :: min(g.io.key_repeat_delay, g.io.key_repeat_rate) * 0.50
    item_click(ctx, "Button4")
    im_check_eq(ctx, vars.button_press_count[4], 1)?
    mouse_down(ctx, .Left)
    im_check_eq(ctx, vars.button_press_count[4], 2)?
    sleep_no_skip(ctx, g.io.key_repeat_delay, step)
    sleep_no_skip(ctx, g.io.key_repeat_rate, step)
    sleep_no_skip(ctx, g.io.key_repeat_rate, step)
    sleep_no_skip(ctx, g.io.key_repeat_rate, step)
    im_check_eq(ctx, vars.button_press_count[4], 2 + 1 + 3)?
    mouse_up(ctx, .Left)

    // Test ImGuiButtonFlags_Repeat with Nav
    nav_move_to(ctx, "Button4")
    vars.button_press_count[4] = 0
    key_down(ctx, key(.Space))
    im_check_eq(ctx, vars.button_press_count[4], 1)?
    sleep_no_skip(ctx, g.io.key_repeat_delay, step)
    sleep_no_skip(ctx, g.io.key_repeat_rate, step)
    sleep_no_skip(ctx, g.io.key_repeat_rate, step)
    sleep_no_skip(ctx, g.io.key_repeat_rate, step)
    key_up(ctx, key(.Space))
    im_check_eq(ctx, vars.button_press_count[4], 1 + 1 + 3)?
    return .Ok
}

// [SECTION] widgets_button_mouse_buttons

/** Test basic button presses. */
widgets_button_mouse_buttons #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_button_mouse_buttons",
            gui_func = widgets_button_mouse_buttons_gui,
            test_func = widgets_button_mouse_buttons_test,
        },
        ButtonPressTestVars.{}
    )
}

widgets_button_mouse_buttons_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ButtonPressTestVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.button_ex(g, "ButtonL", f32.[0, 0], imgui.ImGuiButtonFlags_MouseButtonLeft) {
        vars.button_press_count[0] += 1
    }
    if imgui.button_ex(g, "ButtonR", f32.[0, 0], imgui.ImGuiButtonFlags_MouseButtonRight) {
        vars.button_press_count[1] += 1
    }
    if imgui.button_ex(g, "ButtonM", f32.[0, 0], imgui.ImGuiButtonFlags_MouseButtonMiddle) {
        vars.button_press_count[2] += 1
    }
    if imgui.button_ex(
        g,
        "ButtonLR",
        f32.[0, 0],
        imgui.ImGuiButtonFlags_MouseButtonLeft | imgui.ImGuiButtonFlags_MouseButtonRight
    ) {
        vars.button_press_count[3] += 1
    }

    if imgui.button_ex(
        g,
        "ButtonL-release",
        f32.[0, 0],
        imgui.ImGuiButtonFlags_MouseButtonLeft | imgui.ImGuiButtonFlags_PressedOnRelease
    ) {
        vars.button_press_count[4] += 1
    }
    if imgui.button_ex(
        g,
        "ButtonR-release",
        f32.[0, 0],
        imgui.ImGuiButtonFlags_MouseButtonRight | imgui.ImGuiButtonFlags_PressedOnRelease
    ) {
        driver.log_debug(ctx, "Pressed!")
        vars.button_press_count[5] += 1
    }
    for count, n in vars.button_press_count {
        imgui.text(g, "%: %", n, count)
    }

    imgui.end(g)
    return .Ok
}

widgets_button_mouse_buttons_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[ButtonPressTestVars](ctx)

    set_ref(ctx, "Test Window")
    item_click(ctx, "ButtonL", .Left)
    im_check_eq(ctx, vars.button_press_count[0], 1)?
    item_click(ctx, "ButtonR", .Right)
    im_check_eq(ctx, vars.button_press_count[1], 1)?
    item_click(ctx, "ButtonM", .Middle)
    im_check_eq(ctx, vars.button_press_count[2], 1)?
    item_click(ctx, "ButtonLR", .Left)
    item_click(ctx, "ButtonLR", .Right)
    im_check_eq(ctx, vars.button_press_count[3], 2)?

    vars.button_press_count[3] = 0
    mouse_move(ctx, "ButtonLR")
    mouse_down(ctx, .Left)
    mouse_down(ctx, .Right)
    mouse_up(ctx, .Left)
    mouse_up(ctx, .Right)
    im_check_eq(ctx, vars.button_press_count[3], 1)?

    vars.button_press_count[3] = 0
    mouse_move(ctx, "ButtonLR")
    mouse_down(ctx, .Left)
    mouse_move(ctx, "ButtonR")
    mouse_down(ctx, .Right)
    mouse_up(ctx, .Left)
    mouse_move(ctx, "ButtonLR")
    mouse_up(ctx, .Right)
    im_check_eq(ctx, vars.button_press_count[3], 0)?
    return .Ok
}

// [SECTION] widgets_button_status

/** widgets_button_status's steps. */
ButtonStateMachineTestStep :: enum {
    None,
    Init,
    MovedOver,
    MouseDown,
    MovedAway,
    MovedOverAgain,
    MouseUp,
    Done,
}

/** widgets_button_status's variables. */
ButtonStateTestVars :: struct {
    next_step : ButtonStateMachineTestStep = .None,
    status : ImGuiTestGenericItemStatus,
}

/** Test ButtonBehavior frame by frame behaviors (see comments at the top of the button_behavior() function). */
widgets_button_status #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_button_status",
            gui_func = widgets_button_status_gui,
            test_func = widgets_button_status_test,
        },
        ButtonStateTestVars.{}
    )
}

widgets_button_status_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ButtonStateTestVars](ctx)
    status :: &vars.status

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    pressed :: imgui.button(g, "Test")
    test_generic_item_status_query_set(g, status, pressed)
    match vars.next_step {
        case .Init => {
            im_check(ctx, pressed == false)?
            im_check(ctx, 0 == status.hovered)?
            im_check(ctx, 0 == status.active)?
            im_check(ctx, 0 == status.activated)?
            im_check(ctx, 0 == status.deactivated)?
        }
        case .MovedOver => {
            im_check(ctx, pressed == false)?
            im_check(ctx, 1 == status.hovered)?
            im_check(ctx, 0 == status.active)?
            im_check(ctx, 0 == status.activated)?
            im_check(ctx, 0 == status.deactivated)?
        }
        case .MouseDown => {
            im_check(ctx, pressed == false)?
            im_check(ctx, 1 == status.hovered)?
            im_check(ctx, 1 == status.active)?
            im_check(ctx, 1 == status.activated)?
            im_check(ctx, 0 == status.deactivated)?
        }
        case .MovedAway => {
            im_check(ctx, pressed == false)?
            im_check(ctx, 0 == status.hovered)?
            im_check(ctx, 1 == status.active)?
            im_check(ctx, 0 == status.activated)?
            im_check(ctx, 0 == status.deactivated)?
        }
        case .MovedOverAgain => {
            im_check(ctx, pressed == false)?
            im_check(ctx, 1 == status.hovered)?
            im_check(ctx, 1 == status.active)?
            im_check(ctx, 0 == status.activated)?
            im_check(ctx, 0 == status.deactivated)?
        }
        case .MouseUp => {
            im_check(ctx, pressed == true)?
            im_check(ctx, 1 == status.hovered)?
            im_check(ctx, 0 == status.active)?
            im_check(ctx, 0 == status.activated)?
            im_check(ctx, 1 == status.deactivated)?
        }
        case .Done => {
            im_check(ctx, pressed == false)?
            im_check(ctx, 0 == status.hovered)?
            im_check(ctx, 0 == status.active)?
            im_check(ctx, 0 == status.activated)?
            im_check(ctx, 0 == status.deactivated)?
        }
        case _ => {}
    }
    vars.next_step = .None

    // The "Unused" button allows to move the mouse away from the "Test" button
    _ = imgui.button(g, "Unused")

    imgui.end(g)
    return .Ok
}

widgets_button_status_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[ButtonStateTestVars](ctx)
    vars.next_step = .None

    set_ref(ctx, "Test Window")

    // Move mouse away from "Test" button
    mouse_move(ctx, "Unused")
    vars.next_step = .Init
    yield(ctx)

    mouse_move(ctx, "Test")
    vars.next_step = .MovedOver
    yield(ctx)

    vars.next_step = .MouseDown
    mouse_down(ctx)

    mouse_move(ctx, "Unused")
    vars.next_step = .MovedAway
    yield(ctx)

    mouse_move(ctx, "Test")
    vars.next_step = .MovedOverAgain
    yield(ctx)

    vars.next_step = .MouseUp
    mouse_up(ctx)

    mouse_move(ctx, "Unused")
    vars.next_step = .Done
    yield(ctx)
    return .Ok
}

// [SECTION] widgets_checkbox_001

/** Test checkbox click. */
widgets_checkbox_001 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_checkbox_001",
            gui_func = widgets_checkbox_001_gui,
            test_func = widgets_checkbox_001_test,
        }
    )
}

widgets_checkbox_001_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Window1", flags = NO_SAVED)
    _ = imgui.checkbox(g, "Checkbox", &vars.bool_1)
    imgui.end(g)
    return .Ok
}

widgets_checkbox_001_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // We use WindowRef() to ensure the window is uncollapsed.
    vars :: &ctx.generic_vars
    im_check(ctx, vars.bool_1 == false)?
    set_ref(ctx, "Window1")
    item_click(ctx, "Checkbox")
    im_check(ctx, vars.bool_1 == true)?
    return .Ok
}
// [SECTION] widgets_datatype_1

/** widgets_datatype_1's variables. */
DragDatatypeVars :: struct {
    widget_type     : i32,
    use_live_edit   : bool = true,
    use_mixed_value : bool,
    data_type       : imgui.ImGuiDataType,
    data_storage    : u8[10],
    data_zero       : u8[8],
    status          : ImGuiTestGenericItemStatus,
}

/** Test all scalar types with DragScalar(), SliderScalar() w/ live edit, mixed values variants. */
widgets_datatype_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_datatype_1",
            gui_func = widgets_datatype_1_gui,
            test_func = widgets_datatype_1_test,
        },
        DragDatatypeVars.{}
    )
}

widgets_datatype_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DragDatatypeVars](ctx)
    imgui.set_next_window_size(g, f32.[200, 200])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInput, vars.use_live_edit)
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, vars.use_mixed_value)
    ret := false
    if vars.widget_type == 0 {
        ret = imgui.drag_scalar(
            g,
            "Drag",
            vars.data_type,
            cast[mut rawptr](&vars.data_storage[1]),
            0.5,
            null,
            null,
            "",
            imgui.ImGuiSliderFlags_None
        )
    }
    else {
        ret = imgui.slider_scalar(
            g,
            "Slider",
            vars.data_type,
            cast[mut rawptr](&vars.data_storage[1]),
            cast[rawptr](&vars.data_zero),
            cast[rawptr](&vars.data_zero),
            "",
            imgui.ImGuiSliderFlags_None
        )
    }
    test_generic_item_status_query_inc(g, &vars.status, ret)
    imgui.pop_item_flag(g)
    imgui.pop_item_flag(g)
    imgui.end(g)
    return .Ok
}

widgets_datatype_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DragDatatypeVars](ctx)

    set_ref(ctx, "Test Window")
    for step in 0..<4 {
        vars.use_live_edit = (step & 1) == 0
        vars.use_mixed_value = (step & 2) != 0
        driver.log_info(ctx, "STEP %, UseLiveEdit=%, UseMixedValue=%", step, vars.use_live_edit, vars.use_mixed_value)

        for widget_type in 0..<2 {
            for data_type_n in 0..<imgui.ImGuiDataType_COUNT {
                data_type :: cast[imgui.ImGuiDataType](cast[u32](data_type_n))
                if data_type == .Bool || data_type == .String {
                    continue
                }
                info :: imgui.data_type_get_info(data_type)
                data_size :: info.size
                assert(data_size + 2 <= vars.data_storage.count, "the storage fits the data type and its sentinels")
                for i in 0..<vars.data_storage.count {
                    vars.data_storage[i] = 0
                }
                for i in 0..<vars.data_zero.count {
                    vars.data_zero[i] = 0
                }
                vars.widget_type = cast[i32](widget_type)
                vars.data_type = data_type
                // Sentinel values
                vars.data_storage[0] = 42
                sentinel :: 1 + data_size
                // Bounds: the assert above says it fits, but the bounds checks can't see through data_type_get_info
                if sentinel < vars.data_storage.count {
                    vars.data_storage[sentinel] = 42
                }
                widget_name :: if widget_type == 0 { "Drag" } else { "Slider" }

                if widget_type == 0 {
                    test_generic_item_status_clear(&vars.status)
                    mouse_move(ctx, widget_name)
                    mouse_down(ctx)
                    mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[30, 0])
                    im_check(ctx, vars.status.edited >= 1)?
                    test_generic_item_status_clear(&vars.status)
                    mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[-40, 0])
                    im_check(ctx, vars.status.edited >= 1)?
                    mouse_up(ctx)
                }

                test_generic_item_status_clear(&vars.status)
                item_input(ctx, widget_name)
                // Case fixed by PR #3231
                key_chars(ctx, "123")
                if !vars.use_live_edit {
                    key_press(ctx, key(.Enter))
                }
                im_check_ge(ctx, vars.status.ret_value, 1)?
                im_check_ge(ctx, vars.status.edited, 1)?
                test_generic_item_status_clear(&vars.status)
                yield(ctx)
                // Verify it doesn't keep returning as edited.
                im_check_eq(ctx, vars.status.ret_value, 0)?
                im_check_eq(ctx, vars.status.edited, 0)?

                test_generic_item_status_clear(&vars.status)
                key_press(ctx, key(.Enter))
                // Ensure there were no oob writes.
                im_check(ctx, vars.data_storage[0] == 42)?
                im_check(ctx, byte_at(vars.data_storage, sentinel) == 42)?

                // A single edit that ends up with same output is considered an Edit in MixedValue + LiveEdit mode
                test_generic_item_status_clear(&vars.status)
                item_input(ctx, widget_name)
                // Select all
                key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
                // Copy to clipboard
                key_press(ctx, imgui.ImGuiMod_Ctrl | key(.C))
                // Paste to clipboard
                key_press(ctx, imgui.ImGuiMod_Ctrl | key(.V))
                if vars.use_mixed_value && vars.use_live_edit {
                    im_check_eq(ctx, vars.status.edited, 1)?
                }
                else {
                    im_check_eq(ctx, vars.status.edited, 0)?
                }
                key_press(ctx, key(.Enter))
            }
        }
    }
    return .Ok
}

// [SECTION] widgets_dragslider_as_input

/** Test DragInt() as InputText. Test ColorEdit4() as InputText (#2557). */
widgets_dragslider_as_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.IMGUI_TOOLTIPS_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragslider_as_input",
            gui_func = widgets_dragslider_as_input_gui,
            test_func = widgets_dragslider_as_input_test,
        }
    )
}

widgets_dragslider_as_input_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.drag_int(g, "Drag", &vars.int_1, 1.0, 0, 0, "%", imgui.ImGuiSliderFlags_None)
    _ = imgui.color_edit4(g, "Color", &vars.color_1, imgui.ImGuiColorEditFlags_None)
    imgui.end(g)
    return .Ok
}

widgets_dragslider_as_input_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    im_check_eq(ctx, vars.int_1, 0)?
    item_input(ctx, "Drag")
    im_check_eq(ctx, ctx.ui_context.active_id, driver.get_id(ctx, "Drag"))?
    key_chars_append_enter(ctx, "123")
    im_check_eq(ctx, vars.int_1, 123)?

    item_input(ctx, "Color##Y")
    im_check_eq(ctx, ctx.ui_context.active_id, driver.get_id(ctx, "Color##Y"))?
    key_chars_append(ctx, "123")
    key_press(ctx, key(.Tab))
    im_check_float_eq(ctx, vars.color_1.y, 123.0 / 255.0)?
    key_chars_append_enter(ctx, "200")
    im_check_float_eq(ctx, vars.color_1.x, 0.0 / 255.0)?
    im_check_float_eq(ctx, vars.color_1.y, 123.0 / 255.0)?
    im_check_float_eq(ctx, vars.color_1.z, 200.0 / 255.0)?
    return .Ok
}

// [SECTION] widgets_dragslider_initial_value

/** Basic test for g.ActiveIdValueOnActivation introduced in #8223. */
widgets_dragslider_initial_value #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragslider_initial_value",
            gui_func = widgets_dragslider_initial_value_gui,
            test_func = widgets_dragslider_initial_value_test,
        }
    )
}

widgets_dragslider_initial_value_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.slider_float(g, "SliderFloat", &vars.float_1, 0.0, 1000.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    _ = imgui.drag_int(g, "DragInt", &vars.int_1, 1, 0, 0, "%", imgui.ImGuiSliderFlags_None)
    imgui.end(g)
    return .Ok
}

widgets_dragslider_initial_value_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")
    f_111 : f32 = 111.0
    i_42 : i32 = 42
    vars.float_1 = 111.0
    vars.int_1 = 42

    // Upstream compares the bytes with memcmp(): the values are compared here, which is the same for these
    mouse_move(ctx, "SliderFloat", ImGuiTestOpFlags_MoveToEdgeL)
    mouse_down(ctx, .Left)
    im_check(ctx, data_type_storage_get[f32](&g.active_id_value_on_activation) == f_111)?
    mouse_move(ctx, "SliderFloat", ImGuiTestOpFlags_MoveToEdgeR)
    im_check(ctx, data_type_storage_get[f32](&g.active_id_value_on_activation) == f_111)?
    im_check(ctx, vars.float_1 != f_111)?
    mouse_up(ctx, .Left)

    mouse_move(ctx, "DragInt", ImGuiTestOpFlags_MoveToEdgeL)
    mouse_down(ctx, .Left)
    im_check(ctx, data_type_storage_get[i32](&g.active_id_value_on_activation) == i_42)?
    mouse_move(ctx, "DragInt", ImGuiTestOpFlags_MoveToEdgeR)
    im_check(ctx, data_type_storage_get[i32](&g.active_id_value_on_activation) == i_42)?
    im_check(ctx, vars.int_1 != i_42)?
    mouse_up(ctx, .Left)
    return .Ok
}

// [SECTION] widgets_dragslider_clamp

/** widgets_dragslider_clamp's variables. */
ImGuiDragSliderVars :: struct {
    drag_value   : f32 = 0.0,
    drag_min     : f32 = 0.0,
    drag_max     : f32 = 1.0,
    slider_value : f32 = 0.0,
    slider_min   : f32 = 0.0,
    slider_max   : f32 = 0.0,
    scalar_value : f32 = 0.0,
    /**
     * Upstream: void* ScalarMinP, ScalarMaxP, pointing at DragMin and DragMax or NULL: whether they point at them, so
     * the variables hold no pointers into themselves.
     */
    scalar_min_set : bool,
    scalar_max_set : bool,
    flags : imgui.ImGuiSliderFlags = imgui.ImGuiSliderFlags_None,
}

/** Test Sliders and Drags clamping values. */
widgets_dragslider_clamp #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragslider_clamp",
            gui_func = widgets_dragslider_clamp_gui,
            test_func = widgets_dragslider_clamp_test,
        },
        ImGuiDragSliderVars.{}
    )
}

widgets_dragslider_clamp_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ImGuiDragSliderVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    format :: "%{.3}"
    _ = imgui.slider_float(g, "Slider", &vars.slider_value, vars.slider_min, vars.slider_max, format, vars.flags)
    _ = imgui.drag_float(g, "Drag", &vars.drag_value, 1.0, vars.drag_min, vars.drag_max, format, vars.flags)
    scalar_min_p : rawptr = if vars.scalar_min_set { cast[rawptr](&vars.drag_min) } else { null }
    scalar_max_p : rawptr = if vars.scalar_max_set { cast[rawptr](&vars.drag_max) } else { null }
    _ = imgui.drag_scalar(
        g,
        "Scalar",
        .Float,
        cast[mut rawptr](&vars.scalar_value),
        1.0,
        scalar_min_p,
        scalar_max_p,
        "",
        vars.flags
    )
    imgui.end(g)
    return .Ok
}

widgets_dragslider_clamp_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ImGuiDragSliderVars](ctx)
    set_ref(ctx, "Test Window")
    flags :: imgui.ImGuiSliderFlags.[
        imgui.ImGuiSliderFlags_None,
        imgui.ImGuiSliderFlags_ClampOnInput,
        imgui.ImGuiSliderFlags_ClampZeroRange,
        imgui.ImGuiSliderFlags_AlwaysClamp
    ]
    for flag in flags {
        clamp_on_input :: (flag & imgui.ImGuiSliderFlags_ClampOnInput) != 0
        vars.flags = flag

        slider_min_max :: imgui.ImVec2.[f32.[0.0, 1.0], f32.[0.0, 0.0]]
        for range, j in slider_min_max {
            driver.log_info(ctx, "## Slider % with Flags = 0x%{08X}", j, vars.flags)

            vars.slider_value = 0.0
            vars.slider_min = range.x
            vars.slider_max = range.y

            item_input_value(ctx, "Slider", 2)
            im_check_eq(ctx, vars.slider_value, if clamp_on_input { vars.slider_max } else { 2.0 })?

            // Check higher bound
            mouse_move(ctx, "Slider", ImGuiTestOpFlags_MoveToEdgeR)
            // Click will update clamping
            mouse_down(ctx)
            im_check_eq(ctx, vars.slider_value, vars.slider_max)?
            mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[100, 0])
            mouse_up(ctx)
            im_check_eq(ctx, vars.slider_value, vars.slider_max)?

            item_input_value(ctx, "Slider", -2)
            im_check_eq(ctx, vars.slider_value, if clamp_on_input { vars.slider_min } else { -2.0 })?

            // Check lower bound
            mouse_move(ctx, "Slider", ImGuiTestOpFlags_MoveToEdgeL)
            // Click will update clamping
            mouse_down(ctx)
            im_check_eq(ctx, vars.slider_value, vars.slider_min)?
            mouse_move_to_pos(ctx, g.io.mouse_pos - f32.[100, 0])
            mouse_up(ctx)
            im_check_eq(ctx, vars.slider_value, vars.slider_min)?
        }

        drag_min_max :: imgui.ImVec2.[f32.[0.0, 1.0], f32.[0.0, 0.0], f32.[-imgui.FLT_MAX, imgui.FLT_MAX]]
        for range, j in drag_min_max {
            driver.log_debug(ctx, "Drag % with flags = 0x%{08X}", j, vars.flags)

            vars.drag_value = 0.0
            vars.drag_min = range.x
            vars.drag_max = range.y

            // [0,0] is equivalent to [-FLT_MAX, FLT_MAX] range
            unbound :: (vars.drag_min == 0.0
                && vars.drag_max == 0.0
                && (vars.flags & imgui.ImGuiSliderFlags_ClampZeroRange) == 0)
                || (vars.drag_min == -imgui.FLT_MAX && vars.drag_max == imgui.FLT_MAX)
            value_before_click : f32 = 0.0

            item_input_value(ctx, "Drag", -3)
            im_check_eq(ctx, vars.drag_value, if clamp_on_input && !unbound { vars.drag_min } else { -3.0 })?

            item_input_value(ctx, "Drag", 2)
            im_check_eq(ctx, vars.drag_value, if clamp_on_input && !unbound { vars.drag_max } else { 2.0 })?

            // Check higher bound
            mouse_move(ctx, "Drag")
            value_before_click = vars.drag_value
            // Click will not update clamping value
            mouse_down(ctx)
            im_check_eq(ctx, vars.drag_value, value_before_click)?
            mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[100, 0])
            mouse_up(ctx)
            if unbound {
                im_check_gt(ctx, vars.drag_value, value_before_click)?
            }
            else {
                im_check_eq(ctx, vars.drag_value, value_before_click)?
            }

            // Check higher to lower bound
            value_before_click = vars.drag_value
            mouse_move(ctx, "Drag")
            mouse_drag_with_delta(ctx, f32.[-100, 0])
            if unbound {
                im_check_lt(ctx, vars.drag_value, value_before_click)?
            }
            else {
                im_check_eq(ctx, vars.drag_value, vars.drag_min)?
            }

            // Check low to high bound
            value_before_click = vars.drag_value
            mouse_move(ctx, "Drag")
            mouse_drag_with_delta(ctx, f32.[100, 0])
            if unbound {
                im_check_gt(ctx, vars.drag_value, value_before_click)?
            }
            else {
                im_check_eq(ctx, vars.drag_value, vars.drag_max)?
            }
        }

        scalar_min_max :: imgui.ImVec2.[f32.[-imgui.FLT_MAX, 1.0], f32.[0.0, imgui.FLT_MAX]]
        for range, j in scalar_min_max {
            driver.log_debug(ctx, "Scalar % with flags = 0x%{08X}", j, vars.flags)

            vars.scalar_value = 0.0
            // No harm in reusing DragMin/DragMax.
            vars.drag_min = range.x
            vars.drag_max = range.y
            vars.scalar_min_set = !(vars.drag_min == -imgui.FLT_MAX || vars.drag_min == imgui.FLT_MAX)
            vars.scalar_max_set = !(vars.drag_max == -imgui.FLT_MAX || vars.drag_max == imgui.FLT_MAX)

            unbound_min :: !vars.scalar_min_set
            unbound_max :: !vars.scalar_max_set
            value_before_click : f32 = 0.0

            item_input_value(ctx, "Scalar", -3)
            im_check_eq(ctx, vars.scalar_value, if clamp_on_input && !unbound_min { vars.drag_min } else { -3.0 })?

            item_input_value(ctx, "Scalar", 2)
            im_check_eq(ctx, vars.scalar_value, if clamp_on_input && !unbound_max { vars.drag_max } else { 2.0 })?

            // Check higher bound
            mouse_move(ctx, "Scalar")
            value_before_click = vars.scalar_value
            // Click will not update clamping value
            mouse_down(ctx)
            im_check_eq(ctx, vars.scalar_value, value_before_click)?
            mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[100, 0])
            mouse_up(ctx)
            if unbound_max {
                im_check_gt(ctx, vars.scalar_value, value_before_click)?
            }
            else {
                im_check_eq(ctx, vars.scalar_value, value_before_click)?
            }

            // Check higher to lower bound
            vars.scalar_value = 50.0
            value_before_click = vars.scalar_value
            mouse_move(ctx, "Scalar")
            mouse_drag_with_delta(ctx, f32.[-100, 0])
            if unbound_min {
                im_check_lt(ctx, vars.scalar_value, value_before_click)?
            }
            else {
                im_check_eq(ctx, vars.scalar_value, vars.drag_min)?
            }

            // Check low to high bound
            vars.scalar_value = 0.0
            value_before_click = vars.scalar_value
            mouse_move(ctx, "Scalar")
            mouse_drag_with_delta(ctx, f32.[100, 0])
            if unbound_max {
                im_check_gt(ctx, vars.scalar_value, value_before_click)?
            }
            else {
                im_check_eq(ctx, vars.scalar_value, vars.drag_max)?
            }
        }
    }
    return .Ok
}

// [SECTION] widgets_dragslider_wrap

/** Test Drags WrapAround (#7749, #9612). */
widgets_dragslider_wrap #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_DRAG_PORTED && imgui.WIDGETS_DATA_TYPE_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragslider_wrap",
            gui_func = widgets_dragslider_wrap_gui,
            test_func = widgets_dragslider_wrap_test,
        }
    )
}

widgets_dragslider_wrap_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    flags :: imgui.ImGuiSliderFlags_WrapAround
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.drag_int(g, "i 0..100", &vars.int_1, 0.1, 0, 100, "", flags)
    _ = imgui.drag_int(g, "i 100..200", &vars.int_1, 0.1, 100, 200, "", flags)
    _ = imgui.drag_float(g, "f 0..100", &vars.float_1, 0.1, 0.0, 100.0, "", flags)
    _ = imgui.drag_float(g, "f 100..200", &vars.float_1, 0.1, 100.0, 200.0, "", flags)
    imgui.end(g)
    return .Ok
}

widgets_dragslider_wrap_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    // FIXME: Delta will break once we scale factors accordingly to resolution/DPI
    dx_one :: f32.[10.0, 0.0]

    vars.int_1 = 1
    item_drag_with_delta(ctx, "i 0..100", -dx_one)
    im_check_eq(ctx, vars.int_1, 0)?
    item_drag_with_delta(ctx, "i 0..100", -dx_one)
    im_check_eq(ctx, vars.int_1, 100)?
    item_drag_with_delta(ctx, "i 0..100", -dx_one)
    im_check_eq(ctx, vars.int_1, 99)?
    // #9612
    item_drag_with_delta(ctx, "i 0..100", dx_one * 100 * 10)
    im_check_eq(ctx, vars.int_1, 99 - 10)?
    // #9612
    item_drag_with_delta(ctx, "i 0..100", -dx_one * 100 * 10)
    im_check_eq(ctx, vars.int_1, 99)?

    item_drag_with_delta(ctx, "i 100..200", -dx_one)
    im_check_eq(ctx, vars.int_1, 199)?
    item_drag_with_delta(ctx, "i 100..200", dx_one)
    im_check_eq(ctx, vars.int_1, 200)?
    item_drag_with_delta(ctx, "i 100..200", dx_one)
    im_check_eq(ctx, vars.int_1, 100)?
    // #9612
    item_drag_with_delta(ctx, "i 100..200", dx_one * 101 * 10)
    im_check_eq(ctx, vars.int_1, 100)?

    vars.float_1 = 1
    item_drag_with_delta(ctx, "f 0..100", -dx_one)
    im_check_eq(ctx, vars.float_1, 0.0)?
    item_drag_with_delta(ctx, "f 0..100", -dx_one)
    im_check_eq(ctx, vars.float_1, 99.0)?
    item_drag_with_delta(ctx, "f 0..100", -dx_one)
    im_check_eq(ctx, vars.float_1, 98.0)?
    // #9612
    item_drag_with_delta(ctx, "f 0..100", dx_one * 100 * 10)
    im_check_eq(ctx, vars.float_1, 98.0)?
    // #9612
    item_drag_with_delta(ctx, "f 0..100", -dx_one * 100 * 10)
    im_check_eq(ctx, vars.float_1, 98.0)?

    item_drag_with_delta(ctx, "f 100..200", -dx_one)
    im_check_eq(ctx, vars.float_1, 197.0)?
    item_drag_with_delta(ctx, "f 100..200", dx_one)
    im_check_eq(ctx, vars.float_1, 198.0)?
    // #9612
    item_drag_with_delta(ctx, "f 100..200", dx_one * 100 * 10)
    im_check_eq(ctx, vars.float_1, 198.0)?
    return .Ok
}

// [SECTION] widgets_scrollbar

// Testing Scroll on Window with Test Engine helpers: upstream has it in #if 0, so it isn't ported.

// [SECTION] widgets_hover

/** Test for IsItemHovered() on BeginChild() and InputTextMultiLine() (#1370, #3851). */
widgets_hover #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_hover",
            gui_func = widgets_hover_gui,
            test_func = widgets_hover_test,
        }
    )
}

widgets_hover_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.begin_child(g, "Child", f32.[100, 100], imgui.ImGuiChildFlags_Borders)
    vars.pos = imgui.get_cursor_screen_pos(g)
    imgui.dummy(g, f32.[10, 10])
    _ = imgui.button(g, "button")
    vars.id = imgui.get_item_id(g)
    imgui.end_child(g)
    vars.bool_1 = imgui.is_item_hovered(g)
    imgui.text(g, "hovered: %", vars.bool_1)

    _ = imgui.input_text_multiline(g, "##Field", vars.str_1, f32.[-imgui.FLT_MIN, 0.0])
    vars.bool_2 = imgui.is_item_hovered(g)
    imgui.text(g, "hovered: %", vars.bool_2)
    imgui.end(g)
    return .Ok
}

widgets_hover_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    // move on child's void
    mouse_move_to_pos(ctx, vars.pos)
    im_check(ctx, vars.bool_1 == true)?
    im_check(ctx, vars.bool_2 == false)?

    // move on child's item
    mouse_move_id(ctx, vars.id)
    im_check(ctx, vars.bool_1 == true)?
    im_check(ctx, vars.bool_2 == false)?

    // move on InputTextMultiline() = child embedded in group
    mouse_move(ctx, "##Field")
    im_check(ctx, vars.bool_1 == false)?
    im_check(ctx, vars.bool_2 == true)?
    return .Ok
}

// [SECTION] widgets_item_flags_stack

/** Test inheritance of ItemFlags. */
widgets_item_flags_stack #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "widgets", name = "widgets_item_flags_stack", gui_func = widgets_item_flags_stack_gui}
    )
}

widgets_item_flags_stack_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    im_check_eq(ctx, g.current_item_flags, imgui.ImGuiItemFlags_Default_)?

    _ = imgui.begin_child(g, "child1", f32.[100, 100])
    im_check_eq(ctx, g.current_item_flags, imgui.ImGuiItemFlags_Default_)?
    _ = imgui.button(g, "enable button in child1")
    imgui.end_child(g)

    imgui.push_item_flag(g, imgui.ImGuiItemFlags_Disabled, true)
    _ = imgui.button(g, "disabled button in parent")

    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    // Append
    _ = imgui.begin_child(g, "child1")
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    _ = imgui.button(g, "disabled button in child1")
    imgui.end_child(g)

    // New
    _ = imgui.begin_child(g, "child2", f32.[100, 100])
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    _ = imgui.button(g, "disabled button in child2")
    imgui.end_child(g)

    imgui.pop_item_flag(g)

    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_status_common

/**
 * Test ColorEdit4() and IsItemDeactivatedXXX() functions. Test that IsItemActivated() doesn't trigger when clicking the
 * color button to open picker.
 */
widgets_status_common #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.IMGUI_TOOLTIPS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_status_common",
            gui_func = widgets_status_common_gui,
            test_func = widgets_status_common_test,
        }
    )
}

widgets_status_common_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.slider_int(g, "Step", &vars.step, 0, 8, "%", imgui.ImGuiSliderFlags_None)

    ret := false
    match vars.step {
        case 0 => ret = imgui.button(g, "Button")
        case 1 => ret = imgui.checkbox(g, "Checkbox", &vars.bool_1)
        case 2 => ret = imgui.slider_float(g, "Slider", &vars.float_1, 0.0, 1.0, "%{.3}", imgui.ImGuiSliderFlags_None)
        case 3 => ret = imgui.input_float(
            g,
            "InputFloat",
            &vars.float_1,
            0.0,
            1.0,
            "%{.3}",
            imgui.ImGuiInputTextFlags_None
        )
        case 4 => {
            ret = imgui.input_float(
                g,
                "InputFloat(enter)",
                &vars.float_1,
                0.0,
                1.0,
                "%{.3}",
                imgui.ImGuiInputTextFlags_EnterReturnsTrue
            )
        }
        case 5 => {
            ret = imgui.selectable_bool_ptr(g, "Selectable", &vars.bool_1, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
        }
        case 6 => ret = imgui.combo(g, "Combo", &vars.int_1, "Zero\0One\0Two\0\0", -1)
        case 7 => ret = imgui.color_edit4(g, "ColorEdit", &vars.color_1, imgui.ImGuiColorEditFlags_None)
        case 8 => imgui.text(g, "Text Without An Identifier")
        case _ => {}
    }
    test_generic_item_status_query_inc(g, &vars.status, ret)
    test_generic_item_status_draw(g, &vars.status)
    if imgui.button(g, "Clear counters") {
        test_generic_item_status_clear(&vars.status)
    }
    imgui.end(g)
    return .Ok
}

widgets_status_common_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Accumulate return values over several frames/action into each bool
    vars :: &ctx.generic_vars
    status :: &vars.status

    // Testing activation flag being set
    set_ref(ctx, "Test Window")

    item_names :: string.[
        "Button",
        "Checkbox",
        "Slider",
        "InputFloat",
        "InputFloat(enter)",
        "Selectable",
        "Combo",
        "ColorEdit##X"
    ]
    for item_name, step in item_names {
        is_input :: step == 3 || step == 4
        vars.step = cast[i32](step)
        vars.float_1 = 0.0
        yield(ctx, 2)
        test_generic_item_status_clear(status)

        mouse_move(ctx, item_name)
        im_check(
            ctx,
            status.ret_value == 0
                && status.activated == 0
                && status.deactivated == 0
                && status.deactivated_after_edit == 0
                && status.edited == 0
        )?
        im_check(ctx, status.hovered >= 1)?
        mouse_down(ctx)
        im_check(ctx, status.activated == 1 && status.active >= 1 && status.deactivated == 0)?

        test_generic_item_status_clear(status)
        yield(ctx)
        im_check(ctx, status.hovered == 1)?

        if step == 2 || step == 7 {
            mouse_move(ctx, item_name, ImGuiTestOpFlags_MoveToEdgeL)
            mouse_move(ctx, item_name, ImGuiTestOpFlags_MoveToEdgeR)
        }

        mouse_up(ctx)
        if is_input {
            // Edit
            key_chars(ctx, "123")
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Enter))
        }
        im_check(ctx, status.activated == 0 && status.deactivated == 1)?

        if step == 6 {
            combo_click(ctx, "Combo/One")
            combo_click(ctx, "Combo/Two")
            // Currently broken
            continue
        }

        // not triggered by Button
        if step != 0 {
            im_check(ctx, status.deactivated_after_edit == 1)?
        }
    }

    // Step 8: Text (item with no identifier) (#8883, #8877)
    {
        vars.step = 6
        yield(ctx, 2)
        test_generic_item_status_clear(status)
        yield(ctx)
        im_check(ctx, status.hovered == 1)?
        mouse_down(ctx, .Left)
        test_generic_item_status_clear(status)
        yield(ctx)
        im_check(ctx, status.hovered == 1)?
        mouse_up(ctx, .Left)
    }
    return .Ok
}

// [SECTION] widgets_status_coloredit

/**
 * Test ColorEdit4() and IsItemDeactivatedXXX() functions. Test that IsItemActivated() doesn't trigger when clicking the
 * color button to open picker.
 */
widgets_status_coloredit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.IMGUI_TOOLTIPS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_status_coloredit",
            gui_func = widgets_status_coloredit_gui,
            test_func = widgets_status_coloredit_test,
        }
    )
}

widgets_status_coloredit_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    ret :: imgui.color_edit4(g, "Field", &vars.color_1, imgui.ImGuiColorEditFlags_None)
    test_generic_item_status_query_inc(g, &vars.status, ret)
    imgui.end(g)
    return .Ok
}

widgets_status_coloredit_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Accumulate return values over several frames/action into each bool
    vars :: &ctx.generic_vars
    status :: &vars.status

    // Testing activation flag being set
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field/##ColorButton")
    im_check(
        ctx,
        status.ret_value == 0
            && status.activated == 1
            && status.deactivated == 1
            && status.deactivated_after_edit == 0
            && status.edited == 0
    )?
    test_generic_item_status_clear(status)

    key_press(ctx, key(.Escape))
    im_check(
        ctx,
        status.ret_value == 0
            && status.activated == 0
            && status.deactivated == 0
            && status.deactivated_after_edit == 0
            && status.edited == 0
    )?
    test_generic_item_status_clear(status)
    return .Ok
}

// [SECTION] widgets_status_inputtext

/** Test InputText() and IsItemDeactivatedXXX() functions (mentioned in #2215). Also text for MixedValue mode. */
widgets_status_inputtext #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_status_inputtext",
            gui_func = widgets_status_inputtext_gui,
            test_func = widgets_status_inputtext_test,
        }
    )
}

widgets_status_inputtext_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.slider_int(g, "Step", &vars.step, 0, 15, "%", imgui.ImGuiSliderFlags_None)
    _ = imgui.input_text(g, "Sibling", vars.str_2)

    step :: vars.step
    is_temp_apply_on_deactivate :: (step & 2) != 0
    is_multiline :: (step & 4) != 0
    is_mixedvalue :: (step & 8) != 0

    if is_mixedvalue {
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, true)
    }

    // Upstream's local is a Str128, which InputText() grows: a buffer of the size of vars.Str1 here
    local : u8[256]
    buffer_set(local, c_string(vars.str_1))
    ret := false
    if is_temp_apply_on_deactivate {
        if is_multiline {
            ret = imgui.input_text_multiline(g, "Field", local, f32.[0, 0])
        }
        else {
            ret = imgui.input_text(g, "Field", local)
        }
        if imgui.is_item_deactivated_after_edit(g) {
            buffer_set(vars.str_1, c_string(local))
        }
    }
    else {
        if is_multiline {
            ret = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0])
        }
        else {
            ret = imgui.input_text(g, "Field", vars.str_1)
        }
    }

    test_generic_item_status_query_inc(g, &vars.status, ret)

    if is_mixedvalue {
        imgui.pop_item_flag(g)
    }

    imgui.end(g)
    return .Ok
}

widgets_status_inputtext_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Accumulate return values over several frames/action into each bool
    vars :: &ctx.generic_vars
    status :: &vars.status
    io :: imgui.get_io(ctx.ui_context)

    set_ref(ctx, "Test Window")
    for step in 0..<16 {
        vars.step = cast[i32](step)
        is_enter_keep_active :: (step & 1) != 0
        is_temp_apply_on_deactivate :: (step & 2) != 0
        is_multiline :: (step & 4) != 0
        is_mixedvalue :: (step & 8) != 0

        // Unsupported yet
        if is_enter_keep_active && is_multiline {
            continue
        }

        driver.log_info(
            ctx,
            "STEP %: is_enter_keep_active %, is_temp_apply_on_deactivate %, is_multiline %, is_mixedvalue %",
            step,
            is_enter_keep_active,
            is_temp_apply_on_deactivate,
            is_multiline,
            vars.use_mixed_value
        )
        io.config_input_text_enter_keep_active = is_enter_keep_active
        vars.str_1[0] = 0
        yield(ctx)

        // Testing activation flag being set
        item_click(ctx, "Field")
        im_check(
            ctx,
            status.ret_value == 0
                && status.activated == 1
                && status.deactivated == 0
                && status.deactivated_after_edit == 0
                && status.edited == 0
        )?
        test_generic_item_status_clear(status)

        // Testing deactivated flag being set when canceling with Escape
        key_press(ctx, key(.Escape))
        im_check(
            ctx,
            status.ret_value == 0
                && status.activated == 0
                && status.deactivated == 1
                && status.deactivated_after_edit == 0
                && status.edited == 0
        )?
        test_generic_item_status_clear(status)

        // Testing validation with Return after editing
        item_click(ctx, "Field")
        im_check(
            ctx,
            status.ret_value == 0
                && status.activated != 0
                && status.deactivated == 0
                && status.deactivated_after_edit == 0
                && status.edited == 0
        )?
        test_generic_item_status_clear(status)
        key_chars_append(ctx, "Hello")
        im_check(
            ctx,
            status.ret_value != 0
                && status.activated == 0
                && status.deactivated == 0
                && status.deactivated_after_edit == 0
                && status.edited >= 1
        )?
        if !is_temp_apply_on_deactivate {
            im_check_str_eq(ctx, c_string(vars.str_1), "Hello")?
        }
        test_generic_item_status_clear(status)
        key_press(ctx, if is_multiline { imgui.ImGuiMod_Ctrl | key(.Enter) } else { key(.Enter) })
        if is_mixedvalue {
            im_check(
                ctx,
                status.ret_value == 1
                    && status.deactivated != 0
                    && status.deactivated_after_edit != 0
                    && status.edited == 1
            )?
        }
        else if !is_temp_apply_on_deactivate {
            im_check(
                ctx,
                status.ret_value == 0
                    && status.deactivated != 0
                    && status.deactivated_after_edit != 0
                    && status.edited == 0
            )?
        }
        else {
            im_check(
                ctx,
                status.ret_value >= 1
                    && status.deactivated != 0
                    && status.deactivated_after_edit != 0
                    && status.edited >= 1
            )?
        }
        im_check_str_eq(ctx, c_string(vars.str_1), "Hello")?
        if io.config_input_text_enter_keep_active {
            im_check(ctx, status.activated != 0)?
        }
        else {
            im_check(ctx, status.activated == 0)?
        }
        if io.config_input_text_enter_keep_active {
            key_press(ctx, key(.Escape))
        }
        test_generic_item_status_clear(status)

        // Testing validation with Tab after editing
        item_click(ctx, "Field")
        key_chars_append(ctx, " World")
        im_check(
            ctx,
            status.ret_value != 0
                && status.activated != 0
                && status.deactivated == 0
                && status.deactivated_after_edit == 0
                && status.edited >= 1
        )?
        test_generic_item_status_clear(status)
        key_press(ctx, key(.Tab))
        if !is_temp_apply_on_deactivate {
            im_check(
                ctx,
                status.ret_value == 0
                    && status.activated == 0
                    && status.deactivated != 0
                    && status.deactivated_after_edit != 0
                    && status.edited == 0
            )?
        }
        else {
            im_check(
                ctx,
                status.ret_value >= 1
                    && status.activated == 0
                    && status.deactivated != 0
                    && status.deactivated_after_edit != 0
                    && status.edited >= 1
            )?
        }
        im_check_str_eq(ctx, c_string(vars.str_1), "Hello World")?
        test_generic_item_status_clear(status)

        // Testing validation when clicking on earlier submitted Sibling after editing
        item_click(ctx, "Field")
        key_chars_replace(ctx, "123")
        im_check(
            ctx,
            status.ret_value != 0
                && status.activated != 0
                && status.deactivated == 0
                && status.deactivated_after_edit == 0
                && status.edited >= 1
        )?
        test_generic_item_status_clear(status)
        item_click(ctx, "Sibling")
        if !is_temp_apply_on_deactivate {
            im_check(
                ctx,
                status.ret_value == 0
                    && status.activated == 0
                    && status.deactivated != 0
                    && status.deactivated_after_edit != 0
                    && status.edited == 0
            )?
        }
        else {
            im_check(
                ctx,
                status.ret_value >= 1
                    && status.activated == 0
                    && status.deactivated != 0
                    && status.deactivated_after_edit != 0
                    && status.edited >= 1
            )?
        }
        im_check_str_eq(ctx, c_string(vars.str_1), "123")?
        test_generic_item_status_clear(status)
    }
    return .Ok
}

// [SECTION] widgets_status_liveedit_off

/** widgets_status_liveedit_off's variables. */
LiveEditTestVars :: struct {
    step : i32,
    str_1 : u8[256],
    /** Upstream: a Str16, which InputText() grows; a buffer here. */
    str_2 : u8[256],
    floats : f32[3],
    /** Never modified by test code */
    use_live_edit    : bool                      = false,
    use_mixed_value  : bool                      = false,
    input_text_flags : imgui.ImGuiInputTextFlags = 0,
    status           : ImGuiTestGenericItemStatus,
}

/** LiveEditTestVars::get_str(): the text the step's InputText edits. */
live_edit_test_vars_get_str :: fn(vars : ptr[LiveEditTestVars]) -> string {
    return if vars.step == 1 { c_string(vars.str_2) } else { c_string(vars.str_1) }
}

/**
 * Test ImGuiItemFlags_LiveEditXXXX features on InputFloat(), InputText() (#701). Test ImGuiItemFlags_MixedValue too.
 */
widgets_status_liveedit_off #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_status_liveedit_off",
            gui_func = widgets_status_liveedit_off_gui,
            test_func = widgets_status_liveedit_off_test,
        },
        LiveEditTestVars.{}
    )
}

/** "TRUE" or "-", as the GUI shows a status. */
true_or_dash :: fn(value : bool) -> string {
    return if value { "TRUE" } else { "-" }
}

widgets_status_liveedit_off_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[LiveEditTestVars](ctx)

    // | ImGuiWindowFlags_AlwaysAutoResize); // FIXME-TEST: Multiline+Tabbing out sensible to visibility
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    _ = imgui.slider_int(g, "Step", &vars.step, 0, 6, "%", imgui.ImGuiSliderFlags_None)
    _ = imgui.checkbox_flags(
        g,
        "ImGuiInputTextFlags_EnterReturnsTrue",
        &vars.input_text_flags,
        imgui.ImGuiInputTextFlags_EnterReturnsTrue
    )
    _ = imgui.checkbox_flags(
        g,
        "ImGuiInputTextFlags_EscapeClearsAll",
        &vars.input_text_flags,
        imgui.ImGuiInputTextFlags_EscapeClearsAll
    )
    _ = imgui.checkbox(g, "LiveEdit", &vars.use_live_edit)
    _ = imgui.checkbox(g, "MixedValue", &vars.use_mixed_value)

    is_numeric :: vars.step == 3 || vars.step == 4 || vars.step == 5 || vars.step == 6
    if is_numeric {
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInputScalar, vars.use_live_edit)
    }
    else {
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInputText, vars.use_live_edit)
    }
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, vars.use_mixed_value)

    ret := false
    if vars.step == 0 {
        ret = imgui.input_text(g, "Buf", vars.str_1, vars.input_text_flags)
    }
    else if vars.step == 1 {
        ret = imgui.input_text(g, "Buf", vars.str_2, vars.input_text_flags)
    }
    else if vars.step == 2 {
        ret = imgui.input_text_multiline(g, "Buf", vars.str_1, f32.[0, 0], vars.input_text_flags)
    }
    else if vars.step == 3 {
        ret = imgui.input_float(g, "Buf", &vars.floats[0], 0.0, 0.0, "%{.1}", vars.input_text_flags)
    }
    else if vars.step == 4 {
        ret = imgui.input_float(g, "Buf", &vars.floats[0], 1.0, 100.0, "%{.1}", vars.input_text_flags)
    }
    else if vars.step == 5 {
        ret = imgui.slider_float(g, "Buf", &vars.floats[0], -1000.0, 1000.0, "%{.1}", imgui.ImGuiSliderFlags_None)
    }
    else if vars.step == 6 {
        ret = imgui.slider_float3(g, "Buf", &vars.floats, -1000.0, 1000.0, "%{.1}", imgui.ImGuiSliderFlags_None)
    }

    test_generic_item_status_query_inc(g, &vars.status, ret)
    imgui.bullet_text(
        g,
        "Return value = %\nIsItemActive() = %\nIsItemEdited() = %\nIsItemActivated() = %\nIsItemDeactivated() = %\nIsItemDeactivatedAfterEdit() = %\n",
        true_or_dash(ret),
        true_or_dash(imgui.is_item_active(g)),
        true_or_dash(imgui.is_item_edited(g)),
        true_or_dash(imgui.is_item_activated(g)),
        true_or_dash(imgui.is_item_deactivated(g)),
        true_or_dash(imgui.is_item_deactivated_after_edit(g))
    )

    is_multi_components :: vars.step == 6
    if is_numeric && is_multi_components {
        imgui.bullet_text(g, "User Data: %{.3}; %{.3}; %{.3}", vars.floats[0], vars.floats[1], vars.floats[2])
    }
    else if is_numeric {
        imgui.bullet_text(g, "User Data: %{.3}", vars.floats[0])
    }
    else {
        imgui.bullet_text(g, "User Data = '%'", live_edit_test_vars_get_str(vars))
    }

    imgui.pop_item_flag(g)
    imgui.pop_item_flag(g)

    imgui.end(g)
    return .Ok
}

widgets_status_liveedit_off_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[LiveEditTestVars](ctx)
    status :: &vars.status

    set_ref(ctx, "Test Window")

    item_click(ctx, "Buf")
    state :: imgui.get_input_text_state(g, driver.get_id(ctx, "Buf")) or_return im_check(ctx, false)

    for mixedvalue_step in 0..<2 {
        for step in 0..<7 {
            is_dynamic_str :: step == 1
            is_multiline :: step == 2
            is_numeric :: step == 3 || step == 4 || step == 5 || step == 6
            is_drag_slider :: step == 5 || step == 6
            is_multi_components :: step == 6

            // clear
            vars^ = LiveEditTestVars.{}
            if is_numeric {
                // "" -> 0.0f
                vars.input_text_flags |= imgui.ImGuiInputTextFlags_ParseEmptyRefVal
            }
            vars.step = cast[i32](step)
            vars.use_mixed_value = mixedvalue_step == 1
            driver.log_info(
                ctx,
                "STEP %: mixedvalue=%, is_numeric=%, is_dynamic_str=%, is_multiline=%, is_drag_slider=%",
                step,
                vars.use_live_edit,
                is_numeric,
                is_dynamic_str,
                is_multiline,
                is_drag_slider
            )
            yield(ctx)

            // Append text, validate
            test_generic_item_status_clear(status)
            item_id :: if is_multi_components { driver.get_id(ctx, "Buf/$$0") } else { driver.get_id(ctx, "Buf") }
            item_input_id(ctx, item_id)
            if is_numeric {
                key_chars(ctx, "123")
            }
            else {
                key_chars(ctx, "Hello")
            }
            im_check_eq_no_ret(ctx, status.ret_value, 0)
            // FIXME-TESTS
            im_check_eq_no_ret(ctx, status.edited, 0)
            im_check_eq_no_ret(ctx, status.deactivated, 0)
            im_check_eq_no_ret(ctx, status.deactivated_after_edit, 0)
            im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "")
            test_generic_item_status_clear(status)
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
            im_check_eq_no_ret(ctx, status.ret_value, 1)
            im_check_eq_no_ret(ctx, status.edited, 1)
            im_check_eq_no_ret(ctx, status.deactivated, 1)
            im_check_eq_no_ret(ctx, status.deactivated_after_edit, 1)
            if is_numeric {
                im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
            }
            else {
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "Hello")
            }

            // Modify text, Tab out
            test_generic_item_status_clear(status)
            item_input_id(ctx, item_id)
            im_check_eq(ctx, g.active_id, item_id)?
            key_press(ctx, key(.End))
            key_press(ctx, key(.Backspace), 5)
            key_chars(ctx, "777")
            im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "777")
            im_check_eq_no_ret(ctx, status.ret_value, 0)
            // FIXME-TESTS
            im_check_eq_no_ret(ctx, status.edited, 0)
            im_check_eq_no_ret(ctx, status.deactivated, 0)
            im_check_eq_no_ret(ctx, status.deactivated_after_edit, 0)
            if is_numeric {
                im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
            }
            else {
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "Hello")
            }
            test_generic_item_status_clear(status)
            key_press(ctx, key(.Tab))
            im_check_ne_no_ret(ctx, g.active_id, item_id)
            im_check_eq_no_ret(ctx, status.ret_value, 1)
            im_check_eq_no_ret(ctx, status.edited, 1)
            im_check_eq_no_ret(ctx, status.deactivated, 1)
            im_check_eq_no_ret(ctx, status.deactivated_after_edit, 1)
            if is_numeric {
                im_check_eq_no_ret(ctx, vars.floats[0], 777.0)
            }
            else {
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "777")
            }

            // Revert to previous text
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
            im_check_eq_no_ret(ctx, g.active_id, item_id)
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
            if is_numeric {
                key_chars(ctx, "123")
            }
            else {
                key_chars(ctx, "Hello")
            }
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))

            // Activate, validate (no changes)
            test_generic_item_status_clear(status)
            item_input_id(ctx, item_id)
            key_press(ctx, key(.End))
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
            im_check_eq_no_ret(ctx, status.activated, 1)
            im_check_eq_no_ret(ctx, status.deactivated, 1)
            check_live_edit_validation(ctx, vars)
            if is_numeric {
                test_generic_item_status_clear(status)
                item_input_id(ctx, item_id)
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "123.0")
                key_press(ctx, key(.End))
                // Remove trailing zero = same value after parsing
                key_press(ctx, key(.Backspace))
                key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
                im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "123.")
                im_check_eq_no_ret(ctx, status.activated, 1)
                im_check_eq_no_ret(ctx, status.deactivated, 1)
                check_live_edit_validation(ctx, vars)
            }

            // Activate, append, delete, validate (no changes in final output)
            test_generic_item_status_clear(status)
            item_input_id(ctx, item_id)
            key_press(ctx, key(.End))
            if is_numeric {
                key_chars(ctx, "444")
                im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "123.0444")
            }
            else {
                key_chars(ctx, "ABC")
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "Hello")
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "HelloABC")
            }
            key_press(ctx, key(.Backspace), 3)
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
            if is_numeric {
                im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "123.0")
            }
            else {
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "Hello")
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "Hello")
            }
            im_check_eq_no_ret(ctx, status.activated, 1)
            im_check_eq_no_ret(ctx, status.deactivated, 1)
            // FIXME-TESTS, for Edited and DeactivatedAfterEdit when not in MixedValue mode
            check_live_edit_validation(ctx, vars)

            // Activate, append, revert (no changes in final output)
            test_generic_item_status_clear(status)
            item_input_id(ctx, item_id)
            key_press(ctx, key(.End))
            if is_numeric {
                key_chars(ctx, "456")
                im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "123.0456")
            }
            else {
                key_chars(ctx, "World")
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "Hello")
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "HelloWorld")
            }
            key_press(ctx, key(.Escape))
            if is_numeric {
                im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "123.0")
            }
            else {
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "Hello")
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "Hello")
            }
            // Note: in MixedValue=1, LiveEdit=0 mode, activate + append + revert does not mark as edited.
            im_check_eq_no_ret(ctx, status.activated, 1)
            im_check_eq_no_ret(ctx, status.deactivated, 1)
            im_check_eq_no_ret(ctx, status.ret_value, 0)
            // FIXME-TESTS
            im_check_eq_no_ret(ctx, status.edited, 0)
            // FIXME-TESTS
            im_check_eq_no_ret(ctx, status.deactivated_after_edit, 0)

            // Testing with _EscapeClearsAll clearing buffer
            if !is_drag_slider {
                vars.input_text_flags |= imgui.ImGuiInputTextFlags_EscapeClearsAll
                yield(ctx)
                test_generic_item_status_clear(status)
                item_input_id(ctx, item_id)
                key_chars(ctx, "999")
                key_press(ctx, key(.Escape))
                if is_numeric {
                    im_check_eq_no_ret(ctx, vars.floats[0], 123.0)
                }
                else {
                    // Live buffer cleared immediately on Escape! By spec.
                    im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "")
                }
                // Edit buffer cleared
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "")
                key_press(ctx, key(.Escape))
                im_check_eq_no_ret(ctx, status.ret_value, 1)
                im_check_eq_no_ret(ctx, status.deactivated, 1)
                im_check_eq_no_ret(ctx, status.deactivated_after_edit, 1)
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "")

                // Testing with _EscapeClearsAll clearing buffer, part 2
                test_generic_item_status_clear(status)
                item_input_id(ctx, item_id)
                key_chars(ctx, "999")
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "")
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "999")
                key_press(ctx, key(.Escape))
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "")
                im_check_str_eq_no_ret(ctx, imgui.input_text_state_get_text(state), "")
                key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
                im_check_eq_no_ret(ctx, status.deactivated, 1)
                if vars.use_mixed_value == false {
                    im_check_eq_no_ret(ctx, status.ret_value, 0)
                    im_check_eq_no_ret(ctx, status.deactivated_after_edit, 0)
                }
                else {
                    // MixedValue mode: validation always apply edit
                    im_check_eq_no_ret(ctx, status.ret_value, 1)
                    im_check_eq_no_ret(ctx, status.deactivated_after_edit, 1)
                }
                im_check_str_eq_no_ret(ctx, live_edit_test_vars_get_str(vars), "")

                vars.input_text_flags &= ~imgui.ImGuiInputTextFlags_EscapeClearsAll
            }

            // Misc
            if is_drag_slider {
                item_input_id(ctx, item_id)
                key_chars_replace_enter(ctx, "456")
                im_check_eq_no_ret(ctx, vars.floats[0], 456.0)
                item_drag_with_delta_id(ctx, item_id, f32.[-100, 0])
                im_check_lt_no_ret(ctx, vars.floats[0], 456.0)
                im_check_eq(ctx, g.active_id, 0)?
                yield(ctx, 2)
                item_input_id(ctx, item_id)
                im_check_eq(ctx, g.active_id, item_id)?
                key_chars_append(ctx, "222")
                im_check_lt_no_ret(ctx, vars.floats[0], 456.0)
                key_press(ctx, key(.Enter))
                im_check_lt_no_ret(ctx, vars.floats[0], 456222.0)

                // Verify that Ctrl+Clicking on a previous widget after a non-committed edit works
                item_input_id(ctx, item_id)
                key_chars_replace(ctx, "333")
                // Ctrl+Click
                item_input(ctx, "Step")
                im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Step"))?
            }

            key_press(ctx, key(.Escape))

            yield(ctx)
        }
    }
    return .Ok
}

/**
 * The checks widgets_status_liveedit_off repeats after a validation that changes nothing: no edit reported, unless in
 * MixedValue mode, where validation always applies the edit.
 */
check_live_edit_validation :: fn(ctx : ptr[mut ImGuiTestContext], vars : ptr[LiveEditTestVars]) {
    status :: &vars.status
    if vars.use_mixed_value == false {
        im_check_eq_no_ret(ctx, status.ret_value, 0)
        im_check_eq_no_ret(ctx, status.edited, 0)
        im_check_eq_no_ret(ctx, status.deactivated_after_edit, 0)
    }
    else {
        // MixedValue mode: validation always apply edit
        im_check_eq_no_ret(ctx, status.ret_value, 1)
        im_check_eq_no_ret(ctx, status.edited, 1)
        im_check_eq_no_ret(ctx, status.deactivated_after_edit, 1)
    }
}

// [SECTION] widgets_status_deactivate_interrupted

/** Test the IsItemDeactivatedXXX() functions while interrupted (#5184, #5904, #6766, #8303, #8004?). */
widgets_status_deactivate_interrupted #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_status_deactivate_interrupted",
            gui_func = widgets_status_deactivate_interrupted_gui,
            test_func = widgets_status_deactivate_interrupted_test,
        }
    )
}

/** The Begin/EndPopupModal() pair widgets_status_deactivate_interrupted opens with a shortcut, closed with Escape. */
deactivate_interrupted_modal :: fn(g : ptr[mut imgui.ImGuiContext], name : string) {
    if imgui.begin_popup_modal(g, name) {
        imgui.text(g, "Interrupted!")
        if imgui.shortcut(g, key(.Escape)) {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
}

widgets_status_deactivate_interrupted_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.slider_int(g, "Step", &vars.step, 0, 2, "%", imgui.ImGuiSliderFlags_None)

    _ = imgui.button_ex(g, "Right click (1)", f32.[0, 0], imgui.ImGuiButtonFlags_MouseButtonRight)
    imgui.text(g, "F1 to ClearActiveID()")
    imgui.text(g, "F2 to SetWindowFocus(NULL)")
    imgui.text(g, "F3 to Open Modal")
    if imgui.shortcut(g, key(.F1), imgui.ImGuiInputFlags_RouteGlobal) {
        imgui.clear_active_id(g)
    }
    if imgui.shortcut(g, key(.F2), imgui.ImGuiInputFlags_RouteGlobal) {
        imgui.set_window_focus_none(g)
    }
    if imgui.shortcut(g, key(.F3), imgui.ImGuiInputFlags_RouteGlobal) {
        _ = imgui.open_popup(g, "Modal 1", imgui.ImGuiPopupFlags_None)
    }
    deactivate_interrupted_modal(g, "Modal 1")

    ret := false
    /*
     * if (ImGui::GetActiveID() != ctx->GetID("//Test Window/Field"))
     *    vars.Str1[0] = 0;
     */

    color_3 :: cast[ptr[mut f32[3]]](cast[rawptr](&vars.color_1))
    if vars.step == 0 {
        ret = imgui.input_text(g, "Field", vars.str_1)
    }
    else if vars.step == 1 {
        _ = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0])
    }
    else if vars.step == 2 {
        ret = imgui.slider_float3(g, "Slider3", color_3, 0.0, 1.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    }
    else if vars.step == 3 {
        ret = imgui.input_float3(g, "InputFloat3", color_3, "%{.3}", imgui.ImGuiInputTextFlags_None)
    }
    else if vars.step == 4 {
        ret = imgui.input_float3(g, "InputFloat3", color_3, "%{.3}", imgui.ImGuiInputTextFlags_EnterReturnsTrue)
    }
    test_generic_item_status_query_inc(g, &vars.status, ret)

    is_item_activated :: imgui.is_item_activated(g)
    if is_item_activated {
        vars.str_1[0] = 0
    }

    _ = imgui.button_ex(g, "Right click (2)", f32.[0, 0], imgui.ImGuiButtonFlags_MouseButtonRight)
    imgui.text(g, "F5 to ClearActiveID()")
    imgui.text(g, "F6 to SetWindowFocus(NULL)")
    imgui.text(g, "F7 to Open Modal")
    if imgui.shortcut(g, key(.F5), imgui.ImGuiInputFlags_RouteGlobal) {
        imgui.clear_active_id(g)
    }
    if imgui.shortcut(g, key(.F6), imgui.ImGuiInputFlags_RouteGlobal) {
        imgui.set_window_focus_none(g)
    }
    if imgui.shortcut(g, key(.F7), imgui.ImGuiInputFlags_RouteGlobal) {
        _ = imgui.open_popup(g, "Modal 2", imgui.ImGuiPopupFlags_None)
    }
    deactivate_interrupted_modal(g, "Modal 2")

    imgui.text(g, "F9 to Clear underlying data")
    if imgui.shortcut(g, key(.F9), imgui.ImGuiInputFlags_RouteGlobal) {
        vars.str_1[0] = 0
        vars.color_1 = f32.[0, 0, 0, 0]
    }
    imgui.end(g)
    return .Ok
}

widgets_status_deactivate_interrupted_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Accumulate return values over several frames/action into each bool
    vars :: &ctx.generic_vars
    status :: &vars.status
    g :: ctx.ui_context

    set_ref(ctx, "Test Window")
    for step in 0..<5 {
        vars.step = cast[i32](step)

        substeps_count :: if step == 2 { 10 } else { 8 }
        for substep in 0..<substeps_count {
            driver.log_info(ctx, "STEP %,%", vars.step, substep)
            vars.str_1[0] = 0
            vars.color_1 = f32.[0, 0, 0, 0]
            yield(ctx, 3)

            if step == 2 {
                item_input(ctx, "Slider3/$$1")
            }
            else if step == 3 || step == 4 {
                item_input(ctx, "InputFloat3/$$1")
            }
            else {
                item_input(ctx, "Field")
            }
            key_chars(ctx, "0.5")
            test_generic_item_status_clear(status)
            odd :: (substep & 1) != 0
            if substep / 2 == 0 {
                item_click(ctx, if odd { "Right click (2)" } else { "Right click (1)" }, .Right)
            }
            else if substep / 2 == 1 {
                // ClearActiveID() before/after active id
                key_press(ctx, key(if odd { imgui.ImGuiKey.F5 } else { imgui.ImGuiKey.F1 }))
            }
            else if substep / 2 == 2 {
                // SetWindowFocus(NULL) before/after active id
                key_press(ctx, key(if odd { imgui.ImGuiKey.F6 } else { imgui.ImGuiKey.F2 }))
            }
            else if substep / 2 == 3 {
                // OpenModal before/after active id
                key_press(ctx, key(if odd { imgui.ImGuiKey.F7 } else { imgui.ImGuiKey.F3 }))
            }
            else if substep / 2 == 4 {
                // Go to next/prev field
                key_press(ctx, if odd { imgui.ImGuiMod_Shift | key(.Tab) } else { key(.Tab) })
            }
            im_check(ctx, status.deactivated == 1 && status.deactivated_after_edit == 1)?
            if substep / 2 == 4 {
                // Tabbed
                im_check_ne(ctx, g.active_id, 0)?
            }
            else {
                // Interrupted
                im_check_eq(ctx, g.active_id, 0)?
            }
            if step == 2 || step == 3 || step == 4 {
                // SliderFloat3, InputFloat3
                im_check_eq(ctx, vars.color_1.y, 0.5)?
            }
            else {
                // InputText/InputTextMultiline
                im_check_str_eq(ctx, c_string(vars.str_1), "0.5")?
            }
            if substep == 6 || substep == 7 {
                // Close modal
                key_press(ctx, key(.Escape))
            }

            yield(ctx, 10)
        }
    }
    return .Ok
}

// [SECTION] widgets_status_multicomponent

/** Test the IsItemDeactivatedXXX() functions (e.g. #2550, #1875). */
widgets_status_multicomponent #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_status_multicomponent",
            gui_func = widgets_status_multicomponent_gui,
            test_func = widgets_status_multicomponent_test,
        }
    )
}

widgets_status_multicomponent_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.checkbox_flags(
        g,
        "ImGuiInputTextFlags_EnterReturnsTrue",
        &vars.input_text_flags,
        imgui.ImGuiInputTextFlags_EnterReturnsTrue
    )
    use_liveedit :: vars.bool_1
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInput, use_liveedit)
    ret :: imgui.input_float4(
        g,
        "Field",
        cast[ptr[mut f32[4]]](cast[rawptr](&vars.float_array)),
        "%{.3}",
        vars.input_text_flags
    )
    imgui.pop_item_flag(g)
    test_generic_item_status_query_inc(g, &vars.status, ret)
    imgui.end(g)
    return .Ok
}

widgets_status_multicomponent_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Accumulate return values over several frames/action into each bool
    vars :: &ctx.generic_vars
    status :: &vars.status

    set_ref(ctx, "Test Window")
    field_0 :: driver.get_id(ctx, "Field/$$0")
    field_1 :: driver.get_id(ctx, "Field/$$1")
    // ImGuiID field_2 = ctx->GetID("Field/$$2"));

    for step_liveedit in 0..<2 {
        for step in 0..<2 {
            test_generic_vars_clear(vars)
            vars.input_text_flags = if step == 0 {
                imgui.ImGuiInputTextFlags_None
            }
            else {
                imgui.ImGuiInputTextFlags_EnterReturnsTrue
            }
            vars.bool_1 = step_liveedit == 0
            use_liveedit :: vars.bool_1
            enter_returns_true :: (vars.input_text_flags & imgui.ImGuiInputTextFlags_EnterReturnsTrue) != 0
            yield(ctx)

            // Testing activation/deactivation flags
            item_click_id(ctx, field_0)
            im_check(
                ctx,
                status.ret_value == 0
                    && status.activated == 1
                    && status.deactivated == 0
                    && status.deactivated_after_edit == 0
            )?
            test_generic_item_status_clear(status)
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Enter))
            if enter_returns_true {
                im_check(ctx, status.ret_value == 1)?
            }
            else {
                im_check(ctx, status.ret_value == 0)?
            }
            im_check(ctx, status.activated == 0 && status.deactivated == 1 && status.deactivated_after_edit == 0)?
            test_generic_item_status_clear(status)

            // Testing validation with Return after editing
            item_click_id(ctx, field_0)
            test_generic_item_status_clear(status)
            key_chars_append(ctx, "123")
            if enter_returns_true || !use_liveedit {
                im_check(ctx, status.ret_value == 0)?
            }
            else {
                im_check(ctx, status.ret_value >= 1)?
            }
            if use_liveedit {
                im_check(ctx, status.activated == 0 && status.deactivated == 0 && status.edited >= 1)?
            }
            else {
                im_check(ctx, status.activated == 0 && status.deactivated == 0 && status.edited == 0)?
            }
            test_generic_item_status_clear(status)
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Enter))
            if enter_returns_true || !use_liveedit {
                im_check(ctx, status.ret_value == 1)?
            }
            else {
                im_check(ctx, status.ret_value == 0)?
            }
            im_check(ctx, status.activated == 0 && status.deactivated == 1)?
            test_generic_item_status_clear(status)

            // Testing validation with Tab after editing
            item_click_id(ctx, field_0)
            key_chars_append(ctx, "456")
            test_generic_item_status_clear(status)
            key_press(ctx, key(.Tab))
            if use_liveedit || enter_returns_true {
                im_check(ctx, status.ret_value == 0)?
            }
            else {
                im_check(ctx, status.ret_value == 1)?
            }
            im_check(ctx, status.activated == 1 && status.deactivated == 1 && status.deactivated_after_edit == 1)?
            test_generic_item_status_clear(status)

            /*
             * Testing Edited flag on all components
             * FIXME-TESTS: Should not be necessary!
             */
            item_click_id(ctx, field_1)
            item_click_id(ctx, field_0)
            key_chars_append(ctx, "111")
            if use_liveedit {
                im_check(ctx, status.edited >= 1)?
            }
            else {
                im_check(ctx, status.edited == 0)?
            }
            key_press(ctx, key(.Tab))
            /*
             * Requires AnyIdHasBeenEditedThisFrame logic. Otherwise fails with LiveEdit=0 and SliderFloat4: tabbing
             * activate Y, EndGroup() doesn't grab the X edit.
             */
            im_check(ctx, status.edited >= 1)?
            test_generic_item_status_clear(status)
            key_chars_append(ctx, "222")
            if use_liveedit {
                im_check(ctx, status.edited >= 1)?
            }
            else {
                im_check(ctx, status.edited == 0)?
            }
            key_press(ctx, key(.Tab))
            // "
            im_check(ctx, status.edited >= 1)?
            test_generic_item_status_clear(status)
            key_chars_append(ctx, "333")
            if use_liveedit {
                im_check(ctx, status.edited >= 1)?
            }
            else {
                im_check(ctx, status.edited == 0)?
            }

            key_press(ctx, key(.Escape))
        }
    }
    return .Ok
}

// [SECTION] widgets_status_inputfloat_format_mismatch

/** Test the IsItemEdited() function when input vs output format are not matching. */
widgets_status_inputfloat_format_mismatch #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_status_inputfloat_format_mismatch",
            gui_func = widgets_status_inputfloat_format_mismatch_gui,
            test_func = widgets_status_inputfloat_format_mismatch_test,
        }
    )
}

widgets_status_inputfloat_format_mismatch_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInput, true)
    ret :: imgui.input_float(g, "Field", &vars.float_1, 0.0, 0.0, "%{.3}", imgui.ImGuiInputTextFlags_None)
    imgui.pop_item_flag(g)
    test_generic_item_status_query_inc(g, &vars.status, ret)
    imgui.end(g)
    return .Ok
}

widgets_status_inputfloat_format_mismatch_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    status :: &vars.status

    // Input "1" which will be formatted as "1.000", make sure we don't report IsItemEdited() multiple times!
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")
    key_chars_append(ctx, "1")
    im_check(
        ctx,
        status.ret_value == 1
            && status.edited == 1
            && status.activated == 1
            && status.deactivated == 0
            && status.deactivated_after_edit == 0
    )?
    yield(ctx)
    yield(ctx)
    im_check(ctx, status.edited == 1)?
    return .Ok
}

// [SECTION] widgets_overlap_1

/** widgets_overlap_1's, widgets_overlap_2's and widgets_overlap_3_timing's variables. */
OverlapTestVars :: struct {
    status : ImGuiTestGenericItemStatus[6],
    int_1 : i32,
}

/** Test overlapping widgets. */
widgets_overlap_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_overlap_1",
            gui_func = widgets_overlap_1_gui,
            test_func = widgets_overlap_1_test,
        },
        OverlapTestVars.{}
    )
}

widgets_overlap_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[OverlapTestVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    p :: imgui.get_cursor_screen_pos(g)
    imgui.set_next_item_allow_overlap(g)
    button_0_pressed :: imgui.button_ex(g, "00000", f32.[50, 50], imgui.ImGuiButtonFlags_AllowOverlap)
    test_generic_item_status_query_inc(g, &vars.status[0], button_0_pressed)

    imgui.set_cursor_screen_pos(g, p + f32.[20, 25])
    button_1_pressed :: imgui.button(g, "11111", f32.[50, 25])
    test_generic_item_status_query_inc(g, &vars.status[1], button_1_pressed)

    imgui.end(g)
    return .Ok
}

widgets_overlap_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[OverlapTestVars](ctx)
    set_ref(ctx, "Test Window")

    p :: item_info(ctx, "00000").rect_full.min

    mouse_move_to_pos(ctx, p - f32.[10, 10])
    test_generic_item_status_clear(&vars.status[0])
    test_generic_item_status_clear(&vars.status[1])

    // Mouse directly to overlap
    mouse_teleport_to_pos(ctx, p + f32.[25, 30])
    yield(ctx, 2)
    im_check(ctx, vars.status[0].hovered == 0)?
    im_check(ctx, vars.status[1].hovered > 0)?

    mouse_click(ctx)
    im_check(ctx, vars.status[0].ret_value == 0)?
    im_check(ctx, vars.status[0].active == 0)?
    im_check(ctx, vars.status[1].ret_value == 1)?
    im_check(ctx, vars.status[1].active > 0)?
    return .Ok
}

// [SECTION] widgets_overlap_2

/** Test overlap mode on various widgets. */
widgets_overlap_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_overlap_2",
            gui_func = widgets_overlap_2_gui,
            test_func = widgets_overlap_2_test,
        },
        OverlapTestVars.{}
    )
}

widgets_overlap_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[OverlapTestVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    imgui.set_next_item_width(g, 200.0)
    imgui.set_next_item_allow_overlap(g)
    ret := imgui.slider_int(g, "##Slider", &vars.int_1, 0, 10, "%", imgui.ImGuiSliderFlags_None)
    test_generic_item_status_query_inc(g, &vars.status[0], ret)

    r :: imgui.ImRect.{min = imgui.get_item_rect_min(g), max = imgui.get_item_rect_max(g)}
    imgui.set_cursor_screen_pos(g, f32.[r.max.x - 40, r.min.y])
    ret = imgui.button(g, "Button")
    test_generic_item_status_query_inc(g, &vars.status[1], ret)

    imgui.end(g)
    return .Ok
}

widgets_overlap_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[OverlapTestVars](ctx)
    set_ref(ctx, "Test Window")

    mouse_move(ctx, "##Slider", ImGuiTestOpFlags_MoveToEdgeL)
    test_generic_item_status_clear(&vars.status[0])
    test_generic_item_status_clear(&vars.status[1])
    mouse_down(ctx, .Left)
    im_check(ctx, vars.int_1 == 0)?
    mouse_move(ctx, "##Slider", ImGuiTestOpFlags_MoveToEdgeR)
    im_check(ctx, vars.int_1 == 10)?
    im_check(ctx, vars.status[0].hovered > 0)?
    im_check(ctx, vars.status[1].hovered == 0)?
    mouse_up(ctx, .Left)
    test_generic_item_status_clear(&vars.status[0])
    test_generic_item_status_clear(&vars.status[1])
    yield(ctx)
    im_check(ctx, vars.status[0].hovered == 0)?
    im_check(ctx, vars.status[1].hovered > 0)?
    mouse_click(ctx, .Left)
    im_check(ctx, vars.status[0].activated == 0)?
    im_check(ctx, vars.status[1].activated > 0)?
    return .Ok
}

// [SECTION] widgets_overlap_3_timing

/** Test timing of overlap mode. */
widgets_overlap_3_timing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_LAYOUT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_overlap_3_timing",
            gui_func = widgets_overlap_3_timing_gui,
            test_func = widgets_overlap_3_timing_test,
        },
        OverlapTestVars.{}
    )
}

widgets_overlap_3_timing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[OverlapTestVars](ctx)
    // Ensure visible as we'll teleport to pos without full on MouseMove() calls
    imgui.set_next_window_pos(g, main_viewport_pos(g))
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    /*
     * Not overlapping but verify how AllowOverlap mode after timing
     * FIXME-TESTS: Testing is_item_hovered() timing but not button hover color timing. Expand test by using hovered_id
     */
    {
        imgui.separator_text(g, "#7514")
        imgui.set_next_item_allow_overlap(g)
        button_0_pressed :: imgui.button(g, "Button0", f32.[120.0, 50.0])
        button_0_hovered :: imgui.is_item_hovered(g)
        test_generic_item_status_query_inc(g, &vars.status[0], button_0_pressed)

        button_1_pressed :: imgui.button(g, "Button1", f32.[120.0, 50.0])
        button_1_hovered :: imgui.is_item_hovered(g)
        test_generic_item_status_query_inc(g, &vars.status[1], button_1_pressed)

        imgui.text(g, "%", if button_0_hovered { "Button 0 hovered" } else { "" })
        imgui.text(g, "%", if button_1_hovered { "Button 1 hovered" } else { "" })
    }
    {
        imgui.separator_text(g, "#7515")
        pos := imgui.get_cursor_pos(g)

        imgui.set_next_item_allow_overlap(g)
        button_2_pressed :: imgui.button(g, "Button2", f32.[120.0, 50.0])
        button_2_hovered :: imgui.is_item_hovered(g)
        test_generic_item_status_query_inc(g, &vars.status[2], button_2_pressed)

        pos.y += 25
        imgui.set_cursor_pos(g, pos)
        // # button or dummy, irrelevant
        button_3_pressed :: imgui.button(g, "Button3", f32.[120.0, 50.0])
        button_3_hovered :: imgui.is_item_hovered(g)
        test_generic_item_status_query_inc(g, &vars.status[3], button_3_pressed)

        imgui.text(g, "%", if button_2_hovered { "Button 2 hovered" } else { "" })
        imgui.text(g, "%", if button_3_hovered { "Button 3 hovered" } else { "" })
    }
    {
        imgui.separator_text(g, "No set_next_item_allow_overlap()")
        pos := imgui.get_cursor_pos(g)

        button_4_pressed :: imgui.button(g, "Button4", f32.[120.0, 50.0])
        button_4_hovered :: imgui.is_item_hovered(g)
        test_generic_item_status_query_inc(g, &vars.status[4], button_4_pressed)

        pos.y += 25
        imgui.set_cursor_pos(g, pos)
        // # button or dummy, irrelevant
        button_5_pressed :: imgui.button(g, "Button5", f32.[120.0, 50.0])
        button_5_hovered :: imgui.is_item_hovered(g)
        test_generic_item_status_query_inc(g, &vars.status[5], button_5_pressed)

        imgui.text(g, "%", if button_4_hovered { "Button 4 hovered" } else { "" })
        imgui.text(g, "%", if button_5_hovered { "Button 5 hovered" } else { "" })
    }
    imgui.end(g)
    return .Ok
}

widgets_overlap_3_timing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[OverlapTestVars](ctx)
    set_ref(ctx, "Test Window")

    // Query ahead to avoid messing with precise frame timing
    button0_rect := item_info(ctx, "Button0").rect_full
    button1_rect := item_info(ctx, "Button1").rect_full
    button2_rect := item_info(ctx, "Button2").rect_full
    button4_rect := item_info(ctx, "Button4").rect_full

    // Test setup from #7514 (mostly timing)
    mouse_move(ctx, "Button0")
    test_generic_item_status_clear(&vars.status[0])
    test_generic_item_status_clear(&vars.status[1])
    yield(ctx, 3)
    im_check_eq(ctx, vars.status[0].hovered, 3)?
    im_check_eq(ctx, vars.status[1].hovered, 0)?

    mouse_teleport_to_pos(ctx, imgui.rect_get_center(&button1_rect), ImGuiTestOpFlags_NoYield)
    yield(ctx)
    im_check_eq(ctx, vars.status[0].hovered, 3)?
    im_check_eq(ctx, vars.status[1].hovered, 1)?
    yield(ctx)
    im_check_eq(ctx, vars.status[0].hovered, 3)?
    im_check_eq(ctx, vars.status[1].hovered, 2)?

    mouse_teleport_to_pos(ctx, imgui.rect_get_center(&button0_rect), ImGuiTestOpFlags_NoYield)
    yield(ctx)
    // On this frame nothing is hovered (#7514)
    im_check_eq(ctx, vars.status[0].hovered, 3)?
    im_check_eq(ctx, vars.status[1].hovered, 2)?
    yield(ctx)
    // Resume hovering
    im_check_eq(ctx, vars.status[0].hovered, 4)?
    im_check_eq(ctx, vars.status[1].hovered, 2)?

    /*
     * Test setup from #7515 (timing + duplicate hover)
     * Top: not overlapping Button 3
     */
    mouse_teleport_to_pos(ctx, imgui.rect_get_tl(&button2_rect))
    test_generic_item_status_clear(&vars.status[2])
    test_generic_item_status_clear(&vars.status[3])
    yield(ctx, 3)
    im_check_eq(ctx, vars.status[2].hovered, 3)?
    im_check_eq(ctx, vars.status[3].hovered, 0)?
    // Overlapping Button 2 and Button 3
    mouse_teleport_to_pos(
        ctx,
        f32.[imgui.rect_get_center(&button2_rect).x, button2_rect.max.y - 1],
        ImGuiTestOpFlags_NoYield
    )
    yield(ctx)
    // FIXME: #7515: two items reporting as is_item_hovered()
    im_check_eq(ctx, vars.status[2].hovered, 4)?
    // FIXME: #7515
    im_check_eq(ctx, vars.status[3].hovered, 1)?
    yield(ctx)
    im_check_eq(ctx, vars.status[2].hovered, 4)?
    im_check_eq(ctx, vars.status[3].hovered, 2)?

    /*
     * Test how is_item_hovered() doesn't mind g.hovered_id, probaaaably should?
     * Top: not overlapping Button 4
     */
    mouse_teleport_to_pos(ctx, imgui.rect_get_tl(&button4_rect))
    test_generic_item_status_clear(&vars.status[4])
    test_generic_item_status_clear(&vars.status[5])
    yield(ctx, 3)
    im_check_eq(ctx, vars.status[4].hovered, 3)?
    im_check_eq(ctx, vars.status[5].hovered, 0)?
    // Overlapping Button 4 and Button 5
    mouse_teleport_to_pos(
        ctx,
        f32.[imgui.rect_get_center(&button4_rect).x, button4_rect.max.y - 1],
        ImGuiTestOpFlags_NoYield
    )
    yield(ctx)
    // FIXME: Two items always reporting as is_item_hovered()
    im_check_eq(ctx, vars.status[4].hovered, 4)?
    im_check_eq(ctx, vars.status[5].hovered, 1)?
    yield(ctx)
    // FIXME: Two items always reporting as is_item_hovered()
    im_check_eq(ctx, vars.status[4].hovered, 5)?
    im_check_eq(ctx, vars.status[5].hovered, 2)?
    return .Ok
}

// [SECTION] widgets_inputscalar_input

/** widgets_inputscalar_input's and widgets_inputscalar_step's variables. */
InputScalarStepVars :: struct {
    int_    : i32,
    float_  : f32,
    double_ : f64,
    flags   : imgui.ImGuiInputTextFlags,
}

/** What the input_scalar tests reach: InputScalar, over InputText, with its step buttons. */
INPUT_SCALAR_TESTS_PORTED :: WIDGET_TESTS_PORTED
    && imgui.WIDGETS_INPUT_SCALAR_PORTED
    && imgui.WIDGETS_INPUT_TEXT_PORTED
    && imgui.WIDGETS_DATA_TYPE_PORTED
    && imgui.WIDGETS_MAIN_PORTED

/** Check input of InputScalar(). */
widgets_inputscalar_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_SCALAR_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputscalar_input",
            gui_func = widgets_inputscalar_input_gui,
            test_func = widgets_inputscalar_input_test,
        },
        InputScalarStepVars.{}
    )
}

widgets_inputscalar_input_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputScalarStepVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    // GetID() used to cause interferences by setting g.ActiveIdIsAlive (#5181)
    _ = imgui.get_id(g, "Int")
    _ = imgui.get_id(g, "Float")
    _ = imgui.get_id(g, "Double")
    _ = imgui.input_int(g, "Int", &vars.int_, 2, 0, vars.flags)
    _ = imgui.input_float(g, "Float", &vars.float_, 1.5, 0.0, "%{.3}", vars.flags)
    _ = imgui.input_double(g, "Double", &vars.double_, 1.5, 0.0, "%{.6}", vars.flags)
    imgui.end(g)
    return .Ok
}

widgets_inputscalar_input_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputScalarStepVars](ctx)
    set_ref(ctx, "Test Window")
    flags_to_test :: imgui.ImGuiInputTextFlags.[
        imgui.ImGuiInputTextFlags_None,
        imgui.ImGuiInputTextFlags_EnterReturnsTrue
    ]
    for flags in flags_to_test {
        vars.flags = flags
        yield(ctx)
        item_input_value(ctx, "Int", 42)
        im_check(ctx, vars.int_ == 42)?
        item_input_value_float(ctx, "Float", 42.1)
        im_check(ctx, vars.float_ == 42.1)?
        item_input_value_str(ctx, "Double", "123.456789")
        im_check(ctx, vars.double_ == 123.456789)?
    }
    return .Ok
}

// [SECTION] widgets_inputscalar_step

/** Check step buttons of InputScalar(). */
widgets_inputscalar_step #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_SCALAR_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputscalar_step",
            gui_func = widgets_inputscalar_step_gui,
            test_func = widgets_inputscalar_step_test,
        },
        InputScalarStepVars.{}
    )
}

widgets_inputscalar_step_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputScalarStepVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.input_int(g, "Int", &vars.int_, 2, 100, imgui.ImGuiInputTextFlags_None)
    _ = imgui.input_float(g, "Float", &vars.float_, 1.5, 0.0, "%{.3}", imgui.ImGuiInputTextFlags_None)
    _ = imgui.input_double(g, "Double", &vars.double_, 1.5, 0.0, "%{.6}", imgui.ImGuiInputTextFlags_None)
    imgui.end(g)
    return .Ok
}

widgets_inputscalar_step_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputScalarStepVars](ctx)
    set_ref(ctx, "Test Window")

    item_click(ctx, "Int/+")
    im_check(ctx, vars.int_ == 2)?
    item_click(ctx, "Int/-")
    item_click(ctx, "Int/-")
    im_check(ctx, vars.int_ == -2)?

    item_click(ctx, "Float/+")
    im_check(ctx, vars.float_ == 1.5)?
    item_click(ctx, "Float/-")
    item_click(ctx, "Float/-")
    im_check(ctx, vars.float_ == -1.5)?

    item_click(ctx, "Double/+")
    im_check(ctx, vars.double_ == 1.5)?
    item_click(ctx, "Double/-")
    item_click(ctx, "Double/-")
    im_check(ctx, vars.double_ == -1.5)?
    return .Ok
}

// [SECTION] widgets_inputscalar_overflow

/** Test ImGui::InputScalar() handling overflow for different data types. */
widgets_inputscalar_overflow #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_DATA_TYPE_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputscalar_overflow",
            test_func = widgets_inputscalar_overflow_test,
        }
    )
}

/** '+' and '-', as DataTypeApplyOp's op. */
OP_ADD : u8 : 0x2B
OP_SUB : u8 : 0x2D

/**
 * DataTypeApplyOp(data_type, op, &value, &value, &one) for one data type: value op 1, written back into value.
 */
apply_op_one :: fn[T](data_type : imgui.ImGuiDataType, op : u8, value : T) -> T {
    one : T = 1
    v := value
    imgui.data_type_apply_op(data_type, op, cast[mut rawptr](&v), cast[rawptr](&v), cast[rawptr](&one))
    return v
}

widgets_inputscalar_overflow_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    {
        im_check(ctx, apply_op_one(.S8, OP_ADD, cast[i8](2)) == 3)?
        im_check(ctx, apply_op_one(.S8, OP_ADD, cast[i8](127)) == 127)?
        im_check(ctx, apply_op_one(.S8, OP_SUB, cast[i8](-128)) == -128)?
    }
    {
        im_check(ctx, apply_op_one(.U8, OP_ADD, cast[u8](2)) == 3)?
        im_check(ctx, apply_op_one(.U8, OP_ADD, cast[u8](255)) == 255)?
        im_check(ctx, apply_op_one(.U8, OP_SUB, cast[u8](0)) == 0)?
    }
    {
        im_check(ctx, apply_op_one(.S16, OP_ADD, cast[i16](2)) == 3)?
        im_check(ctx, apply_op_one(.S16, OP_ADD, cast[i16](32767)) == 32767)?
        im_check(ctx, apply_op_one(.S16, OP_SUB, cast[i16](-32768)) == -32768)?
    }
    {
        im_check(ctx, apply_op_one(.U16, OP_ADD, cast[u16](2)) == 3)?
        im_check(ctx, apply_op_one(.U16, OP_ADD, cast[u16](65535)) == 65535)?
        im_check(ctx, apply_op_one(.U16, OP_SUB, cast[u16](0)) == 0)?
    }
    {
        im_check(ctx, apply_op_one(.S32, OP_ADD, cast[i32](2)) == 3)?
        im_check(ctx, apply_op_one(.S32, OP_ADD, cast[i32](2147483647)) == 2147483647)?
        im_check(ctx, apply_op_one(.S32, OP_SUB, cast[i32](-2147483647 - 1)) == -2147483647 - 1)?
    }
    {
        im_check(ctx, apply_op_one(.U32, OP_ADD, cast[u32](2)) == 3)?
        im_check(ctx, apply_op_one(.U32, OP_ADD, cast[u32](4294967295)) == 4294967295)?
        im_check(ctx, apply_op_one(.U32, OP_SUB, cast[u32](0)) == 0)?
    }
    {
        im_check(ctx, apply_op_one(.S64, OP_ADD, cast[i64](2)) == 3)?
        im_check(ctx, apply_op_one(.S64, OP_ADD, cast[i64](9223372036854775807)) == 9223372036854775807)?
        im_check(ctx, apply_op_one(.S64, OP_SUB, cast[i64](-9223372036854775807 - 1)) == -9223372036854775807 - 1)?
    }
    {
        im_check(ctx, apply_op_one(.U64, OP_ADD, cast[u64](2)) == 3)?
        im_check(ctx, apply_op_one(.U64, OP_ADD, cast[u64](18446744073709551615)) == 18446744073709551615)?
        im_check(ctx, apply_op_one(.U64, OP_SUB, cast[u64](0)) == 0)?
    }
    return .Ok
}

// [SECTION] widgets_inputscalar_formats

/** widgets_inputscalar_formats's variables. */
InputScalarFormatsVars :: struct {
    /** A C string, as upstream's Str30. */
    format : u8[30],
    int_ : i32,
    /** A C string, as upstream's Str30. */
    text : u8[30],
    capture_widget : i32 = -1,
}

/** Test ImGui::InputScalar() formatting edgecases. */
widgets_inputscalar_formats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        INPUT_SCALAR_TESTS_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.IMGUI_LOGGING_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputscalar_formats",
            gui_func = widgets_inputscalar_formats_gui,
            test_func = widgets_inputscalar_formats_test,
        },
        InputScalarFormatsVars.{}
    )
}

widgets_inputscalar_formats_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputScalarFormatsVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if is_gui_func_only(ctx) {
        _ = imgui.input_text(g, "Format", vars.format)
    }

    for i in 0..<3 {
        imgui.log_to_buffer(g, -1)
        format :: c_string(vars.format)
        if i == 0 {
            _ = imgui.drag_int(g, "Drag", &vars.int_, 1.0, 0, 0, format, imgui.ImGuiSliderFlags_None)
        }
        else if i == 1 {
            _ = imgui.input_scalar(
                g,
                "Input",
                .S32,
                cast[mut rawptr](&vars.int_),
                null,
                null,
                format,
                imgui.ImGuiInputTextFlags_None
            )
        }
        else if i == 2 {
            _ = imgui.slider_int(g, "Slider", &vars.int_, -10000, 10000, format, imgui.ImGuiSliderFlags_None)
        }
        if vars.capture_widget == i {
            buffer_set(vars.text, imgui.text_buffer_c_str(&g.log_buffer))
            vars.capture_widget = -1
        }
        imgui.log_finish(g)
    }

    imgui.end(g)
    return .Ok
}

/** widgets_inputscalar_formats's capture_widget_value: what widget i logs on the next frame, cut after its "}". */
capture_widget_value :: fn(ctx : ptr[mut ImGuiTestContext], vars : ptr[mut InputScalarFormatsVars], i : i32) -> string {
    buffer_set(vars.text, "")
    vars.capture_widget = i
    yield(ctx)
    // Strip widget name
    text :: c_string(vars.text)
    match strings.find(text, "}") {
        case Some(curly) => buffer_set(vars.text, strings.slice(text, 0, curly + 1))
        case None => {}
    }
    return c_string(vars.text)
}

widgets_inputscalar_formats_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputScalarFormatsVars](ctx)
    set_ref(ctx, "Test Window")

    widget_names :: string.["Drag", "Input", "Slider"]
    for widget_name, n in widget_names {
        i :: cast[i32](n)
        driver.log_debug(ctx, "Widget: %", widget_name)

        vars.int_ = 0
        // Upstream's "%03X"
        buffer_set(vars.format, "%{03X}")
        item_input(ctx, widget_name)
        key_chars_replace_enter(ctx, "7b")
        im_check_str_eq(ctx, capture_widget_value(ctx, vars, i), "{ 07B }")?
        im_check_eq(ctx, vars.int_, 0x7B)?

        vars.int_ = 0
        item_input(ctx, widget_name)
        key_chars_replace_enter(ctx, "FF")
        im_check_str_eq(ctx, capture_widget_value(ctx, vars, i), "{ 0FF }")?
        im_check_eq(ctx, vars.int_, 0xFF)?

        vars.int_ = 0
        item_input(ctx, widget_name)
        key_chars_replace_enter(ctx, "1FF")
        im_check_str_eq(ctx, capture_widget_value(ctx, vars, i), "{ 1FF }")?
        im_check_eq(ctx, vars.int_, 0x1FF)?

        vars.int_ = 0
        // Upstream's "%03d"
        buffer_set(vars.format, "%{03}")
        item_input(ctx, widget_name)
        key_chars_replace_enter(ctx, "1234")
        im_check_str_eq(ctx, capture_widget_value(ctx, vars, i), "{ 1234 }")?
        im_check_eq(ctx, vars.int_, 1234)?

        vars.int_ = 0
        buffer_set(vars.format, "%{03}")
        item_input(ctx, widget_name)
        key_chars_replace_enter(ctx, "1235")
        im_check_str_eq(ctx, capture_widget_value(ctx, vars, i), "{ 1235 }")?
        im_check_eq(ctx, vars.int_, 1235)?

        vars.int_ = 0
        // Upstream's "%.03d"
        buffer_set(vars.format, "%{.03}")
        item_input(ctx, widget_name)
        key_chars_replace_enter(ctx, "1236")
        im_check_str_eq(ctx, capture_widget_value(ctx, vars, i), "{ 1236 }")?
        im_check_eq(ctx, vars.int_, 1236)?

        // No % in format (e.g. #9385)
        vars.int_ = 0
        buffer_set(vars.format, "WOW!")
        item_input(ctx, widget_name)
        key_chars_replace_enter(ctx, "1237")
        im_check_eq(ctx, vars.int_, 1237)?
    }
    return .Ok
}

// [SECTION] widgets_tabbar_drawcalls

/** Test that tight tab bar does not create extra drawcalls. */
widgets_tabbar_drawcalls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_drawcalls",
            gui_func = widgets_tabbar_drawcalls_gui,
            test_func = widgets_tabbar_drawcalls_test,
        }
    )
}

widgets_tabbar_drawcalls_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.begin_tab_bar(g, "Tab Drawcalls", imgui.ImGuiTabBarFlags_None) {
        for i in 0..<20 {
            storage : u8[64]
            if begin_tab_item_no_close(g, format_into(storage, "Tab %", i), imgui.ImGuiTabItemFlags_None) {
                imgui.end_tab_item(g)
            }
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_drawcalls_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window :: imgui.find_window_by_name(ctx.ui_context, "Test Window") or_return im_check(ctx, false)
    window_resize(ctx, "Test Window", f32.[300, 300])
    draw_calls :: window.draw_list.cmd_buffer.count
    window_resize(ctx, "Test Window", f32.[1, 1])
    // May create less :)
    im_check_ge(ctx, draw_calls, window.draw_list.cmd_buffer.count)?
    return .Ok
}

// [SECTION] widgets_tabbar_select

/** Test selection behavior of current tab (this is incomplete, mostly added to regress test for #7914). */
widgets_tabbar_select #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        TAB_BAR_TESTS_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_select",
            gui_func = widgets_tabbar_select_gui,
            test_func = widgets_tabbar_select_test,
        }
    )
}

widgets_tabbar_select_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    // Open popup
    vars.int_2 = -1
    if imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_Reorderable) {
        for n in 0..<4 {
            storage : u8[64]
            open :: begin_tab_item_no_close(g, format_into(storage, "Tab %", n), imgui.ImGuiTabItemFlags_None)
            if open {
                vars.int_1 = cast[i32](n)
                imgui.end_tab_item(g)
            }

            /*
             * Intentionally test for is_mouse_clicked() and not is_mouse_released() to test for #7914 where release
             * reselected and closed popup. Note that #7914 was on docked begin(), here we test at a lower level. But
             * popup id becomes slightly more awkward if we had this code inside the begin_tab_item() block.
             */
            if imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenBlockedByPopup)
                && imgui.is_mouse_clicked(g, .Right) {
                _ = imgui.open_popup(g, format_into(storage, "Popup %", n), imgui.ImGuiPopupFlags_None)
            }
            if imgui.begin_popup(g, format_into(storage, "Popup %", n), imgui.ImGuiWindowFlags_None) {
                vars.int_2 = cast[i32](n)
                imgui.text(g, "Popup %", n)
                _ = imgui.menu_item(g, "Close", "", false, true)
                imgui.end_popup(g)
            }
        }
        imgui.end_tab_bar(g)

        imgui.separator(g)
        imgui.text(g, "selected: %, open: %", vars.int_1, vars.int_2)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_select_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    mouse_move(ctx, "TabBar/Tab 1")
    mouse_click(ctx)
    // Tab selected
    im_check(ctx, vars.int_1 == 1)?
    // Popup not open
    im_check(ctx, vars.int_2 == -1)?
    mouse_move(ctx, "TabBar/Tab 0")
    mouse_down(ctx, .Right)
    // Takes an extra frame
    yield(ctx)
    // Tab selected
    im_check(ctx, vars.int_1 == 0)?
    // Popup open
    im_check(ctx, vars.int_2 == 0)?
    sleep_short(ctx)
    mouse_down(ctx, .Left)
    // Tab selected
    im_check(ctx, vars.int_1 == 0)?
    // Popup still open
    im_check(ctx, vars.int_2 == 0)?
    return .Ok
}

// [SECTION] widgets_tabbar_order

/** Test order of tabs in a tab bar. */
widgets_tabbar_order #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_order",
            gui_func = widgets_tabbar_order_gui,
            test_func = widgets_tabbar_order_test,
        }
    )
}

widgets_tabbar_order_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    storage : u8[64]
    for n in 0..<4 {
        _ = imgui.checkbox(g, format_into(storage, "Open Tab %", n), &vars.bool_array[n])
    }
    if imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_Reorderable) {
        for n in 0..<4 {
            if vars.bool_array[n]
                && imgui.begin_tab_item(
                    g,
                    format_into(storage, "Tab %", n),
                    &vars.bool_array[n],
                    imgui.ImGuiTabItemFlags_None
                ) {
                imgui.end_tab_item(g)
            }
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_order_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    // FIXME-TESTS: Helper function?
    tab_bar :: imgui.pool_get_or_add_by_key(&g.tab_bars, driver.get_id(ctx, "TabBar"))
    im_check(ctx, tab_bar.tabs.count == 0)?

    vars.bool_array[0] = true
    vars.bool_array[1] = true
    vars.bool_array[2] = true
    yield(ctx)
    // Important: so tab layout are correct for tab_close()
    yield(ctx)
    /*
     * Following "widgets_tabbar_select" // FIXME-TESTS: May be worth considering a second attempt in mouse_move() when
     * item has moved?
     */
    yield(ctx)
    im_check(ctx, tab_bar.tabs.count == 3)?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 0), "Tab 0")?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 1), "Tab 1")?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 2), "Tab 2")?

    tab_close(ctx, "TabBar/Tab 1")
    yield(ctx)
    yield(ctx)
    im_check(ctx, vars.bool_array[1] == false)?
    im_check(ctx, tab_bar.tabs.count == 2)?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 0), "Tab 0")?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 1), "Tab 2")?

    vars.bool_array[1] = true
    yield(ctx)
    im_check(ctx, tab_bar.tabs.count == 3)?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 0), "Tab 0")?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 1), "Tab 2")?
    im_check_str_eq(ctx, tab_name_at(tab_bar, 2), "Tab 1")?
    return .Ok
}

// [SECTION] widgets_tabbar_size

/** widgets_tabbar_size's variables. */
TabBarVars :: struct {
    has_close_button : bool,
    expected_width : f32,
}

/** (Attempt to) Test that tab bar declares its unclipped size. */
widgets_tabbar_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_size",
            gui_func = widgets_tabbar_size_gui,
            test_func = widgets_tabbar_size_test,
        },
        TabBarVars.{}
    )
}

widgets_tabbar_size_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarVars](ctx)

    /*
     * FIXME-TESTS: Ideally we would test variation of with/without ImGuiTabBarFlags_TabListPopupButton, but we'd need
     * to know its width...
     */
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.checkbox(g, "HasCloseButton", &vars.has_close_button)
    if imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_None) {
        vars.expected_width = 0.0
        for i in 0..<3 {
            storage : u8[64]
            label :: format_into(storage, "TabItem %", i)
            tab_open := true
            opened :: if vars.has_close_button {
                imgui.begin_tab_item(g, label, &tab_open, imgui.ImGuiTabItemFlags_None)
            }
            else {
                begin_tab_item_no_close(g, label, imgui.ImGuiTabItemFlags_None)
            }
            if opened {
                imgui.end_tab_item(g)
            }
            if i > 0 {
                vars.expected_width += g.style.item_inner_spacing.x
            }
            vars.expected_width += imgui.tab_item_calc_size(g, label, vars.has_close_button).x
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_size_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window :: imgui.find_window_by_name(ctx.ui_context, "Test Window") or_return im_check(ctx, false)
    vars :: get_vars[TabBarVars](ctx)

    vars.has_close_button = false
    yield(ctx)
    im_check_eq(ctx, window.dc.cursor_start_pos.x + vars.expected_width, window.dc.ideal_max_pos.x)?

    vars.has_close_button = true
    // begin_tab_bar() will submit old size --> TabBarLayout update sizes
    yield(ctx)
    // begin_tab_bar() will submit new size
    yield(ctx)
    im_check_eq(ctx, window.dc.cursor_start_pos.x + vars.expected_width, window.dc.ideal_max_pos.x)?
    return .Ok
}

// [SECTION] widgets_tabbar_tabitem_button

/** widgets_tabbar_tabitem_button's variables. */
TabBarButtonVars :: struct {
    last_clicked_button : i32 = -1,
}

/** Test TabItemButton behavior. */
widgets_tabbar_tabitem_button #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_tabitem_button",
            gui_func = widgets_tabbar_tabitem_button_gui,
            test_func = widgets_tabbar_tabitem_button_test,
        },
        TabBarButtonVars.{}
    )
}

widgets_tabbar_tabitem_button_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarButtonVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_AlwaysAutoResize | NO_SAVED)
    if imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_None) {
        if imgui.tab_item_button(g, "1", imgui.ImGuiTabItemFlags_None) {
            vars.last_clicked_button = 1
        }
        if imgui.tab_item_button(g, "0", imgui.ImGuiTabItemFlags_None) {
            vars.last_clicked_button = 0
        }
        if begin_tab_item_no_close(g, "Tab", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_tabitem_button_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TabBarButtonVars](ctx)
    set_ref(ctx, "Test Window/TabBar")

    im_check_eq(ctx, vars.last_clicked_button, -1)?
    item_click(ctx, "1")
    im_check_eq(ctx, vars.last_clicked_button, 1)?
    item_click(ctx, "Tab")
    im_check_eq(ctx, vars.last_clicked_button, 1)?
    mouse_move(ctx, "0")
    mouse_down(ctx)
    im_check_eq(ctx, vars.last_clicked_button, 1)?
    mouse_up(ctx)
    im_check_eq(ctx, vars.last_clicked_button, 0)?
    return .Ok
}

// [SECTION] widgets_tabbar_tabitem_leading_trailing

/** widgets_tabbar_tabitem_leading_trailing's variables. */
TabBarLeadingTrailingVars :: struct {
    window_auto_resize : bool = true,
    tab_bar_flags : imgui.ImGuiTabBarFlags,
    /** Upstream keeps a pointer to the tab bar; a test's variables hold no pointers, so its ID. */
    tab_bar_id : imgui.ImGuiID,
}

/** Test that tab items respects their Leading/Trailing position. */
widgets_tabbar_tabitem_leading_trailing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_tabitem_leading_trailing",
            gui_func = widgets_tabbar_tabitem_leading_trailing_gui,
            test_func = widgets_tabbar_tabitem_leading_trailing_test,
        },
        TabBarLeadingTrailingVars.{}
    )
}

widgets_tabbar_tabitem_leading_trailing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarLeadingTrailingVars](ctx)
    auto_resize :: if vars.window_auto_resize {
        imgui.ImGuiWindowFlags_AlwaysAutoResize
    }
    else {
        imgui.ImGuiWindowFlags_None
    }
    _ = imgui.begin(g, "Test Window", flags = auto_resize | NO_SAVED)
    _ = imgui.checkbox(g, "ImGuiWindowFlags_AlwaysAutoResize", &vars.window_auto_resize)
    if imgui.begin_tab_bar(g, "TabBar", vars.tab_bar_flags) {
        vars.tab_bar_id = current_tab_bar_id(g)
        // Intentionally submit Trailing tab early and Leading tabs at the end
        if begin_tab_item_no_close(g, "Trailing", imgui.ImGuiTabItemFlags_Trailing) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "Tab 0", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "Tab 1", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "Tab 2", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "Leading", imgui.ImGuiTabItemFlags_Leading) {
            imgui.end_tab_item(g)
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_tabitem_leading_trailing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarLeadingTrailingVars](ctx)

    vars.tab_bar_flags = imgui.ImGuiTabBarFlags_Reorderable | imgui.ImGuiTabBarFlags_FittingPolicyShrink
    yield(ctx)

    set_ref(ctx, "Test Window/TabBar")
    tabs :: string.["Leading", "Tab 0", "Tab 1", "Tab 2", "Trailing"]

    // Check that tabs relative order matches what we expect (which is not the same as submission order above)
    offset_x : f32 = -3.40282347e+38
    for tab in tabs {
        mouse_move(ctx, tab)
        im_check_gt(ctx, g.io.mouse_pos.x, offset_x)?
        offset_x = g.io.mouse_pos.x
    }

    tab_bar :: imgui.pool_get_by_key(&ctx.ui_context.tab_bars, vars.tab_bar_id) or_return im_check(ctx, false)

    // Test that "Leading" cannot be reordered over "Tab 0" and vice-versa
    item_drag_and_drop(ctx, "Leading", "Tab 0")
    im_check_eq(ctx, tab_id_at(tab_bar, 0), driver.get_id(ctx, "Leading"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 1), driver.get_id(ctx, "Tab 0"))?
    item_drag_and_drop(ctx, "Tab 0", "Leading")
    im_check_eq(ctx, tab_id_at(tab_bar, 0), driver.get_id(ctx, "Leading"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 1), driver.get_id(ctx, "Tab 0"))?

    // Test that "Trailing" cannot be reordered over "Tab 2" and vice-versa
    item_drag_and_drop(ctx, "Trailing", "Tab 2")
    im_check_eq(ctx, tab_id_at(tab_bar, 4), driver.get_id(ctx, "Trailing"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 3), driver.get_id(ctx, "Tab 2"))?
    item_drag_and_drop(ctx, "Tab 2", "Trailing")
    im_check_eq(ctx, tab_id_at(tab_bar, 4), driver.get_id(ctx, "Trailing"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 3), driver.get_id(ctx, "Tab 2"))?

    // Resize down
    vars.window_auto_resize = false
    window :: get_window_by_ref(ctx, "//Test Window") or_return im_check(ctx, false)
    window_resize(ctx, "//Test Window", f32.[window.size.x * 0.3, window.size.y])
    for i in 0..<2 {
        fitting :: if i == 0 {
            imgui.ImGuiTabBarFlags_FittingPolicyShrink
        }
        else {
            imgui.ImGuiTabBarFlags_FittingPolicyScroll
        }
        vars.tab_bar_flags = imgui.ImGuiTabBarFlags_Reorderable | fitting
        yield(ctx)
        leading :: item_info(ctx, "Leading").rect_clipped
        tab_0 :: item_info(ctx, "Tab 0").rect_clipped
        tab_1 :: item_info(ctx, "Tab 1").rect_clipped
        tab_2 :: item_info(ctx, "Tab 2").rect_clipped
        trailing :: item_info(ctx, "Trailing").rect_clipped
        im_check_gt(ctx, imgui.rect_get_width(&leading), 1.0)?
        im_check_eq(ctx, imgui.rect_get_width(&tab_0), 0.0)?
        im_check_eq(ctx, imgui.rect_get_width(&tab_1), 0.0)?
        im_check_eq(ctx, imgui.rect_get_width(&tab_2), 0.0)?
        im_check_gt(ctx, imgui.rect_get_width(&trailing), 1.0)?
    }
    return .Ok
}

// [SECTION] widgets_tabbar_reorder

/** widgets_tabbar_reorder's variables. */
TabBarReorderVars :: struct {
    flags : imgui.ImGuiTabBarFlags = imgui.ImGuiTabBarFlags_Reorderable,
    /** Upstream keeps a pointer to the tab bar; a test's variables hold no pointers, so its ID. */
    tab_bar_id : imgui.ImGuiID,
}

/** Test reordering tabs (and ImGuiTabItemFlags_NoReorder flag). */
widgets_tabbar_reorder #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_reorder",
            gui_func = widgets_tabbar_reorder_gui,
            test_func = widgets_tabbar_reorder_test,
        },
        TabBarReorderVars.{}
    )
}

widgets_tabbar_reorder_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarReorderVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_AlwaysAutoResize | NO_SAVED)
    if imgui.begin_tab_bar(g, "TabBar", vars.flags) {
        vars.tab_bar_id = current_tab_bar_id(g)
        if begin_tab_item_no_close(g, "Tab 0", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "Tab 1", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "Tab 2", imgui.ImGuiTabItemFlags_NoReorder) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "Tab 3", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_reorder_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TabBarReorderVars](ctx)

    // Reset reorderable flags to ensure tabs are in their submission order
    vars.flags = imgui.ImGuiTabBarFlags_None
    yield(ctx)
    vars.flags = imgui.ImGuiTabBarFlags_Reorderable
    yield(ctx)

    set_ref(ctx, "Test Window/TabBar")
    tab_bar :: imgui.pool_get_by_key(&ctx.ui_context.tab_bars, vars.tab_bar_id) or_return im_check(ctx, false)

    item_drag_and_drop(ctx, "Tab 0", "Tab 1")
    im_check_eq(ctx, tab_id_at(tab_bar, 0), driver.get_id(ctx, "Tab 1"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 1), driver.get_id(ctx, "Tab 0"))?

    item_drag_and_drop(ctx, "Tab 0", "Tab 1")
    im_check_eq(ctx, tab_id_at(tab_bar, 0), driver.get_id(ctx, "Tab 0"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 1), driver.get_id(ctx, "Tab 1"))?

    // Tab 2 has NoReorder flag
    item_drag_and_drop(ctx, "Tab 0", "Tab 2")
    item_drag_and_drop(ctx, "Tab 0", "Tab 3")
    item_drag_and_drop(ctx, "Tab 3", "Tab 2")
    im_check_eq(ctx, tab_id_at(tab_bar, 1), driver.get_id(ctx, "Tab 0"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 2), driver.get_id(ctx, "Tab 2"))?
    im_check_eq(ctx, tab_id_at(tab_bar, 3), driver.get_id(ctx, "Tab 3"))?
    return .Ok
}

// [SECTION] widgets_tabbar_nested

/** Test nested/recursing Tab Bars (Bug #2371). */
widgets_tabbar_nested #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "widgets", name = "widgets_tabbar_nested", gui_func = widgets_tabbar_nested_gui}
    )
}

widgets_tabbar_nested_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.begin_tab_bar(g, "TabBar 0", imgui.ImGuiTabBarFlags_None) {
        if begin_tab_item_no_close(g, "TabItem", imgui.ImGuiTabItemFlags_None) {
            // If we have many tab bars here, it will invalidate pointers from pooled tab bars
            for i in 0..<10 {
                storage : u8[64]
                if imgui.begin_tab_bar(g, format_into(storage, "Inner TabBar %", i), imgui.ImGuiTabBarFlags_None) {
                    if begin_tab_item_no_close(g, "Inner TabItem", imgui.ImGuiTabItemFlags_None) {
                        imgui.end_tab_item(g)
                    }
                    imgui.end_tab_bar(g)
                }
            }
            imgui.end_tab_item(g)
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_tabbar_append

/** widgets_tabbar_append's variables. */
TabBarMultipleSubmissionVars :: struct {
    append_to_tab_bar                 : bool = true,
    cursor_after_active_tab           : imgui.ImVec2,
    cursor_after_first_begin_tab_bar  : imgui.ImVec2,
    cursor_after_first_widget         : imgui.ImVec2,
    cursor_after_second_begin_tab_bar : imgui.ImVec2,
    cursor_after_second_widget        : imgui.ImVec2,
    cursor_after_second_end_tab_bar   : imgui.ImVec2,
}

/** Test begin_tab_bar() append. */
widgets_tabbar_append #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_append",
            gui_func = widgets_tabbar_append_gui,
            test_func = widgets_tabbar_append_test,
        },
        TabBarMultipleSubmissionVars.{}
    )
}

widgets_tabbar_append_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarMultipleSubmissionVars](ctx)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.checkbox(g, "AppendToTabBar", &vars.append_to_tab_bar)
    if imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_None) {
        vars.cursor_after_first_begin_tab_bar = imgui.current_window_must(g).dc.cursor_pos
        if begin_tab_item_no_close(g, "Tab 0", imgui.ImGuiTabItemFlags_None) {
            imgui.text(g, "Tab 0")
            imgui.end_tab_item(g)
            vars.cursor_after_active_tab = imgui.current_window_must(g).dc.cursor_pos
        }
        if begin_tab_item_no_close(g, "Tab 1", imgui.ImGuiTabItemFlags_None) {
            for i in 0..<3 {
                imgui.text(g, "Tab 1 Line %", i)
            }
            imgui.end_tab_item(g)
            vars.cursor_after_active_tab = imgui.current_window_must(g).dc.cursor_pos
        }
        if begin_tab_item_no_close(g, "Tab 2", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
            vars.cursor_after_active_tab = imgui.current_window_must(g).dc.cursor_pos
        }
        imgui.end_tab_bar(g)
    }
    imgui.text(g, "After first TabBar submission")
    vars.cursor_after_first_widget = imgui.current_window_must(g).dc.cursor_pos

    if vars.append_to_tab_bar && imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_None) {
        vars.cursor_after_second_begin_tab_bar = imgui.current_window_must(g).dc.cursor_pos
        if begin_tab_item_no_close(g, "Tab A", imgui.ImGuiTabItemFlags_None) {
            imgui.text(g, "I'm tab A")
            imgui.end_tab_item(g)
            vars.cursor_after_active_tab = imgui.current_window_must(g).dc.cursor_pos
        }
        imgui.end_tab_bar(g)
        vars.cursor_after_second_end_tab_bar = imgui.current_window_must(g).dc.cursor_pos
    }
    imgui.text(g, "After second TabBar submission")
    vars.cursor_after_second_widget = imgui.current_window_must(g).dc.cursor_pos

    imgui.end(g)
    return .Ok
}

widgets_tabbar_append_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarMultipleSubmissionVars](ctx)

    set_ref(ctx, "Test Window/TabBar")

    line_height :: g.font_size + g.style.item_spacing.y
    for append_to_tab_bar in bool.[false, true] {
        vars.append_to_tab_bar = append_to_tab_bar
        yield(ctx)

        for tab_name in string.["Tab 0", "Tab 1", "Tab A"] {
            if !append_to_tab_bar && tab_name == "Tab A" {
                continue
            }

            item_click(ctx, tab_name)
            yield(ctx)

            active_tab_height := line_height
            if tab_name == "Tab 1" {
                active_tab_height *= 3
            }

            im_check(
                ctx,
                vars.cursor_after_active_tab.y == vars.cursor_after_first_begin_tab_bar.y + active_tab_height
            )?
            im_check(ctx, vars.cursor_after_first_widget.y == vars.cursor_after_active_tab.y + line_height)?
            if append_to_tab_bar {
                im_check(ctx, vars.cursor_after_second_begin_tab_bar.y == vars.cursor_after_first_begin_tab_bar.y)?
                im_check(ctx, vars.cursor_after_second_end_tab_bar.y == vars.cursor_after_first_widget.y)?
            }
            im_check(ctx, vars.cursor_after_second_widget.y == vars.cursor_after_first_widget.y + line_height)?
        }
    }
    return .Ok
}

// [SECTION] widgets_tabbar_dockspace

/** Test Dockspace within a TabItem. */
widgets_tabbar_dockspace #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "widgets", name = "widgets_tabbar_dockspace", gui_func = widgets_tabbar_dockspace_gui}
    )
}

widgets_tabbar_dockspace_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_None) {
        if begin_tab_item_no_close(g, "TabItem", imgui.ImGuiTabItemFlags_None) {
            _ = imgui.dock_space(g, imgui.get_id(g, "Hello"), f32.[0, 0], imgui.ImGuiDockNodeFlags_None, null)
            imgui.end_tab_item(g)
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_tabbar_tabitem_setselected

/** Test SetSelected on first frame of a TabItem. */
widgets_tabbar_tabitem_setselected #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_tabitem_setselected",
            gui_func = widgets_tabbar_tabitem_setselected_gui,
            test_func = widgets_tabbar_tabitem_setselected_test,
        }
    )
}

widgets_tabbar_tabitem_setselected_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.begin_tab_bar(g, "tab_bar", imgui.ImGuiTabBarFlags_None) {
        if begin_tab_item_no_close(g, "TabItem 0", imgui.ImGuiTabItemFlags_None) {
            imgui.text_unformatted(g, "First tab content")
            imgui.end_tab_item(g)
        }

        if ctx.frame_count >= 0 {
            flags :: if ctx.frame_count == 0 {
                imgui.ImGuiTabItemFlags_SetSelected
            }
            else {
                imgui.ImGuiTabItemFlags_None
            }
            tab_item_visible :: begin_tab_item_no_close(g, "TabItem 1", flags)
            if tab_item_visible {
                imgui.text_unformatted(g, "Second tab content")
                imgui.end_tab_item(g)
            }
            if ctx.frame_count > 0 {
                im_check(ctx, tab_item_visible)?
            }
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_tabitem_setselected_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    yield(ctx)
    return .Ok
}

// [SECTION] widgets_tabbar_tabitem_setwidth

/** Test set_next_item_width() with TabItem(). (#5262) */
widgets_tabbar_tabitem_setwidth #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_tabitem_setwidth",
            gui_func = widgets_tabbar_tabitem_setwidth_gui,
            test_func = widgets_tabbar_tabitem_setwidth_test,
        }
    )
}

widgets_tabbar_tabitem_setwidth_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    test_flags :: imgui.ImGuiTabItemFlags.[
        imgui.ImGuiTabItemFlags_None,
        imgui.ImGuiTabItemFlags_Trailing,
        imgui.ImGuiTabItemFlags_Leading,
        imgui.ImGuiTabItemFlags_None
    ]
    vars.count = cast[i32](test_flags.count)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.begin_tab_bar(g, "TabBar", imgui.ImGuiTabBarFlags_None) {
        for flags, i in test_flags {
            imgui.set_next_item_width(g, 30.0 + cast[f32](i) * 10.0)
            storage : u8[64]
            if begin_tab_item_no_close(g, format_into(storage, "Tab %", i), flags) {
                imgui.text_unformatted(g, format_into(storage, "Content %", i))
                imgui.end_tab_item(g)
            }
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_tabitem_setwidth_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    for i in 0..<vars.count {
        storage : u8[64]
        info :: item_info(ctx, format_into(storage, "TabBar/Tab %", i))
        im_check(ctx, info.id != 0)?
        im_check_eq(ctx, imgui.rect_get_width(&info.rect_full), 30.0 + cast[f32](i) * 10.0)?
    }
    return .Ok
}

// [SECTION] widgets_tabbar_popup_scrolling_button

/** widgets_tabbar_popup_scrolling_button's variables. */
TabBarCoveragePopupScrolling :: struct {
    tab_count : i32 = 9,
    selected : i32 = -1,
}

/** Tests: Coverage: TabBar: TabBarTabListPopupButton() and TabBarScrollingButtons(). */
widgets_tabbar_popup_scrolling_button #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        TAB_BAR_TESTS_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_popup_scrolling_button",
            gui_func = widgets_tabbar_popup_scrolling_button_gui,
            test_func = widgets_tabbar_popup_scrolling_button_test,
        },
        TabBarCoveragePopupScrolling.{}
    )
}

widgets_tabbar_popup_scrolling_button_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabBarCoveragePopupScrolling](ctx)
    imgui.set_next_window_size(g, f32.[200, 100])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.begin_tab_bar(
        g,
        "TabBar",
        imgui.ImGuiTabBarFlags_TabListPopupButton | imgui.ImGuiTabBarFlags_FittingPolicyScroll
    ) {
        for i in 0..<vars.tab_count {
            storage : u8[64]
            if begin_tab_item_no_close(g, format_into(storage, "Tab %", i), imgui.ImGuiTabItemFlags_None) {
                vars.selected = i
                imgui.end_tab_item(g)
            }
        }
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_tabbar_popup_scrolling_button_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TabBarCoveragePopupScrolling](ctx)
    set_ref(ctx, "Test Window")
    // Ensure first tab is selected
    item_click(ctx, "TabBar/Tab 0")

    storage : u8[64]
    for i in 0..<vars.tab_count {
        item_click(ctx, "TabBar/##<")
        yield(ctx)
        im_check_eq(ctx, vars.selected, if i == 0 { 0 } else { i - 1 })?

        item_click(ctx, "TabBar/##v")
        item_click(ctx, format_into(storage, "//##Combo_00/Tab %", i))
        yield(ctx)
        im_check_eq(ctx, vars.selected, i)?

        item_click(ctx, "TabBar/##>")
        yield(ctx)
        im_check_eq(ctx, vars.selected, if i == vars.tab_count - 1 { vars.tab_count - 1 } else { i + 1 })?
    }

    // Click on all even tab
    for i in 0..<vars.tab_count / 2 {
        even_i :: i * 2
        item_click(ctx, format_into(storage, "TabBar/Tab %", even_i))
        im_check_eq(ctx, vars.selected, even_i)?
    }

    // Click on all odd tab
    for i in 0..<vars.tab_count / 2 {
        odd_i :: i * 2 + 1
        item_click(ctx, format_into(storage, "TabBar/Tab %", odd_i))
        im_check_eq(ctx, vars.selected, odd_i)?
    }
    return .Ok
}

// [SECTION] widgets_tabbar_focus_tab_on_first_frame

/** Tests: test tab_bar_queue_focus() on appearing frame (#8929, #6681). */
widgets_tabbar_focus_tab_on_first_frame #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TAB_BAR_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_tabbar_focus_tab_on_first_frame",
            gui_func = widgets_tabbar_focus_tab_on_first_frame_gui,
        }
    )
}

widgets_tabbar_focus_tab_on_first_frame_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    // Forcefully clear existing data, if any
    if is_first_gui_frame(ctx) {
        match imgui.tab_bar_find_by_id(g, imgui.get_id(g, "##TabBar")) {
            case Some(tab_bar) => imgui.tab_bar_remove(g, tab_bar)
            case None => {}
        }
    }

    if imgui.begin_tab_bar(g, "##TabBar", imgui.ImGuiTabBarFlags_None) {
        if vars.bool_1 == false {
            // Focus once
            match imgui.get_current_tab_bar(g) {
                case Some(tab_bar) => imgui.tab_bar_queue_focus_str(g, tab_bar, "BBB")
                case None => {}
            }
            vars.bool_1 = true
        }
        if begin_tab_item_no_close(g, "AAA", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "BBB", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        if begin_tab_item_no_close(g, "CCC", imgui.ImGuiTabItemFlags_None) {
            imgui.end_tab_item(g)
        }
        // GuiFunc without TestFunc will run for 2 frames
        current :: imgui.get_current_tab_bar(g) or_return im_check(ctx, false)
        im_check_eq(ctx, current.selected_tab_id, imgui.get_id(g, "BBB"))?
        imgui.end_tab_bar(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_treenode_behaviors

/** widgets_treenode_behaviors' variables. */
TreeNodeTestVars :: struct {
    reset              : bool = true,
    is_open            : bool,
    is_multi_select    : bool,
    toggle_count       : i32,
    drag_source_count  : i32,
    tree_node_flags    : imgui.ImGuiTreeNodeFlags,
    multi_select_flags : imgui.ImGuiMultiSelectFlags,
}

/** Test the open behaviors of tree nodes, with each of their flags, with and without multi-select. */
widgets_treenode_behaviors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
            && imgui.WIDGETS_MULTI_SELECT_PORTED
            && DRAG_DROP_TESTS_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_treenode_behaviors",
            gui_func = widgets_treenode_behaviors_gui,
            test_func = widgets_treenode_behaviors_test,
        },
        TreeNodeTestVars.{}
    )
}

widgets_treenode_behaviors_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 100], .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    // To test open-on-drag-hold
    _ = imgui.color_button(g, "Color", f32.[1.0, 1.0, 0.0, 1.0], imgui.ImGuiColorEditFlags_NoTooltip, f32.[0, 0])

    vars :: get_vars[TreeNodeTestVars](ctx)
    if vars.reset {
        match imgui.get_state_storage(g) {
            case Some(storage) => imgui.storage_set_int(storage, imgui.get_id(g, "AAA"), 0)
            case None => {}
        }
        vars.toggle_count = 0
        vars.drag_source_count = 0
    }
    vars.reset = false

    imgui.text(
        g,
        "TreeNodeFlags: 0x%{08X}, MultiSelect: % (flags=%{08X})",
        vars.tree_node_flags,
        vars.is_multi_select,
        vars.multi_select_flags
    )
    _ = imgui.checkbox_flags(
        g,
        "ImGuiTreeNodeFlags_OpenOnArrow",
        &vars.tree_node_flags,
        imgui.ImGuiTreeNodeFlags_OpenOnArrow
    )
    _ = imgui.checkbox_flags(
        g,
        "ImGuiTreeNodeFlags_OpenOnDoubleClick",
        &vars.tree_node_flags,
        imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
    )
    _ = imgui.checkbox(g, "IsMultiSelect", &vars.is_multi_select)
    _ = imgui.checkbox_flags(
        g,
        "ImGuiMultiSelectFlags_SelectOnAuto",
        &vars.multi_select_flags,
        imgui.ImGuiMultiSelectFlags_SelectOnAuto
    )
    _ = imgui.checkbox_flags(
        g,
        "ImGuiMultiSelectFlags_SelectOnClickRelease",
        &vars.multi_select_flags,
        imgui.ImGuiMultiSelectFlags_SelectOnClickRelease
    )

    if vars.is_multi_select {
        // Placeholder, won't interact properly
        _ = imgui.begin_multi_select(g, vars.multi_select_flags, -1, -1)
    }

    if vars.is_multi_select {
        // To enable MultiSelect logic
        imgui.set_next_item_selection_user_data(g, 0)
    }
    vars.is_open = imgui.tree_node_ex(g, "AAA", vars.tree_node_flags)
    if imgui.is_item_toggled_open(g) {
        vars.toggle_count += 1
    }
    if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_None) {
        vars.drag_source_count += 1
        _ = imgui.set_drag_drop_payload(g, "_TREENODE", null, 0, .None)
        imgui.text(g, "Drag Source Tooltip")
        imgui.end_drag_drop_source(g)
    }
    if vars.is_open {
        imgui.text(g, "Contents")
        imgui.tree_pop(g)
    }
    if imgui.tree_node_ex(g, "BBB", vars.tree_node_flags) {
        imgui.tree_pop(g)
    }

    if vars.is_multi_select {
        _ = imgui.end_multi_select(g)
    }

    imgui.end(g)
    return .Ok
}

widgets_treenode_behaviors_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TreeNodeTestVars](ctx)
    set_ref(ctx, "Test Window")

    step_count :: 3

    for step_n in 0..<step_count {
        vars.is_multi_select = step_n == 1 || step_n == 2
        vars.multi_select_flags = if step_n == 1 {
            imgui.ImGuiMultiSelectFlags_SelectOnClickRelease
        }
        else {
            imgui.ImGuiMultiSelectFlags_SelectOnAuto
        }

        {
            driver.log_info(ctx, "## ImGuiTreeNodeFlags_None, IsMultiSelect=%", vars.is_multi_select)
            vars.reset = true
            vars.tree_node_flags = imgui.ImGuiTreeNodeFlags_None
            yield(ctx)
            im_check(ctx, vars.is_open == false && vars.toggle_count == 0)?

            // Click on arrow
            mouse_move(ctx, "AAA", ImGuiTestOpFlags_MoveToEdgeL)
            // Toggle on Down when hovering Arrow
            mouse_down(ctx, .Left)
            im_check_eq(ctx, vars.is_open, true)?
            mouse_up(ctx, .Left)
            im_check_eq(ctx, vars.is_open, true)?
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 4)?

            // Click on main section (_OpenOnArrow is implicit/automatic with MultiSelect, so Main Section won't react)
            if !vars.is_multi_select {
                vars.toggle_count = 0
                mouse_move(ctx, "AAA")
                mouse_click(ctx, .Left)
                im_check_eq_no_ret(ctx, vars.is_open, true)
                mouse_click(ctx, .Left)
                im_check_eq_no_ret(ctx, vars.is_open, false)
                mouse_double_click(ctx, .Left)
                im_check_eq_no_ret(ctx, vars.is_open, false)
                im_check_eq_no_ret(ctx, vars.toggle_count, 4)
            }

            // Test TreeNode as drag source
            im_check_eq(ctx, vars.drag_source_count, 0)?
            item_drag_with_delta(ctx, "AAA", f32.[50, 50])
            im_check_gt(ctx, vars.drag_source_count, 0)?
            im_check_eq(ctx, vars.is_open, false)?

            // Test TreeNode opening on drag-hold
            item_drag_over_and_hold(ctx, "Color", "AAA")
            im_check_eq(ctx, vars.is_open, true)?
        }

        {
            driver.log_info(ctx, "## ImGuiTreeNodeFlags_OpenOnDoubleClick, IsMultiSelect=%", vars.is_multi_select)
            vars.reset = true
            vars.tree_node_flags = imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
            yield(ctx)
            im_check(ctx, vars.is_open == false && vars.toggle_count == 0)?

            // Click on arrow (_OpenOnArrow is implicit/automatic with MultiSelect)
            if !vars.is_multi_select {
                mouse_move(ctx, "AAA", ImGuiTestOpFlags_MoveToEdgeL)
                mouse_down(ctx, .Left)
                im_check_eq(ctx, vars.is_open, false)?
                mouse_up(ctx, .Left)
                im_check_eq(ctx, vars.is_open, false)?
                mouse_click(ctx, .Left)
                im_check_eq(ctx, vars.is_open, false)?
                im_check_eq(ctx, vars.toggle_count, 0)?
                mouse_double_click(ctx, .Left)
                im_check_eq(ctx, vars.is_open, true)?
                mouse_double_click(ctx, .Left)
                im_check_eq(ctx, vars.is_open, false)?
                im_check_eq(ctx, vars.toggle_count, 2)?
            }

            // Double-click on main section
            vars.toggle_count = 0
            mouse_move(ctx, "AAA")
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 0)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, true)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 2)?

            // Test TreeNode as drag source
            im_check_eq(ctx, vars.drag_source_count, 0)?
            item_drag_with_delta(ctx, "AAA", f32.[50, 50])
            im_check_gt(ctx, vars.drag_source_count, 0)?
            im_check_eq(ctx, vars.is_open, false)?

            // Test TreeNode opening on drag-hold
            item_drag_over_and_hold(ctx, "Color", "AAA")
            im_check_eq(ctx, vars.is_open, true)?
        }

        {
            driver.log_info(ctx, "## ImGuiTreeNodeFlags_OpenOnArrow, IsMultiSelect=%", vars.is_multi_select)
            vars.reset = true
            vars.tree_node_flags = imgui.ImGuiTreeNodeFlags_OpenOnArrow
            yield(ctx)
            im_check(ctx, vars.is_open == false && vars.toggle_count == 0)?

            // Click on arrow
            mouse_move(ctx, "AAA", ImGuiTestOpFlags_MoveToEdgeL)
            mouse_down(ctx, .Left)
            im_check_eq(ctx, vars.is_open, true)?
            mouse_up(ctx, .Left)
            im_check_eq(ctx, vars.is_open, true)?
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 2)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 4)?

            // Click on main section
            vars.toggle_count = 0
            mouse_move(ctx, "AAA")
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 0)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 0)?

            // Test TreeNode as drag source
            im_check_eq(ctx, vars.drag_source_count, 0)?
            item_drag_with_delta(ctx, "AAA", f32.[50, 50])
            im_check_gt(ctx, vars.drag_source_count, 0)?
            im_check_eq(ctx, vars.is_open, false)?

            // Test TreeNode opening on drag-hold
            item_drag_over_and_hold(ctx, "Color", "AAA")
            im_check_eq(ctx, vars.is_open, true)?
        }

        {
            driver.log_info(
                ctx,
                "## ImGuiTreeNodeFlags_OpenOnArrow|ImGuiTreeNodeFlags_OpenOnDoubleClick, IsMultiSelect=%",
                vars.is_multi_select
            )
            vars.reset = true
            vars.tree_node_flags = imgui.ImGuiTreeNodeFlags_OpenOnArrow | imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
            yield(ctx)
            im_check(ctx, vars.is_open == false && vars.toggle_count == 0)?

            // Click on arrow
            mouse_move(ctx, "AAA", ImGuiTestOpFlags_MoveToEdgeL)
            mouse_down(ctx, .Left)
            im_check_eq(ctx, vars.is_open, true)?
            mouse_up(ctx, .Left)
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 2)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 4)?

            // Click on main section
            vars.toggle_count = 0
            mouse_move(ctx, "AAA")
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            mouse_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 0)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, true)?
            mouse_double_click(ctx, .Left)
            im_check_eq(ctx, vars.is_open, false)?
            im_check_eq(ctx, vars.toggle_count, 2)?

            // Test TreeNode as drag source
            im_check_eq(ctx, vars.drag_source_count, 0)?
            item_drag_with_delta(ctx, "AAA", f32.[50, 50])
            im_check_gt(ctx, vars.drag_source_count, 0)?
            im_check_eq(ctx, vars.is_open, false)?

            // Test TreeNode opening on drag-hold
            item_drag_over_and_hold(ctx, "Color", "AAA")
            im_check_eq(ctx, vars.is_open, true)?
        }
    }
    return .Ok
}

// [SECTION] widgets_treenode_span_width

/** Test ImGuiTreeNodeFlags_SpanAvailWidth and ImGuiTreeNodeFlags_SpanFullWidth flags. */
widgets_treenode_span_width #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TREE_NODE_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_treenode_span_width",
            gui_func = widgets_treenode_span_width_gui,
        }
    )
}

widgets_treenode_span_width_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 100], .Always)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    window :: imgui.get_current_window(g)

    imgui.set_next_item_open(g, true, .None)
    if imgui.tree_node_ex(g, "Parent", imgui.ImGuiTreeNodeFlags_None) {
        // Interaction rect zoes not span entire width of work area.
        im_check(ctx, g.last_item_data.rect.max.x < window.work_rect.max.x)?
        // But it starts at very beginning of WorkRect for first tree level.
        im_check(ctx, g.last_item_data.rect.min.x == window.work_rect.min.x)?
        imgui.set_next_item_open(g, true, .None)
        if imgui.tree_node_ex(g, "Regular", imgui.ImGuiTreeNodeFlags_None) {
            // Interaction rect does not span entire width of work area.
            im_check(ctx, g.last_item_data.rect.max.x < window.work_rect.max.x)?
            im_check(ctx, g.last_item_data.rect.min.x > window.work_rect.min.x)?
            imgui.tree_pop(g)
        }
        imgui.set_next_item_open(g, true, .None)
        if imgui.tree_node_ex(g, "SpanAvailWidth", imgui.ImGuiTreeNodeFlags_SpanAvailWidth) {
            // Interaction rect matches visible frame rect
            im_check(ctx, (g.last_item_data.status_flags & imgui.ImGuiItemStatusFlags_HasDisplayRect) != 0)?
            im_check(ctx, g.last_item_data.display_rect.min == g.last_item_data.rect.min)?
            im_check(ctx, g.last_item_data.display_rect.max == g.last_item_data.rect.max)?
            // Interaction rect extends to the end of the available area.
            im_check(ctx, g.last_item_data.rect.max.x == window.work_rect.max.x)?
            imgui.tree_pop(g)
        }
        imgui.set_next_item_open(g, true, .None)
        if imgui.tree_node_ex(g, "SpanFullWidth", imgui.ImGuiTreeNodeFlags_SpanFullWidth) {
            // Interaction rect matches visible frame rect
            im_check(ctx, (g.last_item_data.status_flags & imgui.ImGuiItemStatusFlags_HasDisplayRect) != 0)?
            im_check(ctx, g.last_item_data.display_rect.min == g.last_item_data.rect.min)?
            im_check(ctx, g.last_item_data.display_rect.max == g.last_item_data.rect.max)?
            // Interaction rect extends to the end of the available area.
            im_check(ctx, g.last_item_data.rect.max.x == window.work_rect.max.x)?
            // ImGuiTreeNodeFlags_SpanFullWidth also extends interaction rect to the left.
            im_check(ctx, g.last_item_data.rect.min.x == window.work_rect.min.x)?
            imgui.tree_pop(g)
        }
        imgui.tree_pop(g)
    }

    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_treenode_padding

/** Test padding when using TreeNode() + SameLine() idioms (#7505). */
widgets_treenode_padding #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_TREE_NODE_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{category = "widgets", name = "widgets_treenode_padding", gui_func = widgets_treenode_padding_gui}
    )
}

widgets_treenode_padding_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    style :: imgui.get_style(g)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    for n in 0..<2 {
        imgui.push_style_var(g, .FramePadding, if n == 0 { f32.[4, 3] } else { f32.[11, 3] })
        imgui.push_style_var(g, .ItemSpacing, if n == 0 { f32.[8, 4] } else { f32.[9, 4] })
        imgui.push_id_int(g, cast[i32](n))

        offset :: imgui.get_tree_node_to_label_spacing(g)
        im_check_eq(ctx, offset, imgui.get_font_size(g) + style.frame_padding.x * 2.0)?

        p :: imgui.get_cursor_screen_pos(g)
        {
            is_open :: imgui.tree_node(g, "Hello1")
            imgui.same_line(g)
            im_check_eq(
                ctx,
                imgui.get_cursor_screen_pos(g).x,
                p.x + offset + imgui.calc_text_size(g, "Hello1").x + style.item_spacing.x
            )?
            imgui.text(g, "World")
            if is_open {
                imgui.tree_pop(g)
            }
        }
        {
            is_open :: imgui.tree_node(g, "Hello2")
            imgui.same_line(g, 0, 0)
            im_check_eq(ctx, imgui.get_cursor_screen_pos(g).x, p.x + offset + imgui.calc_text_size(g, "Hello2").x)?
            imgui.text(g, "World")
            if is_open {
                imgui.tree_pop(g)
            }
        }
        {
            is_open :: imgui.tree_node_ex(g, "##Hello3", imgui.ImGuiTreeNodeFlags_None)
            imgui.same_line(g)
            im_check_eq(ctx, imgui.get_cursor_screen_pos(g).x, p.x + offset + style.item_spacing.x)?
            imgui.text_colored(g, f32.[1, 0, 0, 1], "%", "World")
            if is_open {
                imgui.tree_pop(g)
            }
        }
        {
            is_open :: imgui.tree_node_ex(g, "##Hello4", imgui.ImGuiTreeNodeFlags_None)
            imgui.same_line(g, 0, 0)
            im_check_eq(ctx, imgui.get_cursor_screen_pos(g).x, p.x + offset)?
            imgui.text_colored(g, f32.[1, 0, 0, 1], "%", "World")
            if is_open {
                imgui.tree_pop(g)
            }
        }
        imgui.pop_id(g)
        imgui.pop_style_var(g, 2)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_plot_lines_unexpected_input

/** Test PlotLines() with a single value (#2387). */
widgets_plot_lines_unexpected_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // No window of its own: it draws in the fallback window new_frame begins, which comes with MAIN CODE
    needs(t, WIDGET_TESTS_PORTED && imgui.IMGUI_MAIN_PORTED && imgui.WIDGETS_PLOT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_plot_lines_unexpected_input",
            gui_func = widgets_plot_lines_unexpected_input_gui,
        }
    )
}

widgets_plot_lines_unexpected_input_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    values := f32.[0.0]
    // Upstream passes NULL values with a count of 0; the port's values aren't optional, and none are read
    imgui.plot_lines(g, "PlotLines 1", &values[0], 0, 0, "", imgui.FLT_MAX, imgui.FLT_MAX, f32.[0, 0], 4)
    imgui.plot_lines(g, "PlotLines 2", &values[0], 0, 0, "", imgui.FLT_MAX, imgui.FLT_MAX, f32.[0, 0], 4)
    imgui.plot_lines(g, "PlotLines 3", &values[0], 1, 0, "", imgui.FLT_MAX, imgui.FLT_MAX, f32.[0, 0], 4)
    // FIXME-TESTS: If test did not crash - it passed. A better way to check this would be useful.
    return .Ok
}

// [SECTION] widgets_coloredit_hexinput

/** What a ColorEdit test needs: the edit, its picker popup, its components' drags and its text inputs. */
COLOR_EDIT_TESTS_PORTED :: imgui.WIDGETS_COLOR_PORTED
    && imgui.WIDGETS_MAIN_PORTED
    && imgui.WIDGETS_DRAG_PORTED
    && imgui.WIDGETS_DATA_TYPE_PORTED
    && imgui.WIDGETS_INPUT_TEXT_PORTED
    && imgui.WIDGETS_INPUT_SCALAR_PORTED
    && imgui.IMGUI_POPUPS_PORTED
    && imgui.IMGUI_TOOLTIPS_PORTED

/** Test ColorEdit hex input. */
widgets_coloredit_hexinput #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && COLOR_EDIT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_coloredit_hexinput",
            gui_func = widgets_coloredit_hexinput_gui,
            test_func = widgets_coloredit_hexinput_test,
        }
    )
}

widgets_coloredit_hexinput_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.color_edit4(g, "ColorEdit1", &vars.color_1, imgui.ImGuiColorEditFlags_DisplayHex)
    imgui.end(g)
    return .Ok
}

/** Two colors equal within 0.0000001 on each component. */
color_equal_eps :: fn(a : imgui.ImVec4, b : imgui.ImVec4) -> bool {
    eps : f32 : 0.0000001
    return abs(a.x - b.x) < eps && abs(a.y - b.y) < eps && abs(a.z - b.z) < eps && abs(a.w - b.w) < eps
}

widgets_coloredit_hexinput_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    vars.color_1 = f32.[1, 0, 0, 1]

    set_ref(ctx, "Test Window")

    // Test hex inputs.
    item_click(ctx, "ColorEdit1/##ColorButton")
    set_ref(ctx, "//$FOCUSED")
    item_input_value_str(ctx, "##picker/##hex/##Text", "112233")
    im_check(ctx, color_equal_eps(vars.color_1, color_of_bytes(0x11, 0x22, 0x33, 0xFF)))?
    item_input_value_str(ctx, "##picker/##hex/##Text", "11223344")
    im_check(ctx, color_equal_eps(vars.color_1, color_of_bytes(0x11, 0x22, 0x33, 0x44)))?
    item_input_value_str(ctx, "##picker/##hex/##Text", "#112233")
    im_check(ctx, color_equal_eps(vars.color_1, color_of_bytes(0x11, 0x22, 0x33, 0xFF)))?
    item_input_value_str(ctx, "##picker/##hex/##Text", "#11223344")
    im_check(ctx, color_equal_eps(vars.color_1, color_of_bytes(0x11, 0x22, 0x33, 0x44)))?
    return .Ok
}

// [SECTION] widgets_coloredit_preserve_hs

/** Test preserving hue and saturation for certain colors having these components undefined. */
widgets_coloredit_preserve_hs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && COLOR_EDIT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_coloredit_preserve_hs",
            gui_func = widgets_coloredit_preserve_hs_gui,
            test_func = widgets_coloredit_preserve_hs_test,
        }
    )
}

widgets_coloredit_preserve_hs_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    color := if vars.step == 0 { vars.color_1 } else { imgui.color_convert_u32_to_float4(cast[u32](vars.int_1)) }
    imgui.set_next_window_size(g, f32.[300, 100], .Appearing)
    if imgui.begin(g, "Window", flags = NO_SAVED) {
        use_int := vars.step == 1
        if imgui.checkbox(g, "Use int", &use_int) {
            vars.step = if use_int { 1 } else { 0 }
        }
        if imgui.color_edit4(g, "Color", &color, imgui.ImGuiColorEditFlags_PickerHueBar) {
            if vars.step == 0 {
                vars.color_1 = color
            }
            else {
                vars.int_1 = cast[i32](imgui.color_convert_float4_to_u32(color))
            }
        }
    }
    imgui.end(g)
    return .Ok
}

/** widgets_coloredit_preserve_hs' color, as RGB and as HSV. */
PreserveHsColor :: struct {
    r : f32,
    g : f32,
    b : f32,
    h : f32,
    s : f32,
    v : f32,
}

/** The color the test edits, from the float or the int variable as the step says. */
preserve_hs_read_color :: fn(vars : ptr[ImGuiTestGenericVars]) -> PreserveHsColor {
    rgb :: if vars.step == 0 { vars.color_1 } else { imgui.color_convert_u32_to_float4(cast[u32](vars.int_1)) }
    color := PreserveHsColor.{r = rgb.x, g = rgb.y, b = rgb.z}
    imgui.color_convert_rgb_to_hsv(color.r, color.g, color.b, &color.h, &color.s, &color.v)
    return color
}

widgets_coloredit_preserve_hs_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars

    g :: ctx.ui_context
    item_click(ctx, "Window/Color/##ColorButton")
    set_ref(ctx, "//$FOCUSED")
    popup :: g.nav_window or_return im_check(ctx, false)

    /*
     * Variant 0: use float RGB.
     * Variant 1: use int32 RGB.
     */
    for variant in 0..<2 {
        vars.step = cast[i32](variant)
        driver.log_debug(ctx, "Test variant: %", variant)

        // Set initial color
        item_click(ctx, "##picker/sv")
        item_click(ctx, "##picker/hue")

        color_start := preserve_hs_read_color(vars)
        im_check_ne(ctx, color_start.h, 0.0)?
        im_check_ne(ctx, color_start.s, 0.0)?
        im_check_ne(ctx, color_start.v, 0.0)?

        // Set saturation to 0, hue must be preserved.
        item_drag_with_delta(ctx, "##picker/sv", f32.[-popup.size.x * 0.5, 0])

        eps : f32 = if variant == 0 {
            FLOAT_EQ_EPSILON
        }
        else {
            // < 1/255
            1.0 / 350.0
        }

        // FIXME-TESTS: This tends to break with other widget sizes, e.g. changing TestSuite font. Needs to investigate.
        color := preserve_hs_read_color(vars)
        im_check_eq(ctx, color.s, 0.0)?
        // Hue undefined
        im_check_eq(ctx, color.h, 0.0)?
        // Preserved hue matches original color
        im_check_float_near_eq(ctx, color_start.h, g.color_edit_saved_hue, eps)?

        // Test saturation preservation during mouse input.
        item_click(ctx, "##picker/sv")
        item_click(ctx, "##picker/hue")
        im_check_ne(ctx, preserve_hs_read_color(vars).s, 0.0)?
        color_start = preserve_hs_read_color(vars)
        mouse_down(ctx)

        /*
         * Move mouse across hue slider (extremes)
         * Bottom
         */
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[0.0, popup.size.y * 0.5])
        // Top
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[0.0, -popup.size.y * 1.0])
        mouse_up(ctx)
        im_check_eq(ctx, preserve_hs_read_color(vars).s, color_start.s)?
        im_check_float_near_eq(ctx, g.color_edit_saved_sat, color_start.s, eps)?

        // Reset color
        item_click(ctx, "##picker/sv")
        item_click(ctx, "##picker/hue")
        color_start = preserve_hs_read_color(vars)

        // Set value to 0, saturation must be preserved.
        item_drag_with_delta(ctx, "##picker/sv", f32.[0, popup.size.y * 0.5])
        color = preserve_hs_read_color(vars)
        im_check_eq(ctx, color.v, 0.0)?
        // Saturation undefined
        im_check_eq(ctx, color.s, 0.0)?
        // Preserved saturation matches original color
        im_check_float_near_eq(ctx, color_start.s, g.color_edit_saved_sat, eps)?

        // Set color to pure white and verify it can reach (1.0f, 1.0f, 1.0f).
        item_drag_with_delta(ctx, "##picker/sv", f32.[-popup.size.x * 0.5, -popup.size.y * 0.5])
        color = preserve_hs_read_color(vars)
        im_check_eq(ctx, color.r, 1.0)?
        im_check_eq(ctx, color.g, 1.0)?
        im_check_eq(ctx, color.b, 1.0)?

        // Move hue to extreme ends, see if it does not wrap around.
        item_drag_with_delta(ctx, "##picker/hue", f32.[0, popup.size.y * 0.5])
        // Hue undefined
        im_check_eq(ctx, preserve_hs_read_color(vars).h, 0.0)?
        // Preserved hue matches just set value
        im_check_eq(ctx, g.color_edit_saved_hue, 1.0)?
        item_drag_with_delta(ctx, "##picker/hue", f32.[0, -popup.size.y * 0.5])
        // Hue undefined
        im_check_eq(ctx, preserve_hs_read_color(vars).h, 0.0)?
        // Preserved hue matches just set value
        im_check_eq(ctx, g.color_edit_saved_hue, 0.0)?

        // Test hue preservation during mouse input.
        item_click(ctx, "##picker/hue")
        item_click(ctx, "##picker/sv")
        // Hue defined
        im_check_ne(ctx, preserve_hs_read_color(vars).h, 0.0)?
        color_start = preserve_hs_read_color(vars)
        mouse_down(ctx)

        /*
         * Move mouse across all edges (extremes)
         * TL
         */
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[-popup.size.x * 0.5, -popup.size.y * 0.5])
        // TR
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[popup.size.x * 1.0, 0.0])
        // BR
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[0.0, popup.size.y * 1.0])
        // BL
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[-popup.size.x * 1.0, 0.0])
        // TL
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[0.0, -popup.size.y * 1.0])
        mouse_up(ctx)
        // Hue remains unchanged during all operations
        im_check_float_near_eq(ctx, color_start.h, g.color_edit_saved_hue, eps)?
    }
    return .Ok
}

// [SECTION] widgets_dragdrop_coloredit

/** Test ColorEdit basic Drag and Drop. */
widgets_dragdrop_coloredit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && COLOR_EDIT_TESTS_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragdrop_coloredit",
            gui_func = widgets_dragdrop_coloredit_gui,
            test_func = widgets_dragdrop_coloredit_test,
        }
    )
}

widgets_dragdrop_coloredit_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[300, 200])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.color_edit4(g, "ColorEdit1", &vars.color_1, imgui.ImGuiColorEditFlags_None)
    _ = imgui.color_edit4(g, "ColorEdit2", &vars.color_2, imgui.ImGuiColorEditFlags_None)
    imgui.end(g)
    return .Ok
}

widgets_dragdrop_coloredit_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    vars.color_1 = f32.[1, 0, 0, 1]
    vars.color_2 = f32.[0, 1, 0, 1]

    set_ref(ctx, "Test Window")

    im_check_ne(ctx, vars.color_1, vars.color_2)?
    // FIXME-TESTS: Inner items
    item_drag_and_drop(ctx, "ColorEdit1/##ColorButton", "ColorEdit2/##X")
    im_check_eq(ctx, vars.color_1, vars.color_2)?
    return .Ok
}

// [SECTION] widgets_dragdrop_source_null_id

/** widgets_dragdrop_source_null_id's variables. */
WidgetDragSourceNullIDData :: struct {
    src_viewport : imgui.ImGuiID,
    dst_viewport : imgui.ImGuiID,
    src_pos      : imgui.ImVec2,
    dst_pos      : imgui.ImVec2,
    dropped      : bool,
}

/** Test BeginDragDropSource() with NULL id. */
widgets_dragdrop_source_null_id #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragdrop_source_null_id",
            gui_func = widgets_dragdrop_source_null_id_gui,
            test_func = widgets_dragdrop_source_null_id_test,
        },
        WidgetDragSourceNullIDData.{}
    )
}

widgets_dragdrop_source_null_id_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WidgetDragSourceNullIDData](ctx)

    _ = imgui.begin(g, "Null ID Test", flags = NO_SAVED)
    imgui.text_unformatted(g, "Null ID")

    vars.src_viewport = imgui.get_window_viewport(g).id
    src_rect :: imgui.ImRect.{min = imgui.get_item_rect_min(g), max = imgui.get_item_rect_max(g)}
    vars.src_pos = imgui.rect_get_center(&src_rect)

    if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_SourceAllowNullID) {
        magic : i32 = 0xF00
        _ = imgui.set_drag_drop_payload(g, "MAGIC", cast[rawptr](&magic), size_of(i32), .None)
        imgui.end_drag_drop_source(g)
    }
    imgui.text_unformatted(g, "Drop Here")
    vars.dst_viewport = imgui.get_window_viewport(g).id
    dst_rect :: imgui.ImRect.{min = imgui.get_item_rect_min(g), max = imgui.get_item_rect_max(g)}
    vars.dst_pos = imgui.rect_get_center(&dst_rect)

    if imgui.begin_drag_drop_target(g) {
        match imgui.accept_drag_drop_payload(g, "MAGIC", imgui.ImGuiDragDropFlags_None) {
            case Some(payload) => {
                vars.dropped = true
                im_check_eq(ctx, payload.data_size, cast[i32](size_of(i32)))?
                im_check_eq(ctx, cast[ptr[i32]](payload.data)^, 0xF00)?
            }
            case None => {}
        }
        imgui.end_drag_drop_target(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_dragdrop_source_null_id_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[WidgetDragSourceNullIDData](ctx)

    /*
     * ImGui::TextUnformatted() does not have an ID therefore we can not use item_drag_and_drop() as that refers to
     * items by their ID.
     */
    mouse_set_viewport_id(ctx, vars.src_viewport)
    mouse_move_to_pos(ctx, vars.src_pos)
    sleep_standard(ctx)
    mouse_down(ctx, .Left)

    mouse_set_viewport_id(ctx, vars.dst_viewport)
    mouse_move_to_pos(ctx, vars.dst_pos)
    sleep_standard(ctx)
    mouse_up(ctx, .Left)

    im_check(ctx, vars.dropped)?
    return .Ok
}

// [SECTION] widgets_dragdrop_hold_to_open

/** Test preserving g.ActiveId during drag operation opening tree items. */
widgets_dragdrop_hold_to_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // It drags over the demo window, which upstream's suite shows beside every test
    needs(t, WIDGET_TESTS_PORTED && DEMO_PORTED && imgui.WIDGETS_MAIN_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "widgets",
            name = "widgets_dragdrop_hold_to_open",
            gui_func = widgets_dragdrop_hold_to_open_gui,
            test_func = widgets_dragdrop_hold_to_open_test,
        }
    )
}

widgets_dragdrop_hold_to_open_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.begin(g, "Test Window", flags = NO_SAVED) {
        _ = imgui.button(g, "Drag")
        if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_None) {
            magic : i32 = 0xF00
            _ = imgui.set_drag_drop_payload(g, "MAGIC", cast[rawptr](&magic), size_of(i32), .None)
            imgui.end_drag_drop_source(g)
        }
    }
    imgui.end(g)
    return .Ok
}

widgets_dragdrop_hold_to_open_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    viewport_pos := main_viewport_pos(g)
    window_move(ctx, "Dear ImGui Demo", viewport_pos + f32.[16, 16])
    window_resize(ctx, "Dear ImGui Demo", f32.[400, 800])
    // Upstream assigns main_viewport_pos here (a typo for +), moving the window to (416, 16)
    viewport_pos = f32.[416, 16]
    window_move(ctx, "Test Window", viewport_pos)

    set_ref(ctx, "Dear ImGui Demo")
    item_close_all(ctx, "")
    // So it's under TestWindow
    window_focus(ctx, "")
    // FIXME-TESTS: This can still fail if "Test Window" covers "Dear ImGui Demo"

    set_ref(ctx, "Test Window")
    active_id :: driver.get_id(ctx, "Drag")
    mouse_move(ctx, "Drag")
    sleep_standard(ctx)
    mouse_down(ctx)
    yield(ctx)
    mouse_lift_drag_threshold(ctx)
    im_check_eq(ctx, g.active_id, active_id)?

    set_ref(ctx, "Dear ImGui Demo")
    mouse_move(ctx, "Widgets", ImGuiTestOpFlags_NoFocusWindow)
    sleep_no_skip(ctx, 1.0, 1.0 / 60.0)

    im_check(ctx, item_info(ctx, "Widgets").id != 0)?
    im_check(ctx, (item_info(ctx, "Widgets").status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0)?
    im_check_eq(ctx, g.active_id, active_id)?
    mouse_move(ctx, "Tree Nodes", ImGuiTestOpFlags_NoFocusWindow)
    sleep_no_skip(ctx, 1.0, 1.0 / 60.0)
    im_check(ctx, (item_info(ctx, "Tree Nodes").status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0)?
    im_check_eq(ctx, g.active_id, active_id)?
    mouse_up(ctx, .Left)
    return .Ok
}

// [SECTION] widgets_dragdrop_overlapping_targets

/**
 * Test overlapping drag and drop targets. The drag and drop system always prioritize the smaller target.
 * Test edge cases related to the overlapping targets submission order. (#6183)
 */
widgets_dragdrop_overlapping_targets #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragdrop_overlapping_targets",
            gui_func = widgets_dragdrop_overlapping_targets_gui,
            test_func = widgets_dragdrop_overlapping_targets_test,
        }
    )
}

/** widgets_dragdrop_overlapping_targets' render_button: a button at pos that takes a drop, counting it. */
overlapping_targets_render_button :: fn(
    ctx : ptr[mut ImGuiTestContext],
    name : string,
    pos : imgui.ImVec2,
    size : imgui.ImVec2
) {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_cursor_screen_pos(g, pos)
    _ = imgui.button(g, name, size)
    if imgui.begin_drag_drop_target(g) {
        if imgui.accept_drag_drop_payload(g, "_TEST_VALUE", imgui.ImGuiDragDropFlags_None) != null {
            vars.id = imgui.get_item_id(g)
            vars.count += 1
            driver.log_debug(ctx, "Dropped on \"%\"!", name)
        }
        imgui.end_drag_drop_target(g)
    }
}

widgets_dragdrop_overlapping_targets_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.button(g, "Drag")
    if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_None) {
        value : i32 = 0xF00D
        _ = imgui.set_drag_drop_payload(g, "_TEST_VALUE", cast[rawptr](&value), size_of(i32), .None)
        imgui.end_drag_drop_source(g)
    }

    /*
     * Render small button after big one. Position buttons so that our default "center" aiming behavior doesn't need
     * to be tweaked, otherwise we could expose ImGuiTestOpFlags to item_drag_and_drop().
     */
    pos :: imgui.get_cursor_screen_pos(g)
    overlapping_targets_render_button(ctx, "Big1", pos, f32.[100, 100])
    overlapping_targets_render_button(ctx, "Small1", pos + f32.[70, 70], f32.[20, 20])

    // Render big button after small one
    overlapping_targets_render_button(ctx, "Small2", pos + f32.[0, 110] + f32.[70, 70], f32.[20, 20])
    overlapping_targets_render_button(ctx, "Big2", pos + f32.[0, 110], f32.[100, 100])

    imgui.end(g)
    return .Ok
}

widgets_dragdrop_overlapping_targets_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    drop_targets :: string.["Big1", "Small1", "Big2", "Small2"]

    for drop_target in drop_targets {
        vars.id = 0
        vars.count = 0
        item_drag_and_drop(ctx, "Drag", drop_target)
        im_check(ctx, vars.id == driver.get_id(ctx, drop_target))?
        im_check(ctx, vars.count == 1)?
        // Check again. As per #6183 we used to have a bug with overlapping targets.
        yield(ctx, 2)
        im_check(ctx, vars.id == driver.get_id(ctx, drop_target))?
        im_check(ctx, vars.count == 1)?
    }
    return .Ok
}

// [SECTION] widgets_dragdrop_clear_payload

/** Test timing of clearing payload right after delivery (#5817). */
widgets_dragdrop_clear_payload #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragdrop_clear_payload",
            gui_func = widgets_dragdrop_clear_payload_gui,
            test_func = widgets_dragdrop_clear_payload_test,
        }
    )
}

widgets_dragdrop_clear_payload_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.button(g, "Drag Me")
    if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_None) {
        _ = imgui.set_drag_drop_payload(g, "_TEST_VALUE", null, 0, .None)
        imgui.end_drag_drop_source(g)
    }

    _ = imgui.button(g, "Drop Here")
    just_dropped := false
    if imgui.begin_drag_drop_target(g) {
        if imgui.accept_drag_drop_payload(g, "_TEST_VALUE", imgui.ImGuiDragDropFlags_None) != null {
            just_dropped = true
            im_check(ctx, imgui.is_drag_drop_active(g))?
        }
        imgui.end_drag_drop_target(g)
        // This is basically the only meaningful test here. Merely testing our basic contract for #5817
        if just_dropped {
            im_check(ctx, !imgui.is_drag_drop_active(g))?
        }
    }

    imgui.end(g)
    return .Ok
}

widgets_dragdrop_clear_payload_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    item_drag_and_drop(ctx, "//Test Window/Drag Me", "//Test Window/Drop Here")
    return .Ok
}

// [SECTION] widgets_dragdrop_no_preview_tooltip

/** widgets_dragdrop_no_preview_tooltip's variables. */
DragNoPreviewTooltipVars :: struct {
    tooltip_has_been_visible : bool,
    tooltip_last_visible_frame : i32 = -1,
    accept_flags : imgui.ImGuiDragDropFlags,
}

/**
 * Test drag sources with _SourceNoPreviewTooltip flag not producing a tooltip.
 * Test drag target/accept with ImGuiDragDropFlags_AcceptNoPreviewTooltip
 */
widgets_dragdrop_no_preview_tooltip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_LAYOUT_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragdrop_no_preview_tooltip",
            flags = ImGuiTestFlags_NoGuiWarmUp,
            gui_func = widgets_dragdrop_no_preview_tooltip_gui,
            test_func = widgets_dragdrop_no_preview_tooltip_test,
        },
        DragNoPreviewTooltipVars.{}
    )
}

/** widgets_dragdrop_no_preview_tooltip's create_drag_drop_source: the last item as a drag source. */
no_preview_tooltip_create_drag_drop_source :: fn(g : ptr[mut imgui.ImGuiContext], flags : imgui.ImGuiDragDropFlags) {
    if imgui.begin_drag_drop_source(g, flags) {
        value : i32 = 0xF00D
        _ = imgui.set_drag_drop_payload(g, "_TEST_VALUE", cast[rawptr](&value), size_of(i32), .None)
        imgui.end_drag_drop_source(g)
    }
}

widgets_dragdrop_no_preview_tooltip_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DragNoPreviewTooltipVars](ctx)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.checkbox_flags(
        g,
        "_AcceptNoPreviewTooltip",
        &vars.accept_flags,
        imgui.ImGuiDragDropFlags_AcceptNoPreviewTooltip
    )
    imgui.separator(g)

    _ = imgui.button(g, "Drag Src No Tooltip")
    no_preview_tooltip_create_drag_drop_source(g, imgui.ImGuiDragDropFlags_SourceNoPreviewTooltip)

    _ = imgui.button(g, "Drag Extern")
    if imgui.is_item_clicked(g) {
        no_preview_tooltip_create_drag_drop_source(
            g,
            imgui.ImGuiDragDropFlags_SourceNoPreviewTooltip | imgui.ImGuiDragDropFlags_SourceExtern
        )
    }

    _ = imgui.button(g, "Drag Accept")
    no_preview_tooltip_create_drag_drop_source(g, imgui.ImGuiDragDropFlags_None)

    _ = imgui.button(g, "Drop")
    if imgui.begin_drag_drop_target(g) {
        _ = imgui.accept_drag_drop_payload(g, "_TEST_VALUE", vars.accept_flags)
        imgui.end_drag_drop_target(g)
    }

    match g.tooltip_previous_window {
        case Some(tooltip) => {
            if tooltip.active || tooltip.was_active {
                vars.tooltip_last_visible_frame = g.frame_count
                vars.tooltip_has_been_visible = true
            }
        }
        case None => {}
    }

    imgui.end(g)
    return .Ok
}

widgets_dragdrop_no_preview_tooltip_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DragNoPreviewTooltipVars](ctx)
    set_ref(ctx, "Test Window")
    mouse_move(ctx, "Drag Src No Tooltip")
    vars.tooltip_has_been_visible = false
    item_drag_and_drop(ctx, "Drag Src No Tooltip", "Drop")
    im_check(ctx, vars.tooltip_has_been_visible == false)?
    vars.tooltip_has_been_visible = false
    item_drag_and_drop(ctx, "Drag Extern", "Drop")
    im_check(ctx, vars.tooltip_has_been_visible == false)?
    vars.tooltip_has_been_visible = false
    yield(ctx)

    vars.accept_flags = imgui.ImGuiDragDropFlags_None
    item_drag_over_and_hold(ctx, "Drag Accept", "Drop")
    im_check(ctx, vars.tooltip_has_been_visible == true)?
    // Bit wonky
    im_check_eq(ctx, vars.tooltip_last_visible_frame + 1, g.frame_count)?
    vars.tooltip_has_been_visible = false

    vars.accept_flags = imgui.ImGuiDragDropFlags_AcceptNoPreviewTooltip
    item_drag_over_and_hold(ctx, "Drag Accept", "Drop")
    // A visible tooltip window gets hidden with one frame delay (due to how we test for Active || WasActive)
    yield(ctx)
    im_check(ctx, vars.tooltip_has_been_visible == true)?
    im_check_lt(ctx, vars.tooltip_last_visible_frame + 1, g.frame_count)?
    mouse_up(ctx)
    return .Ok
}

// [SECTION] widgets_dragdrop_scroll

/** Test using mouse wheel while using drag and drop, or dragging from active item. */
widgets_dragdrop_scroll #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    /*
     * No GUI function: it runs over the demo's windows. The demo window must scroll with only "Help" open, which takes
     * the user guide (ShowUserGuide) under it
     */
    needs(t, WIDGET_TESTS_PORTED && DEMO_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "widgets",
            name = "widgets_dragdrop_scroll",
            test_func = widgets_dragdrop_scroll_test,
        }
    )
}

widgets_dragdrop_scroll_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    window_demo :: get_window_by_ref(ctx, "Dear ImGui Demo") or_return im_check(ctx, false)
    window_hello :: get_window_by_ref(ctx, "Hello, world!") or_return im_check(ctx, false)
    window_focus(ctx, "Hello, world!")
    window_focus(ctx, "Dear ImGui Demo")
    window_move(ctx, "Hello, world!", main_viewport_pos(g) + f32.[50.0, 50.0])
    hello_rect :: imgui.window_rect(window_hello)
    window_move(ctx, "Dear ImGui Demo", imgui.rect_get_tr(&hello_rect))
    window_resize(ctx, "Hello, world!", f32.[400.0, 200.0])
    window_resize(ctx, "Dear ImGui Demo", f32.[400.0, 600.0])
    item_open(ctx, "Dear ImGui Demo/Help")

    items :: string.[
        // Drag & drop system
        "clear color/##ColorButton",
        // Active item (FIXME: Unspecified if we want that behavior of allowing drag while another is active)
        "float"
    ]
    for item, n in items {
        scroll_to_top(ctx, "Dear ImGui Demo")
        im_check_eq(ctx, window_demo.scroll.y, 0.0)?
        storage : u8[64]
        mouse_move(ctx, format_into(storage, "Hello, world!/%", item))
        im_check(ctx, imgui.is_drag_drop_active(g) == false)?
        mouse_down(ctx)
        demo_rect :: imgui.window_rect(window_demo)
        mouse_move_to_pos(ctx, imgui.rect_get_center(&demo_rect))
        if n == 0 {
            im_check(ctx, imgui.is_drag_drop_active(g) == true)?
        }
        mouse_wheel_y(ctx, -10)
        mouse_up(ctx)
        im_check_gt(ctx, window_demo.scroll.y, 0.0)?
    }
    return .Ok
}

// [SECTION] widgets_dragdrop_mouse_buttons

/** widgets_dragdrop_mouse_buttons' variables. */
DragMouseButtonsVars :: struct {
    pressed : bool,
    dropped : bool,
}

/** Test drag & drop using three main mouse buttons. */
widgets_dragdrop_mouse_buttons #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragdrop_mouse_buttons",
            gui_func = widgets_dragdrop_mouse_buttons_gui,
            test_func = widgets_dragdrop_mouse_buttons_test,
        },
        DragMouseButtonsVars.{}
    )
}

widgets_dragdrop_mouse_buttons_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DragMouseButtonsVars](ctx)
    imgui.set_next_window_size(g, f32.[0, 0], .Appearing)
    if imgui.begin(g, "Window", flags = NO_SAVED) {
        vars.pressed |= imgui.button_ex(
            g,
            "Button",
            f32.[0, 0],
            imgui.ImGuiButtonFlags_MouseButtonLeft
                | imgui.ImGuiButtonFlags_MouseButtonMiddle
                | imgui.ImGuiButtonFlags_MouseButtonRight
        )

        if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_None) {
            for button in 0..<imgui.ImGuiMouseButton_COUNT {
                if imgui.is_mouse_down(g, cast[imgui.ImGuiMouseButton](button)) {
                    imgui.text(g, "Dragged by button %", button)
                }
            }
            data : u8[6]
            buffer_set(data, "Works")
            _ = imgui.set_drag_drop_payload(g, "Button", cast[rawptr](&data), 6, .None)
            imgui.end_drag_drop_source(g)
        }

        _ = imgui.button(g, "Drop Here")
        if imgui.begin_drag_drop_target(g) {
            match imgui.accept_drag_drop_payload(g, "Button", imgui.ImGuiDragDropFlags_None) {
                case Some(payload) => {
                    vars.dropped = payload.data != null
                        && payload.data_size == 6
                        && c_string(cast[ptr[u8[6]]](payload.data)^) == "Works"
                }
                case None => {}
            }
            imgui.end_drag_drop_target(g)
        }
    }
    imgui.end(g)
    return .Ok
}

widgets_dragdrop_mouse_buttons_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[DragMouseButtonsVars](ctx)
    set_ref(ctx, "Window")

    buttons :: imgui.ImGuiMouseButton.[.Left, .Right, .Middle]

    // Clicking still works.
    for button in buttons {
        vars.pressed = false
        item_click(ctx, "Button", button)
        im_check(ctx, vars.pressed)?
    }

    /*
     * Drag & drop using all mouse buttons work.
     * FIXME: At this time only left, right and middle mouse buttons are supported for this use-case.
     */
    for button in buttons {
        vars.dropped = false
        item_drag_and_drop_id(ctx, driver.get_id(ctx, "Button"), driver.get_id(ctx, "Drop Here"), button)
        im_check(ctx, vars.dropped)?
    }
    return .Ok
}

// [SECTION] widgets_dragdrop_new_payloads

/** Test drag & drop trigger on new payload, GetDragDropPayload() returning true. (#5910) */
widgets_dragdrop_new_payloads #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRAG_DROP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_dragdrop_new_payloads",
            gui_func = widgets_dragdrop_new_payloads_gui,
            test_func = widgets_dragdrop_new_payloads_test,
        }
    )
}

widgets_dragdrop_new_payloads_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[0, 0], .Appearing)
    if imgui.begin(g, "Test Window", flags = NO_SAVED) {
        _ = imgui.button(g, "DragSrc")
        if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_None) {
            payload :: imgui.get_drag_drop_payload(g)
            if vars.count <= 1 {
                im_check(ctx, payload == null)?
            }
            else {
                im_check(ctx, payload != null)?
            }
            if vars.count >= 1 {
                data : u8[5]
                buffer_set(data, "Data")
                _ = imgui.set_drag_drop_payload(g, "Button", cast[rawptr](&data), 5, .None)
            }
            vars.count += 1
            imgui.end_drag_drop_source(g)
        }
        _ = imgui.button(g, "DragDst")
    }
    imgui.end(g)
    return .Ok
}

widgets_dragdrop_new_payloads_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    item_drag_over_and_hold(ctx, "//Test Window/DragSrc", "//Test Window/DragDst")
    /*
     * Verify we tested enough (used item_drag_over_and_hold() instead of item_drag_and_drop() to increase frame count
     * in fast mode)
     */
    im_check(ctx, vars.count > 3)?
    return .Ok
}

// [SECTION] widgets_combo_context_menu

/** Test using default context menu along with a combo (#4167). */
widgets_combo_context_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_combo_context_menu",
            gui_func = widgets_combo_context_menu_gui,
            test_func = widgets_combo_context_menu_test,
        }
    )
}

widgets_combo_context_menu_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    if imgui.begin_combo(g, "Combo", "Preview", imgui.ImGuiComboFlags_None) {
        vars.bool_1 = true
        _ = imgui.selectable(g, "Close Combo", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
        imgui.end_combo(g)
    }
    if imgui.begin_popup_context_item(g, "", imgui.ImGuiPopupFlags_MouseButtonRight) {
        if imgui.button(g, "Close Context Menu") {
            imgui.close_current_popup(g)
        }
        vars.bool_2 = true
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_combo_context_menu_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    // Context menu
    mouse_move(ctx, "Combo")
    mouse_click(ctx, .Right)
    im_check(ctx, vars.bool_1 == false && vars.bool_2 == true)?
    item_click(ctx, "//$FOCUSED/Close Context Menu")
    vars.bool_1 = false
    vars.bool_2 = false

    // Combo contents
    item_click(ctx, "Combo")
    im_check(ctx, vars.bool_1 == true && vars.bool_2 == false)?
    item_click(ctx, "//$FOCUSED/Close Combo")
    vars.bool_1 = false
    vars.bool_2 = false

    // Context menu with Keyboard Shift+F10 (#8803)
    nav_move_to(ctx, "Combo")
    key_press(ctx, imgui.ImGuiMod_Shift | key(.F10))
    im_check(ctx, vars.bool_1 == false && vars.bool_2 == true)?
    item_click(ctx, "//$FOCUSED/Close Context Menu")
    vars.bool_1 = false
    vars.bool_2 = false
    return .Ok
}

// [SECTION] widgets_combo_custom_preview

/** Test BeginComboPreview() and ImGuiComboFlags_CustomPreview. */
widgets_combo_custom_preview #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_combo_custom_preview",
            gui_func = widgets_combo_custom_preview_gui,
            test_func = widgets_combo_custom_preview_test,
        }
    )
}

widgets_combo_custom_preview_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    items :: string.["AAAA", "BBBB", "CCCC", "DDDD", "EEEE"]

    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.text(g, "Custom preview:")

    if vars.step == 2 {
        imgui.set_next_item_width(g, imgui.get_frame_height(g) * 2.0)
    }

    color_square_size :: f32.[imgui.get_font_size(g), imgui.get_font_size(g)]
    color_flags :: imgui.ImGuiColorEditFlags_NoTooltip | imgui.ImGuiColorEditFlags_NoDragDrop
    open :: imgui.begin_combo(g, "custom", "", imgui.ImGuiComboFlags_None)
    if open {
        for item, n in items {
            imgui.push_id_int(g, cast[i32](n))
            _ = imgui.color_button(g, "##color", f32.[1.0, 0.5, 0.5, 1.0], color_flags, color_square_size)
            imgui.same_line(g)
            _ = imgui.selectable(g, item, false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
            imgui.pop_id(g)
        }
        imgui.end_combo(g)
    }
    combo_r :: g.last_item_data.rect
    window :: imgui.get_current_window(g)
    old_cmd_buffer_size :: window.draw_list.cmd_buffer.count

    if imgui.begin_combo_preview(g) {
        _ = imgui.color_button(g, "##color", f32.[1.0, 0.5, 0.5, 1.0], color_flags, color_square_size)
        imgui.text_unformatted(g, items[0])
        imgui.end_combo_preview(g)
    }

    // Test sameline restore behavior
    imgui.same_line(g)
    im_check_eq_no_ret(ctx, combo_r.min.y, window.dc.cursor_pos.y)
    im_check_eq(ctx, imgui.get_style(g).frame_padding.y, window.dc.curr_line_text_base_offset)?
    imgui.text(g, "HELLO")

    // Test draw call merging behavior
    if vars.step == 1 {
        im_check_eq(ctx, old_cmd_buffer_size, window.draw_list.cmd_buffer.count)?
    }
    if vars.step == 2 {
        im_check_eq(ctx, old_cmd_buffer_size + 2, window.draw_list.cmd_buffer.count)?
    }

    imgui.end(g)
    return .Ok
}

widgets_combo_custom_preview_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    vars.step = 0
    window_resize(ctx, "", f32.[400, 400])
    vars.step = 1
    yield(ctx, 2)
    vars.step = 2
    yield(ctx, 2)
    return .Ok
}

// [SECTION] widgets_text_null

/** Test null range in TextUnformatted() (#3615, #7391). */
widgets_text_null #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(t, ImGuiTest.{category = "widgets", name = "widgets_text_null", gui_func = widgets_text_null_gui})
}

widgets_text_null_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    str :: "hello world"
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    {
        p0 :: imgui.get_cursor_pos(g)
        // Upstream's (str, str + 5), (str + 1, str + 1) and NULL: the first five bytes, and two empty strings
        imgui.text_unformatted(g, strings_prefix(str, 5))
        imgui.text_unformatted(g, "")
        imgui.text_unformatted(g, "")
        p1 :: imgui.get_cursor_pos(g)
        im_check_eq(ctx, p0.y + imgui.get_text_line_height_with_spacing(g) * 3, p1.y)?
    }
    {
        p0 :: imgui.get_cursor_screen_pos(g)
        imgui.text_unformatted(g, "")
        imgui.same_line(g, 0.0, 0.0)
        p1 :: imgui.get_cursor_screen_pos(g)
        im_check_eq(ctx, p0, p1)?
    }
    {
        p0 :: imgui.get_cursor_screen_pos(g)
        // Upstream's (str + 1, str + 1) and (NULL, NULL): both empty
        imgui.draw_list_add_text(imgui.get_window_draw_list(g), p0, imgui.get_color_u32(g, .Text), "")
        imgui.draw_list_add_text(imgui.get_window_draw_list(g), p0, imgui.get_color_u32(g, .Text), "")
    }
    imgui.end(g)
    return .Ok
}

/** The first count bytes of a text, or all of it if it's shorter. */
strings_prefix :: fn(text : string, count : usize) -> string {
    bytes :: string_bytes(text)
    return string_of_bytes(bytes[0..<min(count, bytes.count)])
}

// [SECTION] widgets_text_long

/** Test long text rendering in TextUnformatted(). */
widgets_text_long #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // No GUI function: it runs over the demo's Example: Long text display
    needs(t, WIDGET_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "widgets",
            name = "widgets_text_long",
            test_func = widgets_text_long_test,
        }
    )
}

widgets_text_long_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Long text display")
    set_ref(ctx, "Example: Long text display")
    item_click(ctx, "Add 1000 lines")
    sleep_standard(ctx)

    log_panel :: window_info(ctx, "Log").window or_return im_check(ctx, false)
    imgui.set_scroll_y_window(log_panel, log_panel.scroll_max.y)
    sleep_standard(ctx)
    item_click(ctx, "Clear")
    combo_click(ctx, "Test type/Single call to TextUnformatted()")
    combo_click(ctx, "Test type/Multiple calls to Text(), clipped")
    combo_click(ctx, "Test type/Multiple calls to Text(), not clipped (slow)")
    window_close(ctx, "")
    return .Ok
}

// [SECTION] widgets_text_unformatted_fastpath

/**
 * Flex code paths that try to avoid formatting when "%s" is used as format. Also flex "%.*s" variant (#6846). Verify
 * case of passing NULL as string (#7016).
 */
widgets_text_unformatted_fastpath #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_text_unformatted_fastpath",
            gui_func = widgets_text_unformatted_fastpath_gui,
        }
    )
}

widgets_text_unformatted_fastpath_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.text(g, "%LO", "HEL")
    imgui.text(g, "%", "...")
    imgui.text_disabled(g, "%", "...")
    imgui.text_colored(g, imgui.color_convert_u32_to_float4(imgui.IM_COL32_WHITE), "%", "...")
    imgui.text_wrapped(g, "%", "...")
    im_check_str_eq(ctx, c_string(g.temp_buffer[0..<g.temp_buffer.count]), "HELLO")?

    /*
     * Upstream goes on with "%.*s" (a precision given as an argument, which Hemera's format strings don't have) and
     * with "%s" of a NULL string, logged to the clipboard as "(null)" (a Hemera string can't be null): not ported.
     */

    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_text_wrapped

/** Basic tests for wrapped text (probably more to add). */
widgets_text_wrapped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_text_wrapped",
            gui_func = widgets_text_wrapped_gui,
            test_func = widgets_text_wrapped_test,
        }
    )
}

widgets_text_wrapped_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoTitleBar)
    for n in 0..<6 {
        imgui.text(g, "Dummy %", n)
    }

    /*
     * Verify that vertices fit in bounding-box when clipped (#5919) (FIXME: we can't use our WIP capture vtx api as it
     * relies on items having an identifier)
     */
    draw_list :: imgui.get_window_draw_list(g)
    vtx_0 :: draw_list.vtx_current_idx
    imgui.text_wrapped(g, "This is a long wrapped text hello world hello world this is some long text")
    imgui.debug_draw_item_rect(g, imgui.im_col32(255, 0, 0, 255))
    rect := g.last_item_data.rect
    // FIXME???
    imgui.rect_expand(&rect, 2.0)
    match g.font_baked {
        case Some(baked) => rect.max.y -= baked.descent
        case None => {}
    }
    vtx_1 :: draw_list.vtx_current_idx
    for n in vtx_0..<vtx_1 {
        index :: cast[usize](n)
        // Bounds: the draw list's vertices up to vtx_current_idx are in its buffer
        if index < draw_list.vtx_buffer.count {
            im_check_no_ret(ctx, imgui.rect_contains(rect, draw_list.vtx_buffer[index].pos))
        }
    }
    for n in 0..<6 {
        imgui.text(g, "Dummy %", n)
    }
    imgui.end(g)
    return .Ok
}

widgets_text_wrapped_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    window_resize(ctx, "", f32.[g.font_size * 15, imgui.get_text_line_height_with_spacing(g) * 8])
    scroll_to_top(ctx, "")
    scroll_to_bottom(ctx, "")
    return .Ok
}

// [SECTION] widgets_text_wrapped_2

/**
 * Test for text wrapping with consecutive separators.
 * FIXME: This is tricky to test for at least until we finish/merge the drawlist analyzer which can parse characters
 * from vertices. For now we manually call CalcWordWrapPositionA().
 */
widgets_text_wrapped_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_text_wrapped_2",
            gui_func = widgets_text_wrapped_2_gui,
            prior_gui_func = widgets_text_wrapped_2_prior_gui,
        }
    )
}

/**
 * The "Test Window" widgets_text_wrapped leaves, which this test relies on in upstream's one context: its TextWrapped
 * wraps at the window's width from the first frame, where a window new on that frame has no width yet.
 */
widgets_text_wrapped_2_prior_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[g.font_size * 15, imgui.get_text_line_height_with_spacing(g) * 8], .Always)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoTitleBar)
    imgui.end(g)
    return .Ok
}

widgets_text_wrapped_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoTitleBar)
    s1 :: "abcde.."
    s2 :: "abcde.. That"
    local_off_x :: imgui.get_cursor_pos(g).x
    wrap_width :: imgui.calc_text_size(g, s1).x

    // Visualize output here, no actual test
    imgui.push_text_wrap_pos(g, wrap_width + local_off_x)
    imgui.text_unformatted(g, s1)
    imgui.spacing(g)
    // Though the '.' can fit in the first line, it's now at the second line.
    imgui.text_unformatted(g, s2)
    imgui.pop_text_wrap_pos(g)

    // Text wrapping with leading \n
    imgui.separator(g)
    imgui.text_wrapped(g, "\nHello")
    im_check_eq(ctx, imgui.get_item_rect_size(g), f32.[imgui.calc_text_size(g, "Hello").x, imgui.get_font_size(g) * 2])?

    imgui.end(g)

    // Tests
    font :: imgui.get_font(g) or_return im_check(ctx, false)
    s1_w :: imgui.font_calc_word_wrap_position(font, imgui.get_font_size(g), s1, wrap_width)
    im_check_eq(ctx, s1_w, s1.count)?
    return .Ok
}

// [SECTION] widgets_label_text

/** Test LabelText() variants layout (#4004). */
widgets_label_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(t, ImGuiTest.{category = "widgets", name = "widgets_label_text", gui_func = widgets_label_text_gui})
}

widgets_label_text_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    imgui.set_next_window_size(g, f32.[500, 500], .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    imgui.separator(g)
    imgui.label_text(g, "Single line label", "Single line text")
    im_check_eq(ctx, imgui.rect_get_height(&g.last_item_data.rect), imgui.get_frame_height(g))?

    imgui.separator(g)
    imgui.label_text(g, "Multi\n line\n label", "Single line text")
    im_check_eq(
        ctx,
        imgui.rect_get_height(&g.last_item_data.rect),
        imgui.get_text_line_height(g) * 3.0 + imgui.get_style(g).frame_padding.y * 2.0
    )?

    imgui.separator(g)
    imgui.label_text(g, "Single line label", "Multi\n line\n text")
    im_check_eq(
        ctx,
        imgui.rect_get_height(&g.last_item_data.rect),
        imgui.get_text_line_height(g) * 3.0 + imgui.get_style(g).frame_padding.y * 2.0
    )?

    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_menu_hover

/** Test hovering across levels of menu. */
widgets_menu_hover #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_hover",
            gui_func = widgets_menu_hover_gui,
            test_func = widgets_menu_hover_test,
        }
    )
}

widgets_menu_hover_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.button(g, "open") {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        _ = imgui.menu_item(g, "AAA", "", false, true)
        _ = imgui.menu_item(g, "BBB", "", false, true)
        if imgui.begin_menu(g, "CCC", true) {
            _ = imgui.menu_item(g, "CCC.2", "", false, true)
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "DDD", true) {
            _ = imgui.menu_item(g, "DDD.2", "", false, true)
            imgui.end_menu(g)
        }
        // Test non-menu_item() because they have a custom behavior.
        _ = imgui.button(g, "EEE")
        _ = imgui.menu_item(g, "FFF", "", false, true)
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_menu_hover_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    item_click(ctx, "open")
    set_ref(ctx, "//$FOCUSED")
    mouse_move(ctx, "BBB", ImGuiTestOpFlags_NoFocusWindow)
    mouse_move(ctx, "CCC", ImGuiTestOpFlags_NoFocusWindow)
    nav_window :: g.nav_window or_return im_check(ctx, false)
    im_check(ctx, (nav_window.flags & imgui.ImGuiWindowFlags_ChildMenu) != 0)?
    mouse_move(ctx, "DDD", ImGuiTestOpFlags_NoFocusWindow)
    im_check_eq(ctx, g.hovered_id_previous_frame, driver.get_id(ctx, "DDD"))?
    im_check(ctx, (nav_window_flags(g) & imgui.ImGuiWindowFlags_ChildMenu) != 0)?
    mouse_move(ctx, "EEE", ImGuiTestOpFlags_NoFocusWindow)
    im_check_eq(ctx, g.hovered_id_previous_frame, driver.get_id(ctx, "EEE"))?
    mouse_move(ctx, "FFF", ImGuiTestOpFlags_NoFocusWindow)
    im_check_eq(ctx, g.hovered_id_previous_frame, driver.get_id(ctx, "FFF"))?
    yield(ctx)
    im_check(ctx, (nav_window_flags(g) & imgui.ImGuiWindowFlags_ChildMenu) == 0)?
    return .Ok
}

/** g.NavWindow->Flags, or no flags when no window is focused (where upstream would crash). */
nav_window_flags :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiWindowFlags {
    match g.nav_window {
        case Some(window) => return window.flags
        case None => return imgui.ImGuiWindowFlags_None
    }
}

// [SECTION] widgets_menu_reopen

/** widgets_menu_reopen's and widgets_menu_reopen_2's variables. */
WindowMenuReopenVars :: struct {
    menu_is_visible              : bool,
    menu_was_once_not_visible    : bool,
    submenu_is_visible           : bool,
    submenu_was_once_not_visible : bool,
}

/** Test clicking on already opened menu doesn't make it flicker. */
widgets_menu_reopen #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_reopen",
            gui_func = widgets_menu_reopen_gui,
            test_func = widgets_menu_reopen_test,
        },
        WindowMenuReopenVars.{}
    )
}

widgets_menu_reopen_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowMenuReopenVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        vars.menu_is_visible = false
        vars.submenu_is_visible = false
        if imgui.begin_menu(g, "Menu", true) {
            vars.menu_is_visible = true
            _ = imgui.menu_item(g, "Menu.item", "", false, true)
            if imgui.begin_menu(g, "Submenu", true) {
                vars.submenu_is_visible = true
                _ = imgui.menu_item(g, "Submenu.item", "", false, true)
                imgui.end_menu(g)
            }
            else {
                vars.submenu_was_once_not_visible = true
            }
            imgui.end_menu(g)
        }
        else {
            vars.menu_was_once_not_visible = true
            vars.submenu_was_once_not_visible = true
        }
        imgui.end_menu_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_menu_reopen_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // This would likely work with menu_click("Menu") but going lower-level to ensure we don't mess with focus.
    vars :: get_vars[WindowMenuReopenVars](ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "##MenuBar/Menu", .Left, ImGuiTestOpFlags_NoFocusWindow)
    im_check(ctx, vars.menu_is_visible)?
    vars.menu_was_once_not_visible = false
    item_click(ctx, "##MenuBar/Menu", .Left, ImGuiTestOpFlags_NoFocusWindow)
    im_check(ctx, vars.menu_is_visible == false)?
    im_check(ctx, vars.menu_was_once_not_visible)?
    item_click(ctx, "##MenuBar/Menu", .Left, ImGuiTestOpFlags_NoFocusWindow)
    im_check(ctx, vars.menu_is_visible)?

    set_ref(ctx, "//$FOCUSED")
    vars.menu_was_once_not_visible = false
    item_click(ctx, "Submenu", .Left, ImGuiTestOpFlags_NoFocusWindow)
    im_check(ctx, vars.menu_is_visible)?
    im_check(ctx, vars.submenu_is_visible)?
    im_check(ctx, vars.menu_was_once_not_visible == false)?
    vars.submenu_was_once_not_visible = false

    item_click(ctx, "Submenu", .Left, ImGuiTestOpFlags_NoFocusWindow)
    im_check(ctx, vars.menu_is_visible)?
    im_check(ctx, vars.submenu_is_visible)?
    im_check(ctx, vars.menu_was_once_not_visible == false)?
    im_check(ctx, vars.submenu_was_once_not_visible == false)?
    return .Ok
}

// [SECTION] widgets_menu_reopen_2

/** Test menu reopens while moving up or down (#7325 highlighted an order-dependent issue). */
widgets_menu_reopen_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_reopen_2",
            gui_func = widgets_menu_reopen_2_gui,
            test_func = widgets_menu_reopen_2_test,
        },
        WindowMenuReopenVars.{}
    )
}

widgets_menu_reopen_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.begin(g, "Test Window", flags = NO_SAVED) {
        if imgui.begin_menu(g, "Nested1", true) {
            if imgui.begin_menu(g, "Nested2", true) {
                for i in 0..<10 {
                    storage : u8[64]
                    if imgui.begin_menu(g, format_into(storage, "%", i), true) {
                        imgui.text(g, "Nothing here")
                        imgui.end_menu(g)
                    }
                }
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
    }
    imgui.end(g)
    return .Ok
}

/** The center of an item's clipped rectangle, as ItemInfo(ref).RectClipped.GetCenter(). */
item_rect_clipped_center :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> imgui.ImVec2 {
    info :: item_info(ctx, ref)
    return imgui.rect_get_center(&info.rect_clipped)
}

widgets_menu_reopen_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    mouse_move(ctx, "Nested1")
    im_check_eq(ctx, g.open_popup_stack.count, 1)?
    mouse_move(ctx, "//$FOCUSED/Nested2")
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    mouse_move(ctx, "//$FOCUSED/0")

    set_ref(ctx, "//###Menu_01")

    // Same
    mouse_move(ctx, "0")
    im_check_eq(ctx, g.open_popup_stack.count, 3)?

    // Move down
    mouse_move(ctx, "1")
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    mouse_move(ctx, "2")
    im_check_eq(ctx, g.open_popup_stack.count, 3)?

    /*
     * Move up: between 2024/02/08 and 2024/02/20 closure of /2 led to new_frame() running
     * "if (g.nav_window && !g.nav_window.was_active) focus_top_most_window_under_one(NULL, etc.)"
     * and focus_top_most_window_under_one() only look for top-level windows. (#7325)
     */
    mouse_move(ctx, "1")
    im_check_eq(ctx, g.open_popup_stack.count, 3)?

    // Move down instantaneously to exercise successive frames opens (#7325)
    mouse_teleport_to_pos(ctx, item_rect_clipped_center(ctx, "3"), ImGuiTestOpFlags_NoYield)
    yield(ctx)
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    mouse_teleport_to_pos(ctx, item_rect_clipped_center(ctx, "5"), ImGuiTestOpFlags_NoYield)
    yield(ctx)
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    yield(ctx)
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    mouse_teleport_to_pos(ctx, item_rect_clipped_center(ctx, "4"), ImGuiTestOpFlags_NoYield)
    yield(ctx)
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    mouse_teleport_to_pos(ctx, item_rect_clipped_center(ctx, "3"), ImGuiTestOpFlags_NoYield)
    yield(ctx)
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    yield(ctx)
    // Broken before 2024/02/27
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    return .Ok
}

// [SECTION] widgets_menu_in_popup

/** Test menus inside a popup (not a menubar), notably for #43. */
widgets_menu_in_popup #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "widgets_menu_in_popup",
            gui_func = widgets_menu_in_popup_gui,
            test_func = widgets_menu_in_popup_test,
        }
    )
}

widgets_menu_in_popup_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.begin(g, "Test Window", flags = NO_SAVED) {
        if imgui.begin_menu(g, "Menu1", true) {
            _ = imgui.menu_item(g, "MenuItem1", "", false, true)
            _ = imgui.menu_item(g, "MenuItem2", "", false, true)
            imgui.end_menu(g)
        }
    }
    imgui.end(g)
    return .Ok
}

widgets_menu_in_popup_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "//Test Window")
    menu_click(ctx, "Menu1/MenuItem1")
    menu_click(ctx, "Menu1/MenuItem2")
    return .Ok
}

// [SECTION] widgets_menu_mouse_hold

/** widgets_menu_mouse_hold's variables. */
PopupMenuHoldVars :: struct {
    query_vars_base_id : imgui.ImGuiID,
    status : ImGuiTestGenericItemStatus,
}

/** Test navigating menus with mouse button is held down. */
widgets_menu_mouse_hold #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_mouse_hold",
            gui_func = widgets_menu_mouse_hold_gui,
            test_func = widgets_menu_mouse_hold_test,
        },
        PopupMenuHoldVars.{}
    )
}

/** The GUI function's CreateMenu lambda. */
widgets_menu_mouse_hold_create_menu :: fn(g : ptr[mut imgui.ImGuiContext], vars : ptr[mut PopupMenuHoldVars]) {
    base_id :: imgui.get_id(g, "")
    if vars.query_vars_base_id == base_id {
        test_generic_item_status_clear(&vars.status)
    }

    if imgui.begin_menu(g, "AAA", true) {
        if imgui.begin_menu(g, "BBB", true) {
            clicked :: imgui.menu_item(g, "CCC", "", false, true)
            if vars.query_vars_base_id == base_id {
                test_generic_item_status_query_set(g, &vars.status, false)
                // is_item_clicked() fails when mouse is dragged while pressed down
                if !imgui.is_item_clicked(g, .Left) {
                    vars.status.clicked += count_of(clicked)
                }
            }
            imgui.end_menu(g)
        }
        // FIXME: Add some testing from holding this first
        _ = imgui.menu_item(g, "Item", "", false, true)
        imgui.end_menu(g)
    }
}

/** The GUI function's CreateMenuBar lambda. */
widgets_menu_mouse_hold_create_menu_bar :: fn(g : ptr[mut imgui.ImGuiContext], vars : ptr[mut PopupMenuHoldVars]) {
    _ = imgui.begin_menu_bar(g)
    widgets_menu_mouse_hold_create_menu(g, vars)
    imgui.end_menu_bar(g)
}

widgets_menu_mouse_hold_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[PopupMenuHoldVars](ctx)

    // Window with menu bar
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    widgets_menu_mouse_hold_create_menu_bar(g, vars)

    // Popup with menu bar
    if imgui.button(g, "Open Popup") {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_MenuBar) {
        widgets_menu_mouse_hold_create_menu_bar(g, vars)
        imgui.end_popup(g)
    }

    // Modal with menu bar
    if imgui.button(g, "Open Modal") {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup_modal(g, "Modal", flags_in = imgui.ImGuiWindowFlags_MenuBar) {
        widgets_menu_mouse_hold_create_menu_bar(g, vars)
        if imgui.is_key_pressed(g, .Escape) {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }

    // Popup with menu
    if imgui.button(g, "Open Menu") {
        _ = imgui.open_popup(g, "Menu", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Menu", imgui.ImGuiWindowFlags_None) {
        widgets_menu_mouse_hold_create_menu(g, vars)
        imgui.end_popup(g)
    }

    imgui.end(g)
    return .Ok
}

/** One of widgets_menu_mouse_hold's variants: the button opening it ("" for none), and its menus' base. */
PopupMenuHoldTestData :: struct {
    open_button : string,
    menu_base : string,
}

widgets_menu_mouse_hold_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[PopupMenuHoldVars](ctx)
    set_ref(ctx, "Test Window")

    test_data :: PopupMenuHoldTestData.[
        // Test from a window menu bar.
        PopupMenuHoldTestData.{open_button = "", menu_base = "##MenuBar"},
        // Test from popup menu bar.
        PopupMenuHoldTestData.{open_button = "Open Popup", menu_base = "##MenuBar"},
        // Test from modal menu bar.
        PopupMenuHoldTestData.{open_button = "Open Modal", menu_base = "##MenuBar"},
        // Test from popup menu.
        PopupMenuHoldTestData.{open_button = "Open Menu", menu_base = ""}
    ]

    for td, variant in test_data {
        driver.log_debug(ctx, "Variant: %", variant)
        storage : u8[64]
        if td.open_button.count > 0 {
            item_click(ctx, format_into(storage, "//Test Window/%", td.open_button))
        }
        else {
            window_focus(ctx, "//Test Window")
        }
        set_ref(ctx, "//$FOCUSED")
        vars.query_vars_base_id = driver.get_id(ctx, td.menu_base)
        if td.menu_base.count > 0 {
            mouse_move(ctx, format_into(storage, "%/AAA", td.menu_base))
        }
        else {
            mouse_move(ctx, "AAA", ImGuiTestOpFlags_NoFocusWindow)
        }
        mouse_down(ctx)
        /*
         * FIXME-TESTS: Pressing menu item whose menu is already open, causes open menu to flicker.
         * This is a regression since 48f263336bc7651e0b648d9aaacd7828e31b23f8. Yield one frame to
         * give flickering window time to reappear so menu_action() does not fail.
         */
        yield(ctx)
        menu_action(ctx, .Hover, "AAA/BBB/CCC")
        im_check_eq(ctx, ctx.ui_context.active_id, 0)?
        im_check_eq(ctx, vars.status.hovered, 1)?
        mouse_up(ctx)
        im_check_eq(ctx, vars.status.clicked, 1)?
    }
    return .Ok
}

// [SECTION] widgets_menu_menusets

/** Test menuset separation. */
widgets_menu_menusets #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    /*
     * "Menu inside a regular window" and "Menu" show the demo's ShowExampleMenuFile, in Example: Main Menu Bar's
     * section
     */
    needs(
        t,
        WIDGET_TESTS_PORTED
            && DEMO_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
            && imgui.WIDGETS_DRAG_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "widgets",
            name = "widgets_menu_menusets",
            test_func = widgets_menu_menusets_test,
        }
    )
}

/** g.OpenPopupStack.back().OpenParentId, or 0 when no popup is open (where upstream would crash). */
open_popup_stack_back_parent_id :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiID {
    if g.open_popup_stack.count == 0 {
        return 0
    }
    return g.open_popup_stack[g.open_popup_stack.count - 1].open_parent_id
}

widgets_menu_menusets_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Dear ImGui Demo")
    window_resize(ctx, "", f32.[350, 600])
    item_open(ctx, "Popups & Modal windows")
    item_open(ctx, "Menus inside a regular window")
    demo_window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    // Do not hover any menus.
    mouse_move_to_pos(ctx, demo_window.pos)

    // 1. Open a menu and hover a menu that does not belong to open menuset.
    menu_click(ctx, "Examples")
    im_check(ctx, g.open_popup_stack.count == 1)?
    popup_parent_id :: open_popup_stack_back_parent_id(g)
    mouse_move(
        ctx,
        "Menus inside a regular window/Menu inside a regular window",
        ImGuiTestOpFlags_NoFocusWindow | ImGuiTestOpFlags_NoCheckHoveredId
    )
    im_check(ctx, g.open_popup_stack.count == 1)?
    im_check_eq(ctx, open_popup_stack_back_parent_id(g), popup_parent_id)?

    /*
     * 2. Hover a menu without another opened menuset.
     * Do not hover any menus.
     */
    mouse_move_to_pos(ctx, demo_window.pos)
    popup_close_all(ctx)
    mouse_move(ctx, "Menus inside a regular window/Menu inside a regular window")
    im_check(ctx, g.open_popup_stack.count == 1)?
    im_check_ne(ctx, open_popup_stack_back_parent_id(g), popup_parent_id)?

    // 3. Now do same as 1. except in reverse order.
    mouse_move(ctx, "##MenuBar/Examples", ImGuiTestOpFlags_NoFocusWindow | ImGuiTestOpFlags_NoCheckHoveredId)
    im_check(ctx, g.open_popup_stack.count == 0)?

    // 4. Clicking another menuset should finally open it.
    menu_click(ctx, "Examples")
    im_check(ctx, g.open_popup_stack.count == 1)?
    im_check_eq(ctx, open_popup_stack_back_parent_id(g), popup_parent_id)?

    // Verify that menu doesn't close while activating an item and dragging back over parent menu (#6869)
    item_close(ctx, "Popups & Modal windows")
    menu_click(ctx, "Menu")
    mouse_move(ctx, "//$FOCUSED/New")
    pos :: imgui.get_mouse_pos(g)
    // Click drag_float()
    menu_click(ctx, "Menu/Options/Value")
    mouse_down(ctx)
    yield(ctx)
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//$FOCUSED/Value"))?
    // Move back to "New" item
    mouse_move_to_pos(ctx, pos)
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//$FOCUSED/Value"))?
    return .Ok
}

// [SECTION] widgets_menu_append

/** Test menu appending (#1207). */
widgets_menu_append #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_append",
            gui_func = widgets_menu_append_gui,
            test_func = widgets_menu_append_test,
        }
    )
}

widgets_menu_append_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(
        g,
        "Append Menus",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize | imgui.ImGuiWindowFlags_MenuBar
    )
    _ = imgui.begin_menu_bar(g)

    // Menu that we will append to.
    if imgui.begin_menu(g, "First Menu", true) {
        _ = imgui.menu_item(g, "1 First", "", false, true)
        if imgui.begin_menu(g, "Second Menu", true) {
            _ = imgui.menu_item(g, "2 First", "", false, true)
            imgui.end_menu(g)
        }
        imgui.end_menu(g)
    }

    // Append to first menu.
    if imgui.begin_menu(g, "First Menu", true) {
        if imgui.menu_item(g, "1 Second", "", false, true) {
            vars.bool_1 = true
        }
        if imgui.begin_menu(g, "Second Menu", true) {
            _ = imgui.menu_item(g, "2 Second", "", false, true)

            // To test left<>right movement within
            _ = imgui.button(g, "AAA")
            imgui.same_line(g)
            _ = imgui.button(g, "BBB")

            imgui.end_menu(g)
        }
        imgui.end_menu(g)
    }

    imgui.end_menu_bar(g)
    imgui.end(g)
    return .Ok
}

widgets_menu_append_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Append Menus")
    menu_click(ctx, "First Menu")
    menu_click(ctx, "First Menu/1 First")
    im_check_eq(ctx, vars.bool_1, false)?
    menu_click(ctx, "First Menu/1 Second")
    im_check_eq(ctx, vars.bool_1, true)?
    menu_click(ctx, "First Menu/Second Menu/2 First")
    menu_click(ctx, "First Menu/Second Menu/2 Second")

    // Test that Left<>Right navigation work on appended menu
    g :: ctx.ui_context
    menu_click(ctx, "First Menu/Second Menu/AAA")
    // nav_move_to(ctx, "//$FOCUSED/AAA")
    yield(ctx, 2)
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/AAA"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/BBB"))?
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/AAA"))?
    return .Ok
}

// [SECTION] widgets_menu_path

/** Test use of ### operator in menu path. */
widgets_menu_path #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_path",
            gui_func = widgets_menu_path_gui,
            test_func = widgets_menu_path_test,
        }
    )
}

widgets_menu_path_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(
        g,
        "Test Window",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize | imgui.ImGuiWindowFlags_MenuBar
    )
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "First", true) {
            if imgui.begin_menu(g, "Second", true) {
                _ = imgui.menu_item(g, "Item", "", false, true)
                imgui.end_menu(g)
            }
            if imgui.begin_menu(g, "Third###Hello", true) {
                _ = imgui.menu_item(g, "Item", "", false, true)
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "File###Menu_File", true) {
            _ = imgui.menu_item(g, "New###Menu_FileNew", "", false, true)
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_menu_path_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    menu_click(ctx, "First/Second/Item")
    menu_click(ctx, "First/Third###Hello/Item")

    menu_click(ctx, "First/Second")
    item_click(ctx, "**/Item")

    menu_click(ctx, "###Menu_File")
    menu_click(ctx, "###Menu_File/###Menu_FileNew")
    return .Ok
}

// [SECTION] widgets_menu_separator

/** Test text capture of separator in a menu. */
widgets_menu_separator #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.IMGUI_LOGGING_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_separator",
            gui_func = widgets_menu_separator_gui,
            test_func = widgets_menu_separator_test,
        }
    )
}

widgets_menu_separator_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        imgui.log_to_buffer(g, -1)
        if imgui.begin_menu(g, "File", true) {
            imgui.end_menu(g)
        }
        imgui.separator(g)
        im_check_eq(ctx, imgui.get_item_rect_max(g).y - imgui.get_item_rect_min(g).y, imgui.get_frame_height(g))?
        if imgui.begin_menu(g, "Edit", true) {
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
        buffer_set(vars.str_1, imgui.text_buffer_c_str(&g.log_buffer))
        imgui.log_finish(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_menu_separator_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    im_check_str_eq(ctx, c_string(vars.str_1), "[ File ] | [ Edit ]")?
    return .Ok
}

// [SECTION] widgets_menu_mainmenubar_append

/** Test main menubar appending. */
widgets_menu_mainmenubar_append #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_mainmenubar_append",
            gui_func = widgets_menu_mainmenubar_append_gui,
            test_func = widgets_menu_mainmenubar_append_test,
        }
    )
}

widgets_menu_mainmenubar_append_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Menu that we will append to.
    vars :: &ctx.generic_vars
    if imgui.begin_main_menu_bar(g) {
        if imgui.begin_menu(g, "First Menu", true) {
            imgui.end_menu(g)
        }
        imgui.end_main_menu_bar(g)
    }

    // Append to first menu.
    if imgui.begin_main_menu_bar(g) {
        if imgui.begin_menu(g, "Second Menu", true) {
            if imgui.menu_item(g, "Second", "", false, true) {
                vars.bool_1 = true
            }
            imgui.end_menu(g)
        }
        imgui.end_main_menu_bar(g)
    }
    return .Ok
}

widgets_menu_mainmenubar_append_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "##MainMenuBar")
    menu_click(ctx, "Second Menu/Second")
    im_check_eq(ctx, vars.bool_1, true)?
    return .Ok
}

// [SECTION] widgets_menu_mainmenubar_navigation

/** Test main menubar navigation. */
widgets_menu_mainmenubar_navigation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_mainmenubar_navigation",
            gui_func = widgets_menu_mainmenubar_navigation_gui,
            test_func = widgets_menu_mainmenubar_navigation_test,
        }
    )
}

widgets_menu_mainmenubar_navigation_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.begin_main_menu_bar(g) {
        if imgui.begin_menu(g, "Menu 1", true) {
            if imgui.begin_menu(g, "Sub Menu 1", true) {
                _ = imgui.menu_item(g, "Item 1", "", false, true)
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Menu 2", true) {
            if imgui.begin_menu(g, "Sub Menu 2-1", true) {
                _ = imgui.menu_item(g, "Item 2", "", false, true)
                imgui.end_menu(g)
            }
            if imgui.begin_menu(g, "Sub Menu 2-2", true) {
                _ = imgui.menu_item(g, "Item 3", "", false, true)
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_menu_mainmenubar_navigation_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    menu_click(ctx, "##MainMenuBar/Menu 1")

    // Click doesn't affect g.nav_id which is null at this point

    // Test basic key Navigation
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Sub Menu 1"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Item 1"))?
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Sub Menu 1"))?
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "##MainMenuBar##MenuBar/Menu 1"))?

    // FIXME-TESTS: Workaround so TestEngine can find again Menu 1
    mouse_move(ctx, "##MainMenuBar##MenuBar/Menu 2")

    /*
     * Test forwarding of nav event to parent when there's no match in the current menu
     * Going from "Menu 1/Sub Menu 1/Item 1" to "Menu 2"
     */
    item_click(ctx, "##MainMenuBar##MenuBar/Menu 1")
    key_press(ctx, key(.DownArrow))
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Item 1"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "##MainMenuBar##MenuBar/Menu 2"))?

    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Sub Menu 2-1"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Item 2"))?

    key_press(ctx, key(.LeftArrow))
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Sub Menu 2-2"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Item 3"))?
    return .Ok
}

// [SECTION] widgets_menu_mainmenubar_release_focus

/** Test main menubar automatically releasing focus + bug overriding layer (#8355). */
widgets_menu_mainmenubar_release_focus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.TABLES_MAIN_PORTED
            && imgui.TABLES_ACCESSORS_PORTED
            && imgui.TABLES_ROWS_PORTED
            && imgui.TABLES_COLUMN_WIDTHS_PORTED
            && imgui.TABLES_DRAWING_PORTED
            && imgui.TABLES_SETTINGS_PORTED
            && imgui.TABLES_GARBAGE_COLLECTION_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_menu_mainmenubar_release_focus",
            gui_func = widgets_menu_mainmenubar_release_focus_gui,
            test_func = widgets_menu_mainmenubar_release_focus_test,
        }
    )
}

widgets_menu_mainmenubar_release_focus_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.button(g, "OK")
    imgui.end(g)
    if imgui.begin_main_menu_bar(g) {
        if imgui.begin_menu(g, "File", true) {
            _ = imgui.menu_item(g, "Hedhehog", "", false, true)
            imgui.end_menu(g)
        }
        _ = imgui.button(g, "BUTTON")
        imgui.set_next_item_width(g, 100)
        _ = imgui.input_text(g, "InputText1", vars.str_1)
        if imgui.begin_table(g, "Table", 1, imgui.ImGuiTableFlags_None, f32.[0, 0], 0) {
            _ = imgui.table_next_column(g)
            imgui.set_next_item_width(g, 100)
            _ = imgui.input_text(g, "InputText2", vars.str_1)
            imgui.end_table(g)
        }
        imgui.end_main_menu_bar(g)
    }
    return .Ok
}

widgets_menu_mainmenubar_release_focus_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    test_window :: get_window_by_ref(ctx, "//Test Window")
    item_click(ctx, "//Test Window/OK")
    im_check_eq(ctx, g.nav_window, test_window)?

    /*
     * It's not well specced, but MenuLayer->MainLayer is currently effectively done on focus_window(),
     * which closing a menu does, but not e.g. clicking a button. That's why we press Escape.
     * It may be the saner behavior that we limit this to closing menu, so maybe current behavior i the best.
     */
    // FIXME-TESTS: It's pretty shitty we don't have a clear standard to use that yet
    set_ref(ctx, "##MainMenuBar")
    item_click(ctx, "##MenuBar/BUTTON")
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "##MenuBar/BUTTON"))?
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Menu)?
    im_check_ne(ctx, g.nav_window, test_window)?

    // Leave menu layer
    key_press(ctx, key(.Escape))
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?
    im_check_eq(ctx, g.nav_window, test_window)?

    menu_click(ctx, "InputText1")
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Menu)?
    // Deactivate InputText
    key_press(ctx, key(.Escape))
    // Leave menu layer
    key_press(ctx, key(.Escape))
    yield(ctx)
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?
    im_check_eq(ctx, g.nav_window, test_window)?

    item_click(ctx, "##MenuBar/Table/InputText2")
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Menu)?
    // Deactivate InputText
    key_press(ctx, key(.Escape))
    // Leave menu layer
    key_press(ctx, key(.Escape))
    yield(ctx)
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?
    im_check_eq(ctx, g.nav_window, test_window)?
    return .Ok
}

// [SECTION] Multi-select helpers

/**
 * What every multi-select test needs: windows that may scroll, selectables, and the multi-select, its helpers and box
 * selection (which BeginMultiSelect may reach), and navigation, which the tests' keys and its own requests go through.
 */
MULTISELECT_TESTS_PORTED :: WIDGET_TESTS_PORTED
    && imgui.WIDGETS_MAIN_PORTED
    && imgui.WIDGETS_SELECTABLE_PORTED
    && imgui.WIDGETS_MULTI_SELECT_PORTED
    && imgui.WIDGETS_MULTI_SELECT_HELPERS_PORTED
    && imgui.WIDGETS_BOX_SELECT_PORTED
    && DRIVER_NAV_PORTED

/** Every table section, for the tests that draw a table. */
TABLE_SECTIONS_PORTED :: imgui.TABLES_MAIN_PORTED
    && imgui.TABLES_ACCESSORS_PORTED
    && imgui.TABLES_ROWS_PORTED
    && imgui.TABLES_COLUMN_CHANGES_PORTED
    && imgui.TABLES_COLUMN_WIDTHS_PORTED
    && imgui.TABLES_DRAWING_PORTED
    && imgui.TABLES_SORTING_PORTED
    && imgui.TABLES_HEADERS_PORTED
    && imgui.TABLES_CONTEXT_MENU_PORTED
    && imgui.TABLES_SETTINGS_PORTED
    && imgui.TABLES_GARBAGE_COLLECTION_PORTED

/** ExampleNames: names for the items of the multi-select tests. */
EXAMPLE_NAMES :: string.[
    "Artichoke", "Arugula", "Asparagus", "Avocado", "Bamboo Shoots", "Bean Sprouts", "Beans", "Beet", "Belgian Endive",
    "Bell Pepper", "Bitter Gourd", "Bok Choy", "Broccoli", "Brussels Sprouts", "Burdock Root", "Cabbage", "Calabash",
    "Capers", "Carrot", "Cassava", "Cauliflower", "Celery", "Celery Root", "Celcuce", "Chayote", "Chinese Broccoli",
    "Corn", "Cucumber", "AAAB"
]

/*
 * Test MultiSelect API. Upstream's ExampleSelection derives from ImGuiSelectionBasicStorage to add EmitBasicItems and
 * EmitBasicLoop: here the storage is used as it is, and those are functions taking it.
 */

/** selection.Contains(n): whether an item, by its index as its ID, is selected. */
example_selection_contains :: fn(selection : ptr[imgui.ImGuiSelectionBasicStorage], n : i32) -> bool {
    return imgui.selection_basic_storage_contains(selection, cast[imgui.ImGuiID](n))
}

/** selection.ApplyRequests(ms_io), with the ms_io begin_multi_select or end_multi_select gave. */
example_selection_apply_requests :: fn(
    g : ptr[mut imgui.ImGuiContext],
    selection : ptr[mut imgui.ImGuiSelectionBasicStorage],
    ms_io : ptr[mut imgui.ImGuiMultiSelectIO]?
) {
    match ms_io {
        case Some(io) => imgui.selection_basic_storage_apply_requests(selection, io)
        case None => assert(false, "no multi-select IO")
    }
}

/** ExampleSelection::EmitBasicItems(): a selectable for each item, labelled with label_format and its index. */
example_selection_emit_basic_items :: fn(
    g : ptr[mut imgui.ImGuiContext],
    selection : ptr[mut imgui.ImGuiSelectionBasicStorage],
    ms_io : ptr[mut imgui.ImGuiMultiSelectIO]?,
    items_count : i32,
    label_format : string
) {
    for item_n in 0..<items_count {
        item_id :: imgui.selection_basic_storage_get_storage_id_from_index(selection, item_n)
        item_selected :: imgui.selection_basic_storage_contains(selection, item_id)
        imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](item_n))
        storage : u8[64]
        _ = imgui.selectable(
            g,
            format_into(storage, label_format, item_n),
            item_selected,
            imgui.ImGuiSelectableFlags_None,
            f32.[0, 0]
        )
        /*
         * if imgui.is_item_toggled_selection(g) {
         *    set_selected(item_n, !item_selected)
         * }
         */
    }
}

/** ExampleSelection::EmitBasicLoop(): a whole multi-select scope of items_count selectables. */
example_selection_emit_basic_loop :: fn(
    g : ptr[mut imgui.ImGuiContext],
    selection : ptr[mut imgui.ImGuiSelectionBasicStorage],
    flags : imgui.ImGuiMultiSelectFlags,
    items_count : i32,
    label_format : string
) {
    ms_io := imgui.begin_multi_select(g, flags, selection.size, items_count)
    example_selection_apply_requests(g, selection, ms_io)
    example_selection_emit_basic_items(g, selection, ms_io, items_count, label_format)
    ms_io = imgui.end_multi_select(g)
    example_selection_apply_requests(g, selection, ms_io)
}

/** The multi-select tests' variables. */
MultiSelectTestVars :: struct {
    selection_0        : imgui.ImGuiSelectionBasicStorage,
    selection_1        : imgui.ImGuiSelectionBasicStorage,
    test_0             : bool,
    multi_select_flags : imgui.ImGuiMultiSelectFlags = imgui.ImGuiMultiSelectFlags_None,
    window_flags       : imgui.ImGuiWindowFlags      = imgui.ImGuiWindowFlags_AlwaysAutoResize,
    /** Upstream's ctx->Test->ArgVariant: 0 for selectables, 1 for tree nodes. */
    arg_variant : i32,
}

/** ~MultiSelectTestVars(): free what its selections hold. */
free_multi_select_test_vars :: fn(vars : ptr[mut MultiSelectTestVars]) {
    runtime.array_free(&vars.selection_0.storage.data)
    runtime.array_free(&vars.selection_1.storage.data)
}

multiselect_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0

    ITEMS_COUNT :: 100
    imgui.set_next_window_pos(g, main_viewport_pos(g), .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | vars.window_flags)
    imgui.text(g, "(Size = %{3} items)", selection.size)
    imgui.separator(g)

    ms_io := imgui.begin_multi_select(g, vars.multi_select_flags, selection.size, ITEMS_COUNT)
    example_selection_apply_requests(g, selection, ms_io)

    if vars.arg_variant == 1 {
        imgui.push_style_var(g, .ItemSpacing, f32.[imgui.get_style(g).item_spacing.x, 0.0])
    }

    clipper := imgui.ImGuiListClipper.{}
    imgui.list_clipper_begin(g, &clipper, ITEMS_COUNT)
    if ms_io_range_src_item(ms_io) > 0 {
        imgui.list_clipper_include_item_by_index(&clipper, cast[i32](ms_io_range_src_item(ms_io)))
    }
    loop {
        for item_n in clipper.display_start..<clipper.display_end {
            storage : u8[64]
            label :: format_into(storage, "Object %{04}", item_n)
            item_selected :: example_selection_contains(selection, item_n)

            imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](item_n))
            if vars.arg_variant == 0 {
                _ = imgui.selectable(g, label, item_selected, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
                /*
                 * if imgui.is_item_toggled_selection(g) {
                 *    imgui.debug_log(g, "Item % toggled selection %->%\n", item_n, item_selected, !item_selected)
                 *    selection.set_selected(item_n, !item_selected)
                 * }
                 */
            }
            else if vars.arg_variant == 1 {
                flags := imgui.ImGuiTreeNodeFlags_SpanAvailWidth
                flags |= imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick | imgui.ImGuiTreeNodeFlags_OpenOnArrow
                if item_selected {
                    flags |= imgui.ImGuiTreeNodeFlags_Selected
                }
                if imgui.tree_node_ex(g, label, flags) {
                    imgui.tree_pop(g)
                }
            }
        }
    }
    while imgui.list_clipper_step(g, &clipper)

    if vars.arg_variant == 1 {
        imgui.pop_style_var(g)
    }

    ms_io = imgui.end_multi_select(g)
    example_selection_apply_requests(g, selection, ms_io)

    imgui.end(g)
    return .Ok
}

/** ms_io->RangeSrcItem, or -1 (ImGuiSelectionUserData_Invalid) when there's no IO. */
ms_io_range_src_item :: fn(ms_io : ptr[mut imgui.ImGuiMultiSelectIO]?) -> imgui.ImGuiSelectionUserData {
    match ms_io {
        case Some(io) => return io.range_src_item
        case None => return -1
    }
}

multiselect_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    /*
     * We are using lots of mouse_move+mouse_down+mouse_up (instead of item_click) because we need to test precise
     * mouse_up vs mouse_down reactions.
     */
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0

    is_treenode_test :: vars.arg_variant == 1

    set_ref(ctx, "Test Window")
    for step in 0..<2 {
        driver.log_info(ctx, "STEP %", step)
        vars.multi_select_flags = if step == 0 {
            imgui.ImGuiMultiSelectFlags_SelectOnAuto
        }
        else {
            imgui.ImGuiMultiSelectFlags_SelectOnClickRelease
        }
        vars.multi_select_flags |= imgui.ImGuiMultiSelectFlags_ClearOnEscape
        click_release :: (vars.multi_select_flags & imgui.ImGuiMultiSelectFlags_SelectOnClickRelease) != 0

        imgui.selection_basic_storage_clear(selection)
        yield(ctx)
        im_check_eq(ctx, selection.size, 0)?

        // Single click
        item_click(ctx, "Object 0000")
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 0), true)?

        // Verify that click on another item alter selection on mouse_down
        mouse_move(ctx, "Object 0001")
        if click_release {
            mouse_down(ctx, .Left)
            im_check_eq(ctx, selection.size, 1)?
            im_check_eq(ctx, example_selection_contains(selection, 0), true)?
            mouse_up(ctx, .Left)
            im_check_eq(ctx, selection.size, 1)?
            im_check_eq(ctx, example_selection_contains(selection, 1), true)?
        }
        else {
            mouse_down(ctx, .Left)
            im_check_eq(ctx, selection.size, 1)?
            im_check_eq(ctx, example_selection_contains(selection, 1), true)?
            mouse_up(ctx, .Left)
        }

        // CTRL-A
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
        im_check_eq(ctx, selection.size, 100)?

        // Verify that click on selected item clear other items from selection on mouse_up, not mouse_down
        mouse_move(ctx, "Object 0001")
        mouse_down(ctx, .Left)
        im_check_eq(ctx, selection.size, 100)?
        mouse_up(ctx, .Left)
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 1), true)?

        // Test SHIFT+Click
        item_click(ctx, "Object 0001")
        key_down(ctx, imgui.ImGuiMod_Shift)
        mouse_move(ctx, "Object 0006")
        if click_release {
            mouse_down(ctx, .Left)
            im_check_eq(ctx, selection.size, 1)?
            mouse_up(ctx, .Left)
            im_check_eq(ctx, selection.size, 6)?
        }
        else {
            mouse_down(ctx, .Left)
            im_check_eq(ctx, selection.size, 6)?
            mouse_up(ctx, .Left)
        }
        key_up(ctx, imgui.ImGuiMod_Shift)

        // Test that CTRL+A preserve RangeSrc (which was 0001)
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
        im_check_eq(ctx, selection.size, 100)?
        key_down(ctx, imgui.ImGuiMod_Shift)
        item_click(ctx, "Object 0008")
        key_up(ctx, imgui.ImGuiMod_Shift)
        // 0001->0008
        im_check_eq(ctx, selection.size, 8)?

        /*
         * Test reverse clipped SHIFT+Click
         * FIXME-TESTS: item_info query could disable clipper?
         * FIXME-TESTS: We would need to disable clipper because it conveniently rely on cliprect which is affected by
         * actual viewport, so scroll_to_bottom() is not enough...
         */
        // scroll_to_bottom(ctx, "")
        item_click(ctx, "Object 0030")
        scroll_to_top(ctx, "")
        key_down(ctx, imgui.ImGuiMod_Shift)
        item_click(ctx, "Object 0002")
        key_up(ctx, imgui.ImGuiMod_Shift)
        im_check_eq(ctx, selection.size, 29)?

        /*
         * Test ESC to clear selection
         * FIXME-TESTS: Feature not implemented
         */
        key_press(ctx, key(.Escape))
        yield(ctx)
        im_check_eq(ctx, selection.size, 0)?

        // Test CTRL+Click
        item_click(ctx, "Object 0001")
        im_check_eq(ctx, selection.size, 1)?
        key_down(ctx, imgui.ImGuiMod_Ctrl)
        item_click(ctx, "Object 0006")
        item_click(ctx, "Object 0007")
        key_up(ctx, imgui.ImGuiMod_Ctrl)
        im_check_eq(ctx, selection.size, 3)?
        item_click(ctx, "Object 0008")
        im_check_eq(ctx, selection.size, 1)?

        // Test SHIFT+Arrow
        item_click(ctx, "Object 0002")
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0002"))?
        im_check_eq(ctx, selection.size, 1)?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
        key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0004"))?
        im_check_eq(ctx, selection.size, 3)?

        // Test CTRL+Arrow
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow))
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0006"))?
        im_check_eq(ctx, selection.size, 3)?

        // Test SHIFT+Arrow after a gap
        key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0007"))?
        im_check_eq(ctx, selection.size, 6)?

        // Test SHIFT+Arrow reducing selection
        key_press(ctx, imgui.ImGuiMod_Shift | key(.UpArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0006"))?
        im_check_eq(ctx, selection.size, 5)?

        // Test CTRL+Shift+Arrow moving or appending without reducing selection
        key_press(ctx, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Shift | key(.UpArrow), 4)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0002"))?
        im_check_eq(ctx, selection.size, 5)?

        // Test SHIFT+Arrow replacing selection
        key_press(ctx, imgui.ImGuiMod_Shift | key(.UpArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0001"))?
        im_check_eq(ctx, selection.size, 2)?

        // Test Arrow replacing selection
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0002"))?
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 2), true)?

        // Test keyboard activation (Space/Enter)
        item_click(ctx, "Object 0001")
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow))
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow))
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 1), true)?
        // Over 0003 while not selected
        key_press(ctx, key(.Space))
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 3), true)?
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow))
        // Over 0004
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Space))
        im_check_eq(ctx, selection.size, 2)?
        im_check_eq(ctx, example_selection_contains(selection, 3), true)?
        im_check_eq(ctx, example_selection_contains(selection, 4), true)?
        // Over 0004 while selected
        key_press(ctx, key(.Space))
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 4), true)?
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow), 4)
        // Over 0008 while not selected
        key_press(ctx, imgui.ImGuiMod_Shift | key(.Space))
        im_check_eq(ctx, selection.size, 5)?
        im_check_eq(ctx, example_selection_contains(selection, 4), true)?
        im_check_eq(ctx, example_selection_contains(selection, 8), true)?

        // Basic test for keyboard open/close
        if is_treenode_test {
            item_click(ctx, "Object 0001")
            item_close(ctx, "Object 0001")
            key_press(ctx, key(.RightArrow))
            im_check(ctx, item_is_opened(ctx, "Object 0001") == true)?
            key_press(ctx, key(.LeftArrow))
            im_check(ctx, item_is_opened(ctx, "Object 0001") == false)?
        }

        // Test Home/End
        key_press(ctx, key(.Home))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0000"))?
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 0), true)?
        key_press(ctx, key(.End))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0099"))?
        im_check_eq(ctx, selection.size, 1)?
        // Would break if clipped by viewport
        im_check_eq(ctx, example_selection_contains(selection, 99), true)?
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0000"))?
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 99), true)?
        key_press(ctx, key(.Home))
        im_check_eq(ctx, selection.size, 1)?
        // FIXME: A Home/End/PageUp/PageDown leading to same target doesn't trigger JustMovedTo, may be reasonable.
        im_check_eq(ctx, example_selection_contains(selection, 99), true)?
        key_press(ctx, key(.Space))
        im_check_eq(ctx, selection.size, 1)?
        im_check_eq(ctx, example_selection_contains(selection, 0), true)?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.End))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0099"))?
        im_check_eq(ctx, selection.size, 100)?

        /*
         * Test basic navigation from clipped item (#9079)
         * This could be part of a nav_clipped_xxx test but it's trivial to add here.
         */
        vars.window_flags &= ~imgui.ImGuiWindowFlags_AlwaysAutoResize
        yield(ctx)
        window_resize(ctx, "", f32.[0.0, imgui.get_text_line_height_with_spacing(g) * 50.0])
        key_press(ctx, key(.Home))
        key_press(ctx, key(.DownArrow), 2)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0002"))?
        mouse_move_id(ctx, g.nav_id)
        /*
         * We want to scroll but ensure we don't lose focus, so let's inject a mouse wheel instead of using
         * scroll_to_bottom()
         */
        for n in 0..<10 {
            mouse_wheel_y(ctx, -1.0)
        }
        im_check(ctx, (item_info(ctx, "Object 0002").status_flags & imgui.ImGuiItemStatusFlags_Visible) == 0)?
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0003"))?
        im_check(ctx, (item_info(ctx, "Object 0003").status_flags & imgui.ImGuiItemStatusFlags_Visible) != 0)?

        /*
         * Test Page Up/Page Down navigation from clipped item (#9079)
         * vars.window_flags |= imgui.ImGuiWindowFlags_AlwaysAutoResize
         */
        window_resize(ctx, "", f32.[0.0, imgui.get_text_line_height_with_spacing(g) * 40.0])
        window_move(ctx, "", main_viewport_pos(g))
        yield(ctx)
        key_press(ctx, key(.Home))
        key_press(ctx, imgui.ImGuiMod_Shift | key(.PageDown))
        im_check(ctx, selection.size > 0)?
        // Measure roughly a page worth of contents
        page_worth :: selection.size
        // This mostly to get the value logged
        im_check_gt(ctx, page_worth, 1)?
        key_press(ctx, key(.Home))
        key_press(ctx, key(.DownArrow), 2)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Object 0002"))?
        scroll_to_bottom(ctx, "")
        yield(ctx)
        im_check(ctx, (item_info(ctx, "Object 0002").status_flags & imgui.ImGuiItemStatusFlags_Visible) == 0)?
        key_press(ctx, key(.PageDown))
        im_check(ctx, selection.size == 1)?
        im_check(
            ctx,
            example_selection_contains(selection, 2 + page_worth)
                || example_selection_contains(selection, 2 + page_worth - 1)
                || example_selection_contains(selection, 2 + page_worth + 1)
                || example_selection_contains(selection, 2 + page_worth + 2)
        )?
    }
    return .Ok
}

// [SECTION] widgets_multiselect_1_selectables

widgets_multiselect_1_selectables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        MULTISELECT_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.IMGUI_LIST_CLIPPER_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_1_selectables",
            gui_func = multiselect_gui,
            test_func = multiselect_test,
        },
        MultiSelectTestVars.{arg_variant = 0},
        free_multi_select_test_vars
    )
}

// [SECTION] widgets_multiselect_2_treenode

widgets_multiselect_2_treenode #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        MULTISELECT_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.IMGUI_LIST_CLIPPER_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_2_treenode",
            gui_func = multiselect_gui,
            test_func = multiselect_test,
        },
        MultiSelectTestVars.{arg_variant = 1},
        free_multi_select_test_vars
    )
}

// [SECTION] widgets_multiselect_3_multiple

widgets_multiselect_3_multiple #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_3_multiple",
            gui_func = widgets_multiselect_3_multiple_gui,
            test_func = widgets_multiselect_3_multiple_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_3_multiple_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)

    ITEMS_COUNT :: 10
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    for scope_n in 0..<2 {
        selection :: if scope_n == 1 { &vars.selection_1 } else { &vars.selection_0 }
        imgui.text(g, "SCOPE %\n", scope_n)
        storage : u8[64]
        imgui.push_id(g, format_into(storage, "Scope %", scope_n))
        example_selection_emit_basic_loop(g, selection, imgui.ImGuiMultiSelectFlags_None, ITEMS_COUNT, "Object %{04}")
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_multiselect_3_multiple_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection0 :: &vars.selection_0
    selection1 :: &vars.selection_1

    set_ref(ctx, "Test Window")
    imgui.selection_basic_storage_clear(selection0)
    imgui.selection_basic_storage_clear(selection1)

    item_click(ctx, "Scope 0/Object 0001")
    im_check_eq(ctx, selection0.size, 1)?
    im_check_eq(ctx, selection1.size, 0)?

    item_click(ctx, "Scope 1/Object 0002")
    im_check_eq(ctx, selection0.size, 1)?
    im_check_eq(ctx, selection1.size, 1)?

    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    im_check_eq(ctx, selection0.size, 1)?
    im_check_eq(ctx, selection1.size, 10)?

    /*
     * Check leaving a scope with keyboard directional move
     * May need to clarify how this behave depending on "leaving" source, as mouse clicks don't impact this.
     */
    item_click(ctx, "Scope 1/Object 0000")
    im_check_eq(ctx, selection0.size, 1)?
    im_check_eq(ctx, selection1.size, 1)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, selection0.size, 1)?
    im_check_eq(ctx, selection1.size, 0)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, selection0.size, 0)?
    im_check_eq(ctx, selection1.size, 1)?
    return .Ok
}

// [SECTION] widgets_multiselect_unfocused

/** Test mouse-right click on unfocused window. */
widgets_multiselect_unfocused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED && DEMO_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "widgets",
            name = "widgets_multiselect_unfocused",
            gui_func = widgets_multiselect_basic_loop_gui,
            test_func = widgets_multiselect_unfocused_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

/** The GUI function upstream repeats in several tests: one basic loop of 50 items, cleared on Escape. */
widgets_multiselect_basic_loop_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    example_selection_emit_basic_loop(g, selection, imgui.ImGuiMultiSelectFlags_ClearOnEscape, 50, "Object %{03}")
    imgui.end(g)
    return .Ok
}

widgets_multiselect_unfocused_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    item_click(ctx, "//Test Window/Object 001")
    im_check(ctx, selection.size == 1 && example_selection_contains(selection, 1))?
    window_focus(ctx, "Dear ImGui Demo")
    test_window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    test_window_rect :: imgui.window_rect(test_window)
    window_move(ctx, "Dear ImGui Demo", imgui.rect_get_tr(&test_window_rect))
    im_check(ctx, selection.size == 1 && example_selection_contains(selection, 1))?
    mouse_move(ctx, "//Test Window/Object 006", ImGuiTestOpFlags_NoFocusWindow)
    nav_window :: g.nav_window or_return im_check(ctx, false)
    im_check_str_eq(ctx, imgui.window_name(nav_window), "Dear ImGui Demo")?
    mouse_click(ctx, .Right)
    nav_window_2 :: g.nav_window or_return im_check(ctx, false)
    im_check_str_eq(ctx, imgui.window_name(nav_window_2), "Test Window")?
    im_check(ctx, selection.size == 1)?
    im_check(ctx, example_selection_contains(selection, 6) == true)?
    return .Ok
}

// [SECTION] widgets_multiselect_enter

/** Test Enter key behaviors. */
widgets_multiselect_enter #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_enter",
            gui_func = widgets_multiselect_basic_loop_gui,
            test_func = widgets_multiselect_enter_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_enter_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    set_ref(ctx, "Test Window")

    // Enter alters selection because current item is not selected
    item_click(ctx, "Object 000")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow))
    im_check_eq(ctx, selection.size, 1)?
    im_check(ctx, example_selection_contains(selection, 0) == true)?
    im_check(ctx, example_selection_contains(selection, 1) == false)?
    key_press(ctx, key(.Enter))
    im_check_eq(ctx, selection.size, 1)?
    im_check(ctx, example_selection_contains(selection, 0) == false)?
    im_check(ctx, example_selection_contains(selection, 1) == true)?

    // Enter doesn't alter selection because current item is selected
    key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
    im_check_eq(ctx, selection.size, 2)?
    im_check(ctx, example_selection_contains(selection, 1) == true)?
    im_check(ctx, example_selection_contains(selection, 2) == true)?
    key_press(ctx, key(.Enter))
    im_check_eq(ctx, selection.size, 2)?
    im_check(ctx, example_selection_contains(selection, 1) == true)?
    im_check(ctx, example_selection_contains(selection, 2) == true)?
    return .Ok
}

// [SECTION] widgets_multiselect_disjoint

/** Test interleaving collapsing_header() between selection items. */
widgets_multiselect_disjoint #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED && imgui.WIDGETS_TREE_NODE_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_disjoint",
            gui_func = widgets_multiselect_disjoint_gui,
            test_func = widgets_multiselect_disjoint_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_disjoint_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    ms_io := imgui.begin_multi_select(g, imgui.ImGuiMultiSelectFlags_ClearOnEscape, selection.size, 50)
    example_selection_apply_requests(g, selection, ms_io)
    // Upstream's for loop skips a section's items with n += 9 then continue, which adds 1
    n : i32 = 0
    loop {
        storage : u8[64]
        if (n % 10) == 0
            && imgui.collapsing_header(
                g,
                format_into(storage, "Section %{02}-> %{02}", n, n + 9),
                imgui.ImGuiTreeNodeFlags_None
            ) {
            n += 10
            continue
        }
        item_selected :: example_selection_contains(selection, n)
        imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
        _ = imgui.selectable(
            g,
            format_into(storage, "Object %{03}", n),
            item_selected,
            imgui.ImGuiSelectableFlags_None,
            f32.[0, 0]
        )
        /*
         * if imgui.is_item_toggled_selection(g) {
         *    selection.set_selected(n, !item_is_selected)
         * }
         */
        n += 1
    }
    while n < 50
    ms_io = imgui.end_multi_select(g)
    example_selection_apply_requests(g, selection, ms_io)
    imgui.end(g)
    return .Ok
}

widgets_multiselect_disjoint_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    set_ref(ctx, "Test Window")
    item_click(ctx, "Object 000")
    im_check_eq(ctx, selection.size, 1)?
    im_check(ctx, example_selection_contains(selection, 0) == true)?
    key_press(ctx, imgui.ImGuiMod_Shift | key(.UpArrow))
    im_check_eq(ctx, selection.size, 1)?
    im_check(ctx, example_selection_contains(selection, 0) == true)?
    key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
    im_check_eq(ctx, selection.size, 1)?
    im_check(ctx, example_selection_contains(selection, 0) == true)?
    key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow), 10)
    im_check_eq(ctx, selection.size, 10)?
    key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
    im_check_eq(ctx, selection.size, 11)?
    return .Ok
}

// [SECTION] widgets_multiselect_nosrc

/** Test range-select with no RangeSource. */
widgets_multiselect_nosrc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_nosrc",
            gui_func = widgets_multiselect_basic_loop_gui,
            test_func = widgets_multiselect_nosrc_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_nosrc_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    ctx.ui_context.nav_id = 0
    key_down(ctx, imgui.ImGuiMod_Shift)
    item_click(ctx, "//Test Window/Object 005")
    im_check(ctx, selection.size == 6)?
    im_check(ctx, example_selection_contains(selection, 0) == true)?
    im_check(ctx, example_selection_contains(selection, 5) == true)?
    return .Ok
}

// [SECTION] widgets_multiselect_singleselect

/** Test range-select with ImGuiMultiSelectFlags_SingleSelect flag (previously ImGuiMultiSelectFlags_NoMultiSelect). */
widgets_multiselect_singleselect #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_singleselect",
            gui_func = widgets_multiselect_singleselect_gui,
            test_func = widgets_multiselect_singleselect_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_singleselect_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    example_selection_emit_basic_loop(g, selection, imgui.ImGuiMultiSelectFlags_SingleSelect, 50, "Object %{03}")
    imgui.end(g)
    return .Ok
}

widgets_multiselect_singleselect_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0

    // Shift+Arrow move
    item_click(ctx, "//Test Window/Object 000")
    key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
    im_check(ctx, selection.size == 1)?
    im_check(ctx, example_selection_contains(selection, 0) == false)?
    im_check(ctx, example_selection_contains(selection, 1) == true)?

    // Shift+Click
    key_down(ctx, imgui.ImGuiMod_Shift)
    item_click(ctx, "//Test Window/Object 005")
    key_up(ctx, imgui.ImGuiMod_Shift)
    im_check(ctx, selection.size == 1)?
    im_check(ctx, example_selection_contains(selection, 1) == false)?
    im_check(ctx, example_selection_contains(selection, 5) == true)?

    // Ctrl+Click
    key_down(ctx, imgui.ImGuiMod_Ctrl)
    item_click(ctx, "//Test Window/Object 006")
    key_up(ctx, imgui.ImGuiMod_Ctrl)
    im_check(ctx, selection.size == 1)?
    im_check(ctx, example_selection_contains(selection, 5) == false)?
    im_check(ctx, example_selection_contains(selection, 6) == true)?

    // Ctrl+Down, Ctrl+Space
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.DownArrow))
    im_check(ctx, selection.size == 1)?
    im_check(ctx, example_selection_contains(selection, 6) == true)?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Space))
    im_check(ctx, selection.size == 1)?
    im_check(ctx, example_selection_contains(selection, 6) == false)?
    im_check(ctx, example_selection_contains(selection, 7) == true)?
    return .Ok
}

// [SECTION] widgets_multiselect_nested

/**
 * Test nested/recursive begin_multi_select().
 * FIXME: This doesn't test any behavior merely that the thing doesn't assert/crash
 */
widgets_multiselect_nested #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_nested",
            gui_func = widgets_multiselect_nested_gui,
            test_func = widgets_multiselect_nested_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_nested_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    ms_io := imgui.begin_multi_select(g, imgui.ImGuiMultiSelectFlags_None, selection.size, 50)
    example_selection_apply_requests(g, selection, ms_io)
    example_selection_emit_basic_items(g, selection, ms_io, 50, "Object %{03}")
    if imgui.button(g, "Open Popup") {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        ms_io_2 := imgui.begin_multi_select(g, imgui.ImGuiMultiSelectFlags_None, selection.size, 50)
        example_selection_apply_requests(g, selection, ms_io_2)
        example_selection_emit_basic_items(g, selection, ms_io_2, 50, "Object %{03}")
        ms_io_2 = imgui.end_multi_select(g)
        example_selection_apply_requests(g, selection, ms_io_2)
        imgui.end_popup(g)
    }
    ms_io = imgui.end_multi_select(g)
    example_selection_apply_requests(g, selection, ms_io)
    // im_check(ctx, ms_io_1.range_src_item == ImGuiSelectionUserData_Invalid)?

    imgui.end(g)
    return .Ok
}

widgets_multiselect_nested_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    item_click(ctx, "//Test Window/Open Popup")
    return .Ok
}

// [SECTION] widgets_multiselect_io_lifetime

/** Test validity of ImGuiMultiSelectIO data. */
widgets_multiselect_io_lifetime #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_io_lifetime",
            gui_func = widgets_multiselect_io_lifetime_gui,
            test_func = widgets_multiselect_io_lifetime_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_io_lifetime_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    ms_io_1 :: imgui.begin_multi_select(g, imgui.ImGuiMultiSelectFlags_None, selection.size, 50)
    if vars.test_0 {
        im_check(ctx, ms_io_range_src_item(ms_io_1) == 5)?
    }
    example_selection_emit_basic_items(g, selection, ms_io_1, 50, "Object %{03}")
    example_selection_apply_requests(g, selection, ms_io_1)
    ms_io_2 :: imgui.end_multi_select(g)
    if vars.test_0 {
        im_check(ctx, ms_io_range_src_item(ms_io_2) == 5)?
    }
    example_selection_apply_requests(g, selection, ms_io_2)
    // im_check(ctx, ms_io_1.range_src_item == ImGuiSelectionUserData_Invalid)?

    imgui.end(g)
    return .Ok
}

widgets_multiselect_io_lifetime_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[MultiSelectTestVars](ctx)
    item_click(ctx, "//Test Window/Object 005")
    vars.test_0 = true
    yield(ctx, 2)
    return .Ok
}

// [SECTION] widgets_multiselect_init_child

// Test default selection on NavInit: under #if IMGUI_BROKEN_TESTS upstream (NavInit happens once), so not ported.

// [SECTION] widgets_multiselect_checkboxes

/** widgets_multiselect_checkboxes's variables. */
MultiSelectCheckboxesVars :: struct {
    apply_begin_requests : bool,
    items_count : i32 = 20,
    mask : u64,
}

/** Test begin_multi_select() API with non-selectable checkboxes, to benefit from range-select features. */
widgets_multiselect_checkboxes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_checkboxes",
            gui_func = widgets_multiselect_checkboxes_gui,
            test_func = widgets_multiselect_checkboxes_test,
        },
        MultiSelectCheckboxesVars.{}
    )
}

/** The GUI function's ApplyRequestsToBitMask: apply multi-select requests over a mask, a bit for each item index. */
apply_requests_to_bit_mask :: fn(ms_io : ptr[mut imgui.ImGuiMultiSelectIO]?, mask : ptr[mut u64], items_count : i32) {
    io :: ms_io or_return void
    for req in io.requests {
        if req.type_ == .SetAll {
            for n in 0..<items_count {
                bit :: cast[u64](1) << cast[u64](n)
                mask^ = if req.selected { mask^ | bit } else { mask^ & ~bit }
            }
        }
        if req.type_ == .SetRange {
            for n in cast[i32](req.range_first_item)..=cast[i32](req.range_last_item) {
                bit :: cast[u64](1) << cast[u64](n)
                mask^ = if req.selected { mask^ | bit } else { mask^ & ~bit }
            }
        }
    }
}

widgets_multiselect_checkboxes_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectCheckboxesVars](ctx)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    ms_io :: imgui.begin_multi_select(
        g,
        imgui.ImGuiMultiSelectFlags_NoAutoClear
            | imgui.ImGuiMultiSelectFlags_NoAutoSelect
            | imgui.ImGuiMultiSelectFlags_ClearOnEscape,
        -1,
        -1
    )
    _ = imgui.button(g, "Header")
    // Verify that system can function without this
    if vars.apply_begin_requests {
        apply_requests_to_bit_mask(ms_io, &vars.mask, vars.items_count)
    }
    for n in 0..<vars.items_count {
        imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
        storage : u8[64]
        _ = imgui.checkbox_flags(g, format_into(storage, "Item %", n), &vars.mask, cast[u64](1) << cast[u64](n))
    }
    // Upstream applies the requests of BeginMultiSelect's io after EndMultiSelect: the same IO, updated
    _ = imgui.end_multi_select(g)
    apply_requests_to_bit_mask(ms_io, &vars.mask, vars.items_count)
    imgui.end(g)
    return .Ok
}

widgets_multiselect_checkboxes_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectCheckboxesVars](ctx)

    // Two steps under IMGUI_BROKEN_TESTS: broken if clipped
    for step in 0..<1 {
        vars.mask = 0
        vars.apply_begin_requests = step == 0

        // Clicks
        set_ref(ctx, "Test Window")
        item_click(ctx, "Item 1")
        im_check_eq(ctx, vars.mask, cast[u64](0x02))?
        item_click(ctx, "Item 1")
        im_check_eq(ctx, vars.mask, cast[u64](0))?
        item_click(ctx, "Item 1")
        item_click(ctx, "Item 2")
        im_check_eq(ctx, vars.mask, cast[u64](0x02 | 0x04))?

        // Shift+Click
        key_down(ctx, imgui.ImGuiMod_Shift)
        // Set 2-6
        item_click(ctx, "Item 6")
        im_check_eq(ctx, vars.mask, cast[u64](0x02 | 0x04 | 0x08 | 0x10 | 0x20 | 0x40))?
        // Clear 2-6
        item_click(ctx, "Item 6")
        im_check_eq(ctx, vars.mask, cast[u64](0x02))?
        // Set 2-6
        item_click(ctx, "Item 6")
        // Set 2-7
        item_click(ctx, "Item 7")
        im_check_eq(ctx, vars.mask, cast[u64](0x02 | 0x04 | 0x08 | 0x10 | 0x20 | 0x40 | 0x80))?
        key_up(ctx, imgui.ImGuiMod_Shift)

        all :: (cast[u64](1) << cast[u64](vars.items_count)) - 1
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
        im_check_eq(ctx, vars.mask, all)?
        key_press(ctx, key(.Home))
        // Skip Button
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, vars.mask, all)?
        key_press(ctx, key(.Space))
        im_check_eq(ctx, vars.mask, all ~ 0x01)?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.End))
        im_check_eq(ctx, vars.mask, cast[u64](0))?

        // Shift+Arrows
        key_press(ctx, key(.Home))
        // Skip Button
        key_press(ctx, key(.DownArrow))
        key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
        im_check_eq(ctx, vars.mask, cast[u64](0))?
        key_press(ctx, key(.Space))
        im_check_eq(ctx, vars.mask, cast[u64](0x02))?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
        im_check_eq(ctx, vars.mask, cast[u64](0x02 | 0x04))?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
        im_check_eq(ctx, vars.mask, cast[u64](0x02 | 0x04 | 0x08))?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.UpArrow))
        key_press(ctx, imgui.ImGuiMod_Shift | key(.UpArrow))
        im_check_eq(ctx, vars.mask, cast[u64](0x02 | 0x04 | 0x08))?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.UpArrow))
        im_check_eq(ctx, vars.mask, cast[u64](0x01 | 0x02 | 0x04 | 0x08))?

        // Test that pressing arrow updates RangeSrc
        key_press(ctx, key(.DownArrow), 5)
        // 0x20
        im_check_eq(ctx, imgui.get_focus_id(g), driver.get_id(ctx, "Item 5"))?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.DownArrow))
        im_check_eq(ctx, vars.mask, cast[u64](0x01 | 0x02 | 0x04 | 0x08))?

        // Test ImGuiMultiSelectFlags_ClearOnEscape
        key_press(ctx, key(.Escape))
        im_check_eq(ctx, vars.mask, cast[u64](0))?

        // Test that right-click doesn't do anything
        item_click(ctx, "Item 2", .Right)
        im_check_eq(ctx, vars.mask, cast[u64](0))?
    }
    return .Ok
}

// [SECTION] widgets_multiselect_boxselect_1

/**
 * Test box-selection + exercise Assets Browser a little.
 * This test is probably fragile because are are dealing with Assets Browser instead of duplicating it in our code.
 */
widgets_multiselect_boxselect_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        MULTISELECT_TESTS_PORTED
            && DEMO_PORTED
            && imgui_demo.DEMO_EXAMPLE_APP_ASSETS_BROWSER_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.IMGUI_LIST_CLIPPER_PORTED
            && TABLE_SECTIONS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "widgets",
            name = "widgets_multiselect_boxselect_1",
            test_func = widgets_multiselect_boxselect_1_test,
        }
    )
}

widgets_multiselect_boxselect_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    menu_check(ctx, "//Dear ImGui Demo/Examples/Assets Browser")
    set_ref(ctx, "Example: Assets Browser")
    child_window :: window_info(ctx, "Assets").window or_return im_check(ctx, false)

    ICON_SIZE : f32 : 40.0
    ICON_SPACING : f32 : 10.0

    window_size : imgui.ImVec2
    window_size.x = (16 * ICON_SIZE)
        + (17 * ICON_SPACING)
        + imgui.get_style(g).window_padding.x * 4.0
        + imgui.get_style(g).scrollbar_size
    window_size.y = 600
    window_resize(ctx, "", window_size)
    menu_click(ctx, "File/Clear items")
    menu_click(ctx, "File/Add 10000 items")

    // Zoom/unzoom
    set_ref_window(ctx, child_window)
    item_click(ctx, "$$20")
    key_down(ctx, imgui.ImGuiMod_Ctrl)
    for n in 0..<10 {
        mouse_wheel_y(ctx, -1.0)
    }
    for n in 0..<10 {
        mouse_wheel_y(ctx, 1.0)
    }
    key_up(ctx, imgui.ImGuiMod_Ctrl)
    key_press(ctx, key(.Escape))

    // Set specific option
    set_ref(ctx, "Example: Assets Browser")
    menu_action(ctx, .Open, "Options")
    item_input_value_float(ctx, "//$FOCUSED/Icon Size", ICON_SIZE)
    item_input_value_float(ctx, "//$FOCUSED/Icon Spacing", ICON_SPACING)
    item_input_value(ctx, "//$FOCUSED/Icon Hit Spacing", 2)

    set_ref_window(ctx, child_window)
    scroll_to_top(ctx, "")
    ms_storage :: imgui.get_multi_select_state(g, driver.get_id(ctx, "")) or_return im_check(ctx, false)
    im_check_eq(ctx, ms_storage.last_selection_size, 0)?
    // g.debug_log_flags |= ImGuiDebugLogFlags_OutputToTestEngine
    item_click(ctx, "$$7")
    im_check_eq(ctx, ms_storage.last_selection_size, 1)?
    key_press(ctx, key(.Escape))
    im_check_eq(ctx, ms_storage.last_selection_size, 0)?

    // Box-select part of a row, then a rectangle
    item_drag_and_drop(ctx, "$$0", "$$5")
    im_check_eq(ctx, ms_storage.last_selection_size, 6)?
    item_drag_and_drop(ctx, "$$20", "$$105")
    im_check_eq(ctx, ms_storage.last_selection_size, 6 * 6)?
    key_press(ctx, key(.Escape))

    // Box-select from void
    item_1 :: item_info(ctx, "$$1")
    item_2 :: item_info(ctx, "$$2")
    mouse_move_to_pos(ctx, (imgui.rect_get_center(&item_1.rect_full) + imgui.rect_get_center(&item_2.rect_full)) * 0.5)
    // Assume IconHitSpacing > 0s
    im_check(ctx, imgui.is_any_item_hovered(g) == false)?
    im_check_eq(ctx, ms_storage.last_selection_size, 0)?
    mouse_click(ctx, .Left)
    // Verify we are over void
    im_check_eq(ctx, ms_storage.last_selection_size, 0)?
    mouse_down(ctx, .Left)
    mouse_move(ctx, "$$22", ImGuiTestOpFlags_NoCheckHoveredId)
    mouse_up(ctx, .Left)
    im_check_eq(ctx, ms_storage.last_selection_size, 2 * 5)?

    // Verify that first selected item was turned into NavId
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "$$2"))?

    // Exercise box-select scroll (in a very basic way)
    im_check_eq(ctx, child_window.scroll.y, 0.0)?
    item_click(ctx, "$$0")
    mouse_move(ctx, "$$3")
    mouse_down(ctx, .Left)
    mouse_move(ctx, "$$5")
    im_check_eq(ctx, ms_storage.last_selection_size, 3)?
    mouse_move_to_pos(ctx, imgui.get_mouse_pos(g) + f32.[0, 1000])
    sleep_no_skip(ctx, 2.0, 0.1)
    mouse_up(ctx, .Left)
    im_check_gt(ctx, child_window.scroll.y, 0.0)?

    // Establish how many rows are visible
    scroll_to_top(ctx, "")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    item_count :: ms_storage.last_selection_size
    last_visible := -1
    left_most_idx :: 0
    right_most_idx := -1
    right_most_x2 : f32 = -3.402823466e+38
    for n in 0..<item_count {
        storage : u8[64]
        info :: item_info(ctx, format_into(storage, "$$%", n), ImGuiTestOpFlags_NoError)
        if (info.status_flags & imgui.ImGuiItemStatusFlags_Visible) == 0 {
            break
        }
        last_visible = n
        if right_most_x2 < info.rect_full.max.x {
            right_most_x2 = info.rect_full.max.x
            right_most_idx = n
        }
    }
    count_per_line :: (right_most_idx - left_most_idx) + 1
    driver.log_debug(ctx, "count: %, visible: %, per_line: %", item_count, last_visible, count_per_line)
    /*
     * count_per_line :: 16
     * log_debug(ctx, "count: %, visible: %, per_line: %", item_count, last_visible, count_per_line)
     */
    im_check_gt(ctx, count_per_line, 8)?

    /*
     * Make a box selection at the bottom + Mouse Wheeling, with varying pixel offset to stress test effect of clipping
     * on BoxSelect. #7821, #7970, #7994, #8250 are all related to Box-Selecting with various form of clipping meddling
     * in.
     */
    for off in 0..<31 {
        driver.log_debug(ctx, "With off %\n", cast[f32](off))
        // if off == 4 { capture_begin_video(ctx) }
        key_press(ctx, key(.Escape))
        im_check_eq(ctx, ms_storage.last_selection_size, 0)?
        storage : u8[64]
        // 114 is last_visible - count_per_line * 2 + 3
        mouse_move(ctx, format_into(storage, "$$%", 114), ImGuiTestOpFlags_NoScroll | ImGuiTestOpFlags_MoveToEdgeU)
        mouse_move_to_pos(ctx, imgui.get_mouse_pos(g) + f32.[0.0, cast[f32](off)])
        mouse_down(ctx, .Left)
        im_check_eq(ctx, g.active_id, driver.get_id(ctx, format_into(storage, "$$%", 114)))?
        // 118 is last_visible - count_per_line * 2 + 7
        mouse_move(ctx, format_into(storage, "$$%", 118), ImGuiTestOpFlags_NoScroll | ImGuiTestOpFlags_MoveToEdgeU)
        mouse_move_to_pos(ctx, imgui.get_mouse_pos(g) + f32.[0.0, cast[f32](off)])
        im_check_eq(ctx, ms_storage.last_selection_size, 5)?
        for n in 0..<3 {
            mouse_wheel_y(ctx, -2.0)
        }
        for n in 0..<3 {
            mouse_wheel_y(ctx, 2.0)
        }
        mouse_up(ctx, .Left)
        /*
         * if off == 4 { capture_end_video(ctx) }
         * Anything bigger means we missed some rows.
         */
        im_check_eq(ctx, ms_storage.last_selection_size, 5)?
    }

    // Dummy Deletion for coverage
    im_check_eq(ctx, ms_storage.last_selection_size, 5)?
    key_press(ctx, key(.Delete))
    im_check_eq(ctx, ms_storage.last_selection_size, 1)?

    menu_uncheck(ctx, "//Dear ImGui Demo/Examples/Assets Browser")
    return .Ok
}

// [SECTION] widgets_multiselect_boxselect_2

/** widgets_multiselect_boxselect_2's variables. */
BoxSelectTestVars :: struct {
    table_flags        : imgui.ImGuiTableFlags       = imgui.ImGuiTableFlags_ScrollY,
    multi_select_flags : imgui.ImGuiMultiSelectFlags = imgui.ImGuiMultiSelectFlags_BoxSelect1d,
    selection          : imgui.ImGuiSelectionBasicStorage,
    frozen_headers     : bool,
}

/** ~BoxSelectTestVars(): free what its selection holds. */
free_box_select_test_vars :: fn(vars : ptr[mut BoxSelectTestVars]) {
    runtime.array_free(&vars.selection.storage.data)
}

/** Test box-selection in table with decorations (#7970, #7821, #8250, #9307). */
widgets_multiselect_boxselect_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED && TABLE_SECTIONS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_boxselect_2",
            gui_func = widgets_multiselect_boxselect_2_gui,
            test_func = widgets_multiselect_boxselect_2_test,
        },
        BoxSelectTestVars.{},
        free_box_select_test_vars
    )
}

widgets_multiselect_boxselect_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[BoxSelectTestVars](ctx)
    imgui.set_next_window_size(g, f32.[400.0, 24 * imgui.get_text_line_height_with_spacing(g)], .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.checkbox_flags(g, "_BordersOuter", &vars.table_flags, imgui.ImGuiTableFlags_BordersOuter)
    imgui.same_line(g)
    _ = imgui.checkbox_flags(g, "_BordersInner", &vars.table_flags, imgui.ImGuiTableFlags_BordersInner)
    _ = imgui.checkbox_flags(g, "_BoxSelect1d", &vars.multi_select_flags, imgui.ImGuiMultiSelectFlags_BoxSelect1d)
    if imgui.begin_table(g, "table1", 1, vars.table_flags, f32.[0, 0], 0) {
        if vars.frozen_headers {
            imgui.table_setup_scroll_freeze(g, 0, 1)
            imgui.table_headers_row(g)
        }
        ms := imgui.begin_multi_select(g, vars.multi_select_flags, vars.selection.size, 1000)
        example_selection_apply_requests(g, &vars.selection, ms)
        for i in 0..<cast[i32](1000) {
            storage : u8[32]
            imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](i))
            _ = imgui.table_next_column(g)
            _ = imgui.selectable(
                g,
                format_into(storage, "Item %{03}", i),
                example_selection_contains(&vars.selection, i),
                imgui.ImGuiSelectableFlags_None,
                f32.[0, 0]
            )
        }
        ms = imgui.end_multi_select(g)
        example_selection_apply_requests(g, &vars.selection, ms)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

/** The test function's FindFirstAndLastSelected lambda. */
find_first_and_last_selected :: fn(
    selection : ptr[imgui.ImGuiSelectionBasicStorage],
    count : i32,
    p_out_first_selected : ptr[mut i32],
    p_out_last_selected : ptr[mut i32]
) {
    first_selected : i32 = -1
    last_selected : i32 = -1
    for n in 0..<count {
        if example_selection_contains(selection, n) == false {
            continue
        }
        if first_selected == -1 {
            first_selected = n
        }
        last_selected = n
    }
    p_out_first_selected^ = first_selected
    p_out_last_selected^ = last_selected
}

widgets_multiselect_boxselect_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[BoxSelectTestVars](ctx)
    table :: imgui.table_find_by_id(g, driver.get_id(ctx, "Test Window/table1")) or_return im_check(ctx, false)

    for step in 0..<4 {
        vars.multi_select_flags = imgui.ImGuiMultiSelectFlags_BoxSelect1d
        imgui.selection_basic_storage_clear(&vars.selection)
        vars.table_flags = if (step & 1) != 0 {
            vars.table_flags | imgui.ImGuiTableFlags_BordersOuter
        }
        else {
            vars.table_flags & ~imgui.ImGuiTableFlags_BordersOuter
        }
        vars.frozen_headers = (step & 2) != 0
        driver.log_info(ctx, "Step %", step)
        yield(ctx)

        set_ref_id(ctx, table.id)
        mouse_move(ctx, "Item 001")
        mouse_down(ctx, .Left)
        // set_ref(ctx, "//$FOCUSED")
        test_window :: get_window_by_ref(ctx, "//Test Window") or_return im_check(ctx, false)
        mouse_move_to_pos(ctx, imgui.get_io(g).mouse_pos + f32.[0, test_window.size.y])
        sleep_no_skip(ctx, 1.0, 0.05)
        im_check(ctx, example_selection_contains(&vars.selection, 0) == false)?
        first_selected : i32 = 0
        last_selected : i32 = 0
        find_first_and_last_selected(&vars.selection, 1000, &first_selected, &last_selected)
        im_check(ctx, vars.selection.size > 1)?
        im_check_eq(ctx, first_selected, 1)?
        im_check(ctx, last_selected > 1)?
        // Check no selection gap (#7970)
        im_check_eq(ctx, vars.selection.size, last_selected - first_selected + 1)?
        driver.log_debug(ctx, "first_selected = %, last_selected = %", first_selected, last_selected)

        /*
         * Scroll back up to unselect
         * <--- This will defacto scroll and use the equivalent of mouse wheeling while holding the button
         */
        mouse_move(ctx, "Item 003", ImGuiTestOpFlags_NoWaitWhenMoving)
        im_check_eq(ctx, vars.selection.size, 3)?
        mouse_up(ctx, .Left)
        find_first_and_last_selected(&vars.selection, 1000, &first_selected, &last_selected)
        im_check_eq(ctx, first_selected, 1)?
        im_check_eq(ctx, last_selected, 3)?

        vars.multi_select_flags |= imgui.ImGuiMultiSelectFlags_SelectOnClickAlways
        yield(ctx)
        item_drag_and_drop(ctx, "Item 002", "Item 007")
        im_check_eq(ctx, vars.selection.size, 6)?
        /*
         * Box-select from inside
         * FIXME-TESTS FIXME-MULTISELECT: Spotted a clipping bug here if window is smallish/clipped.
         */
        item_drag_and_drop(ctx, "Item 003", "Item 006")
        im_check_eq(ctx, vars.selection.size, 4)?
        vars.multi_select_flags &= ~imgui.ImGuiMultiSelectFlags_SelectOnClickAlways
    }
    return .Ok
}

// [SECTION] widgets_multiselect_batch_requests

widgets_multiselect_batch_requests #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MULTI_SELECT_HELPERS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_batch_requests",
            test_func = widgets_multiselect_batch_requests_test,
        }
    )
}

/** io.Requests.push_back({ ImGuiSelectionRequestType_SetRange, selected, +1, first, last }). */
push_set_range_request :: fn(io : ptr[mut imgui.ImGuiMultiSelectIO], selected : bool, first : i64, last : i64) {
    runtime.array_add(
        &io.requests,
        imgui.ImGuiSelectionRequest.{
            type_ = .SetRange,
            selected = selected,
            range_direction = 1,
            range_first_item = first,
            range_last_item = last,
        }
    )
}

widgets_multiselect_batch_requests_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    selection := imgui.ImGuiSelectionBasicStorage.{}

    io := imgui.ImGuiMultiSelectIO.{}
    io.items_count = 100
    idx : i64 = 90
    loop {
        push_set_range_request(&io, true, idx, idx)
        idx -= 10
    }
    while idx >= 10
    imgui.selection_basic_storage_apply_requests(&selection, &io)
    im_check_eq(ctx, selection.size, 9)?
    runtime.array_reset(&io.requests)
    push_set_range_request(&io, false, 60, 60)
    imgui.selection_basic_storage_apply_requests(&selection, &io)
    im_check_eq(ctx, selection.size, 8)?

    runtime.array_reset(&io.requests)
    push_set_range_request(&io, true, 12, 15)
    imgui.selection_basic_storage_apply_requests(&selection, &io)
    im_check_eq(ctx, selection.size, 8 + 4)?
    runtime.array_reset(&io.requests)
    push_set_range_request(&io, false, 12, 15)
    imgui.selection_basic_storage_apply_requests(&selection, &io)
    im_check_eq(ctx, selection.size, 8)?

    // Multiple set ranges (emulates what BoxSelect can do)
    runtime.array_reset(&io.requests)
    // Need no effect
    push_set_range_request(&io, false, 12, 15)
    // Need duplicates
    push_set_range_request(&io, false, 12, 15)
    push_set_range_request(&io, true, 25, 25)
    push_set_range_request(&io, false, 40, 40)
    push_set_range_request(&io, true, 65, 65)
    imgui.selection_basic_storage_apply_requests(&selection, &io)
    im_check_eq(ctx, selection.size, 8 + 2 - 1)?

    // Upstream's destructors free these
    runtime.array_free(&io.requests)
    imgui.selection_basic_storage_clear(&selection)
    return .Ok
}

// [SECTION] widgets_multiselect_cell_width_loss

/**
 * Exercise our workaround for #8250 to call table_end_cell() in begin_multi_select(), in order to at minima try to
 * detect if calling table_end_cell() won't introduce later issues.
 */
widgets_multiselect_cell_width_loss #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        MULTISELECT_TESTS_PORTED
            && TABLE_SECTIONS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.IMGUI_LIST_CLIPPER_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_multiselect_cell_width_loss",
            gui_func = widgets_multiselect_cell_width_loss_gui,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_multiselect_cell_width_loss_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    imgui.set_next_window_size(g, f32.[400, 400])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.begin_table(
        g,
        "Table",
        2,
        imgui.ImGuiTableFlags_ScrollX
            | imgui.ImGuiTableFlags_ScrollY
            | imgui.ImGuiTableFlags_RowBg
            | imgui.ImGuiTableFlags_BordersOuter
            | imgui.ImGuiTableFlags_BordersInner,
        f32.[0, 0],
        0
    ) {
        imgui.table_setup_column(g, "Object", imgui.ImGuiTableColumnFlags_None, 0, 0)
        imgui.table_setup_column(g, "Action", imgui.ImGuiTableColumnFlags_None, 0, 0)
        imgui.table_setup_scroll_freeze(g, 0, 1)

        if imgui.table_next_column(g) {
            imgui.text_unformatted(g, "A wide item in column 1")
        }
        if imgui.table_next_column(g) {
            // <-- width of this was lost by begin_multi_select()
            imgui.text_unformatted(g, "A wide item in column 2")
        }

        ITEMS_COUNT :: 50
        selection :: &vars.selection_0
        flags :: imgui.ImGuiMultiSelectFlags_ClearOnEscape | imgui.ImGuiMultiSelectFlags_BoxSelect1d
        ms_io := imgui.begin_multi_select(g, flags, selection.size, ITEMS_COUNT)
        example_selection_apply_requests(g, selection, ms_io)

        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, ITEMS_COUNT)
        if ms_io_range_src_item(ms_io) != -1 {
            // Ensure RangeSrc item is not clipped.
            imgui.list_clipper_include_item_by_index(&clipper, cast[i32](ms_io_range_src_item(ms_io)))
        }
        loop {
            for n in clipper.display_start..<clipper.display_end {
                imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, 0)
                _ = imgui.table_next_column(g)
                item_is_selected :: example_selection_contains(selection, n)
                imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
                storage : u8[64]
                _ = imgui.selectable(
                    g,
                    format_into(storage, "Object %{05}: %", n, EXAMPLE_NAMES[cast[usize](n) % EXAMPLE_NAMES.count]),
                    item_is_selected,
                    imgui.ImGuiSelectableFlags_SpanAllColumns | imgui.ImGuiSelectableFlags_AllowOverlap,
                    f32.[0, 0]
                )
                _ = imgui.table_next_column(g)

                if !is_first_gui_frame(ctx) {
                    // <---- verify
                    im_check_ge(
                        ctx,
                        imgui.get_content_region_avail(g).x,
                        imgui.calc_text_size(g, "A wide item in column 2").x
                    )?
                }

                _ = imgui.small_button(g, "hello")
            }
        }
        while imgui.list_clipper_step(g, &clipper)
        ms_io = imgui.end_multi_select(g)
        example_selection_apply_requests(g, selection, ms_io)

        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] widgets_multiselect_cell_width_loss2

/** Test that multi-select + skipping column submissions doesn't break table auto-fit (#9341, #8250). */
widgets_multiselect_cell_width_loss2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, MULTISELECT_TESTS_PORTED && TABLE_SECTIONS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "widgets_multiselect_cell_width_loss2",
            gui_func = widgets_multiselect_cell_width_loss2_gui,
            test_func = widgets_multiselect_cell_width_loss2_test,
        }
    )
}

widgets_multiselect_cell_width_loss2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    table_flags :: imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_SizingFixedFit
        | imgui.ImGuiTableFlags_ScrollY
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }
    if imgui.begin_table(g, "table1", 2, table_flags, f32.[400, 400], 0) {
        imgui.table_setup_column(g, "Name", imgui.ImGuiTableColumnFlags_NoHeaderLabel, 0, 0)
        imgui.table_setup_column(g, "Value", imgui.ImGuiTableColumnFlags_NoHeaderLabel, 0, 0)
        imgui.table_headers_row(g)

        selection := imgui.ImGuiSelectionBasicStorage.{}
        ms_io : ptr[mut imgui.ImGuiMultiSelectIO]? = null
        if vars.bool_1 {
            ms_io = imgui.begin_multi_select(g, imgui.ImGuiMultiSelectFlags_None, selection.size, 50)
            example_selection_apply_requests(g, &selection, ms_io)
        }
        for row_n in 0..<50 {
            imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, 0)
            _ = imgui.table_next_column(g)
            imgui.text(g, "Row XXXXX")
            if row_n < 10 {
                // Only some rows submit content to the second column
                _ = imgui.table_next_column(g)
                imgui.text(g, "Value Y")
            }
        }
        if vars.bool_1 {
            ms_io = imgui.end_multi_select(g)
            example_selection_apply_requests(g, &selection, ms_io)
        }
        // Upstream's destructor frees it
        imgui.selection_basic_storage_clear(&selection)

        table :: imgui.get_current_table(g) or_return im_check(ctx, false)
        im_check(ctx, table.columns.count >= 2)?
        if table.columns.count < 2 {
            return .Ok
        }
        width_auto_0 :: table.columns[0].width_auto
        width_auto_1 :: table.columns[1].width_auto
        if width_auto_0 > 0.0 {
            im_check_eq(ctx, width_auto_0, imgui.calc_text_size(g, "Row XXXXX").x)?
        }
        if width_auto_1 > 0.0 {
            im_check_eq(ctx, width_auto_1, imgui.calc_text_size(g, "Value Y").x)?
        }

        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_multiselect_cell_width_loss2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    vars.bool_1 = false
    yield(ctx, 3)
    vars.bool_1 = true
    yield(ctx, 3)
    return .Ok
}

// [SECTION] widgets_typingselect

/** TypingSelectTestFuncs::GetItemName(). */
typing_select_get_item_name :: fn(n : i32) -> string {
    return EXAMPLE_NAMES[cast[usize](n) % EXAMPLE_NAMES.count]
}

/** The typing-select getter, over typing_select_get_item_name. */
typing_select_get_item_name_fn :: fn(user_data : rawptr, idx : i32) -> string {
    return typing_select_get_item_name(idx)
}

/** Whether a selection holds exactly one item, item_n. */
selection_is_only :: fn(selection : ptr[imgui.ImGuiSelectionBasicStorage], item_n : i32) -> bool {
    return selection.size == 1 && imgui.selection_basic_storage_contains(selection, cast[imgui.ImGuiID](item_n))
}

/** Test typing-select over a multi-select list of selectables. */
widgets_typingselect #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MULTI_SELECT_PORTED
            && imgui.WIDGETS_MULTI_SELECT_HELPERS_PORTED
            && imgui.WIDGETS_BOX_SELECT_PORTED
            && imgui.WIDGETS_TYPING_SELECT_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.IMGUI_MAIN_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_typingselect",
            gui_func = widgets_typingselect_gui,
            test_func = widgets_typingselect_test,
        },
        MultiSelectTestVars.{},
        free_multi_select_test_vars
    )
}

widgets_typingselect_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    items_count :: cast[i32](EXAMPLE_NAMES.count)
    ms_io := imgui.begin_multi_select(g, imgui.ImGuiMultiSelectFlags_None, selection.size, items_count)
    match ms_io {
        case Some(io) => imgui.selection_basic_storage_apply_requests(selection, io)
        case None => {}
    }

    request_focus_idx := -1
    if imgui.is_window_focused(g) {
        match imgui.get_typing_select_request(g, imgui.ImGuiTypingSelectFlags_AllowSingleCharMode) {
            case Some(req) => {
                nav_item :: match ms_io {
                    case Some(io) => cast[i32](io.nav_id_item)
                    case None => -1
                }
                request_focus_idx = imgui.typing_select_find_match(
                    g,
                    req,
                    items_count,
                    typing_select_get_item_name_fn,
                    null,
                    nav_item
                )
            }
            case None => {}
        }
    }

    for item_n in 0..<items_count {
        item_selected :: imgui.selection_basic_storage_contains(selection, cast[imgui.ImGuiID](item_n))
        imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](item_n))
        _ = imgui.selectable(
            g,
            typing_select_get_item_name(item_n),
            item_selected,
            imgui.ImGuiSelectableFlags_None,
            f32.[0, 0]
        )
        if item_n == request_focus_idx {
            imgui.set_keyboard_focus_here(g, -1)
        }
    }
    ms_io = imgui.end_multi_select(g)
    match ms_io {
        case Some(io) => imgui.selection_basic_storage_apply_requests(selection, io)
        case None => {}
    }
    imgui.end(g)
    return .Ok
}

widgets_typingselect_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiSelectTestVars](ctx)
    selection :: &vars.selection_0
    set_ref(ctx, "Test Window")
    item_click(ctx, typing_select_get_item_name(1)) // "Arugula"
    im_check(ctx, selection_is_only(selection, 1))?
    key_chars(ctx, "b") // Start
    // At this point, TypingSelectFindResult() was called, set_keyboard_focus_here() but we don't have our result yet.
    yield(ctx)
    // At this point, the nav request succeeded and NavId == "Bamboo Shoots" (Item 4)
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, typing_select_get_item_name(4)))?
    im_check_eq(ctx, cast[i32](g.nav_last_valid_selection_user_data), 4)?
    im_check(ctx, selection_is_only(selection, 4))? // "Bamboo Shoots"

    key_chars(ctx, "ean") // Amend
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 5))? // "Bean Sprout"

    key_chars(ctx, "s") // Disambiguation
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 6))? // "Beans"

    key_chars(ctx, "ccc") // Extraneous
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 6))? // "Beans"
    sleep_no_skip(ctx, 2.0, 0.5)

    key_chars(ctx, "c") // New request
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 15))? // "Cabbage"

    key_chars(ctx, "c") // Single-char mode
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 16))?
    for sel in cast[i32](17)..<28 {
        key_chars(ctx, "c") // Single-char mode next
        yield(ctx)
        im_check(ctx, selection_is_only(selection, sel))?
    }

    key_chars(ctx, "c") // Single-char mode wrap
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 15))?

    key_chars(ctx, "a") // Single-char mode quick exit
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 0))?

    key_chars(ctx, "a") // Single-char to full match
    key_chars(ctx, "a")
    key_chars(ctx, "b")
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 28))? // "AAAB"

    // Verify that first single-char skips current item
    item_click(ctx, typing_select_get_item_name(1)) // "Arugula"
    key_chars(ctx, "a")
    yield(ctx)
    im_check(ctx, selection_is_only(selection, 2))?
    return .Ok
}

// [SECTION] widgets_selectable_span_all_columns

/** Test selectable() with ImGuiSelectableFlags_SpanAllColumns inside columns(). */
widgets_selectable_span_all_columns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.TABLES_LEGACY_COLUMNS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_selectable_span_all_columns",
            gui_func = widgets_selectable_span_all_columns_gui,
            test_func = widgets_selectable_span_all_columns_test,
        }
    )
}

widgets_selectable_span_all_columns_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    imgui.push_style_var(g, .FramePadding, f32.[0, 0])
    imgui.columns(g, 3)
    _ = imgui.button(g, "C1")
    imgui.next_column(g)
    selected :: imgui.selectable_bool_ptr(
        g,
        "Selectable",
        &vars.bool_1,
        imgui.ImGuiSelectableFlags_SpanAllColumns,
        f32.[0, 0]
    )
    test_generic_item_status_query_set(g, &vars.status, selected)
    imgui.next_column(g)
    _ = imgui.button(g, "C3")
    imgui.columns(g, 1)
    imgui.pop_style_var(g)

    imgui.end(g)
    return .Ok
}

widgets_selectable_span_all_columns_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    mouse_move(ctx, "C1", ImGuiTestOpFlags_NoCheckHoveredId) // Button itself won't be hovered, Selectable will!
    im_check(ctx, vars.status.hovered == 1)?
    mouse_move(ctx, "C3", ImGuiTestOpFlags_NoCheckHoveredId) // Button itself won't be hovered, Selectable will!
    im_check(ctx, vars.status.hovered == 1)?
    return .Ok
}

// [SECTION] widgets_selectable_span_all_table

/** Test ImGuiSelectableFlags_SpanAllColumns flag when used in a table. */
widgets_selectable_span_all_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.TABLES_MAIN_PORTED
            && imgui.TABLES_ACCESSORS_PORTED
            && imgui.TABLES_ROWS_PORTED
            && imgui.TABLES_COLUMN_CHANGES_PORTED
            && imgui.TABLES_COLUMN_WIDTHS_PORTED
            && imgui.TABLES_DRAWING_PORTED
            && imgui.TABLES_SORTING_PORTED
            && imgui.TABLES_HEADERS_PORTED
            && imgui.TABLES_CONTEXT_MENU_PORTED
            && imgui.TABLES_SETTINGS_PORTED
            && imgui.TABLES_GARBAGE_COLLECTION_PORTED
            && imgui.IMGUI_DRAG_AND_DROP_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_selectable_span_all_table",
            gui_func = widgets_selectable_span_all_table_gui,
            test_func = widgets_selectable_span_all_table_test,
        }
    )
}

widgets_selectable_span_all_table_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    column_count :: 3
    _ = imgui.begin_table(
        g,
        "table",
        column_count,
        imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_Reorderable,
        f32.[0, 0],
        0.0
    )
    for i in 0..<column_count {
        storage : u8[64]
        imgui.table_setup_column(g, format_into(storage, "%", i + 1), imgui.ImGuiTableColumnFlags_None, 0.0, 0)
    }

    imgui.table_headers_row(g)
    imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, 0.0)

    imgui.push_style_var(g, .FramePadding, f32.[0, 0])
    _ = imgui.table_set_column_index(g, 0)
    _ = imgui.button(g, "C1")
    _ = imgui.table_set_column_index(g, 1)
    selected :: imgui.selectable_bool_ptr(
        g,
        "Selectable",
        &vars.bool_1,
        imgui.ImGuiSelectableFlags_SpanAllColumns,
        f32.[0, 0]
    )
    test_generic_item_status_query_set(g, &vars.status, selected)
    _ = imgui.table_set_column_index(g, 2)
    _ = imgui.button(g, "C3")
    imgui.pop_style_var(g)

    imgui.end_table(g)

    imgui.end(g)
    return .Ok
}

widgets_selectable_span_all_table_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table")) or_return im_check(ctx, false)

    for i in 0..<2 {
        mouse_move(ctx, "table/C1", ImGuiTestOpFlags_NoCheckHoveredId) // Button itself won't be hovered, Selectable will!
        im_check(ctx, vars.status.hovered == 1)?
        mouse_move(ctx, "table/C3", ImGuiTestOpFlags_NoCheckHoveredId) // Button itself won't be hovered, Selectable will!
        im_check(ctx, vars.status.hovered == 1)?

        // Reorder columns and test again
        item_drag_and_drop_id(ctx, table_get_header_id(ctx, table, "1"), table_get_header_id(ctx, table, "2"))
    }
    return .Ok
}

// [SECTION] widgets_selectable_input

/** Test the SelectableInput() snippet from #2718. */
widgets_selectable_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_selectable_input",
            gui_func = widgets_selectable_input_gui,
            test_func = widgets_selectable_input_test,
        }
    )
}

widgets_selectable_input_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = selectable_input(g, "obj1", false, imgui.ImGuiSelectableFlags_None, vars.str_1[..])
    imgui.end(g)
    return .Ok
}

widgets_selectable_input_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    item_double_click(ctx, "obj1")
    yield(ctx)
    key_chars(ctx, "Hello!")
    key_press(ctx, key(.Enter))
    im_check_str_eq(ctx, c_string(vars.str_1[..]), "Hello!")?
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "obj1"))?
    return .Ok
}

// [SECTION] widgets_slider_ranges

/** One data type's slider values in widgets_slider_ranges. */
SliderRangeValue :: struct {
    cur          : imgui.ImGuiDataTypeStorage,
    min          : imgui.ImGuiDataTypeStorage,
    max          : imgui.ImGuiDataTypeStorage,
    result_flags : i32,
}

/** widgets_slider_ranges's variables. */
SliderRangeVars :: struct {
    values : SliderRangeValue[imgui.ImGuiDataType_COUNT],
}

SLIDER_RANGE_OUT_OF_RANGE_FLAG :: 1
SLIDER_RANGE_MID_OF_RANGE_FLAG :: 2

/** The data types the slider tests go through: the numbers, not Bool or String. */
is_slider_test_data_type :: fn(data_type : imgui.ImGuiDataType) -> bool {
    return data_type != .Bool && data_type != .String
}

/** A slider's label in widgets_slider_ranges: its type's name, then + or - for an inverted range. */
slider_range_label :: fn(storage : mut u8[], info : ptr[imgui.ImGuiDataTypeInfo], invert_range : bool) -> string {
    return format_into(storage, "%1%2", info.name, if invert_range { "-" } else { "+" })
}

/** Test sliders with inverted ranges. */
widgets_slider_ranges #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_slider_ranges",
            gui_func = widgets_slider_ranges_gui,
            test_func = widgets_slider_ranges_test,
        },
        SliderRangeVars.{}
    )
}

widgets_slider_ranges_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[SliderRangeVars](ctx)

    // Submit sliders for each data type, with and without inverted range
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    for n in 0..<imgui.ImGuiDataType_COUNT {
        data_type :: cast[imgui.ImGuiDataType](n)
        if !is_slider_test_data_type(data_type) {
            continue
        }
        data_type_info :: imgui.data_type_get_info(data_type)
        for invert_range in 0..<2 {
            v :: &vars.values[n]
            get_slider_test_ranges(data_type, &v.min, &v.max)
            storage : u8[64]
            label :: slider_range_label(storage, &data_type_info, invert_range == 1)
            if invert_range == 1 {
                _ = imgui.slider_scalar(g, label, data_type, &v.cur, &v.max, &v.min, "", imgui.ImGuiSliderFlags_None)
            }
            else {
                _ = imgui.slider_scalar(g, label, data_type, &v.cur, &v.min, &v.max, "", imgui.ImGuiSliderFlags_None)
            }

            v.result_flags = 0
            if imgui.data_type_compare(data_type, &v.cur, &v.min) < 0
                || imgui.data_type_compare(data_type, &v.cur, &v.max) > 0 {
                v.result_flags |= SLIDER_RANGE_OUT_OF_RANGE_FLAG
            }
            if imgui.data_type_compare(data_type, &v.cur, &v.min) > 0
                && imgui.data_type_compare(data_type, &v.cur, &v.max) < 0 {
                v.result_flags |= SLIDER_RANGE_MID_OF_RANGE_FLAG
            }
            imgui.same_line(g)
            imgui.text(g, "R:%", v.result_flags) // Doesn't make sense to display if not reset
        }
    }
    imgui.end(g)
    return .Ok
}

widgets_slider_ranges_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[SliderRangeVars](ctx)

    set_ref(ctx, "Test Window")
    for n in 0..<imgui.ImGuiDataType_COUNT {
        data_type :: cast[imgui.ImGuiDataType](n)
        if !is_slider_test_data_type(data_type) {
            continue
        }
        for invert_range in 0..<2 {
            v :: &vars.values[n]
            v_left := if invert_range == 1 { v.max } else { v.min }
            v_right := if invert_range == 1 { v.min } else { v.max }

            data_type_info :: imgui.data_type_get_info(data_type)
            storage : u8[64]
            label :: slider_range_label(storage, &data_type_info, invert_range == 1)

            for side in 0..<2 {
                // Click on center
                mouse_move(ctx, label)
                mouse_down(ctx)
                im_check(ctx, (v.result_flags & SLIDER_RANGE_OUT_OF_RANGE_FLAG) == 0)? // Widget value does not fall out of range
                im_check(ctx, (v.result_flags & SLIDER_RANGE_MID_OF_RANGE_FLAG) != 0)? // Widget value is between min and max

                // Drag to left/right edge
                mouse_move(
                    ctx,
                    label,
                    if side == 1 { ImGuiTestOpFlags_MoveToEdgeR } else { ImGuiTestOpFlags_MoveToEdgeL }
                )
                mouse_up(ctx)

                // Print values and compare
                buf0 : u8[32]
                buf1 : u8[32]
                buf2 : u8[32]
                len0 :: imgui.data_type_format_string(buf0[..], data_type, &v.cur, data_type_info.print_fmt)
                len1 :: imgui.data_type_format_string(buf1[..], data_type, &v.min, data_type_info.print_fmt)
                len2 :: imgui.data_type_format_string(buf2[..], data_type, &v.max, data_type_info.print_fmt)
                driver.log_info(
                    ctx,
                    "## DataType: %, Inverted: %, cur = %, min = %, max = %",
                    data_type_info.name,
                    invert_range,
                    string_of_bytes(buf0[0..<min(cast[usize](max(len0, 0)), buf0.count)]),
                    string_of_bytes(buf1[0..<min(cast[usize](max(len1, 0)), buf1.count)]),
                    string_of_bytes(buf2[0..<min(cast[usize](max(len2, 0)), buf2.count)])
                )
                im_check(ctx, (v.result_flags & SLIDER_RANGE_OUT_OF_RANGE_FLAG) == 0)? // Widget value does not fall out of range
                im_check(ctx, (v.result_flags & SLIDER_RANGE_MID_OF_RANGE_FLAG) == 0)? // Widget value is not between min and max
                if side == 0 {
                    im_check(ctx, imgui.data_type_compare(data_type, &v.cur, &v_left) == 0)?
                }
                else {
                    im_check(ctx, imgui.data_type_compare(data_type, &v.cur, &v_right) == 0)?
                }
            }
        }
    }

    /*
     * Test case where slider knob position calculation would snap to either end of the widget in some cases. Upstream
     * has it under #if 0 (it breaks linking with GCC Release mode): not ported.
     */
    return .Ok
}

// [SECTION] widgets_slider_logarithmic

/** Test logarithmic slider. */
widgets_slider_logarithmic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_slider_logarithmic",
            gui_func = widgets_slider_logarithmic_gui,
            test_func = widgets_slider_logarithmic_test,
        }
    )
}

widgets_slider_logarithmic_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.set_next_item_width(g, 400)
    imgui.push_style_var_float(g, .GrabMinSize, 20.0)
    _ = imgui.slider_float(g, "slider", &vars.float_1, -10.0, 10.0, "%{.2}", imgui.ImGuiSliderFlags_Logarithmic)
    imgui.pop_style_var(g)
    imgui.text(g, "%{.4}", vars.float_1)
    imgui.end(g)
    return .Ok
}

widgets_slider_logarithmic_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    item_click(ctx, "slider", .Left)
    yield(ctx)
    im_check_eq(ctx, vars.float_1, 0.0)?

    item_click(ctx, "slider", .Left, ImGuiTestOpFlags_MoveToEdgeR)
    yield(ctx)
    im_check_eq(ctx, vars.float_1, 10.0)?

    item_click(ctx, "slider", .Left, ImGuiTestOpFlags_MoveToEdgeL)
    yield(ctx)
    im_check_eq(ctx, vars.float_1, -10.0)?

    // Drag a bit
    item_click(ctx, "slider", .Left)
    x_offset :: f32.[50.0, 100.0, 150.0, 190.0]
    slider_v :: f32.[0.06, 0.35, 2.11, 8.97]
    for sign in f32.[-1.0, 1.0] {
        for i in 0..<x_offset.count {
            item_drag_with_delta(ctx, "slider", f32.[sign * x_offset[i], 0.0])
            // FIXME-TESTS: Exact values actually depends on GrabSize, hence the push_style_var() above.
            im_check_gt(ctx, vars.float_1, sign * slider_v[i] - (slider_v[i] * 0.20))?
            im_check_lt(ctx, vars.float_1, sign * slider_v[i] + (slider_v[i] * 0.20))?
        }
    }
    return .Ok
}

// [SECTION] widgets_slider_nav

/** Test slider navigation path using keyboard. */
widgets_slider_nav #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED && imgui.WIDGETS_DATA_TYPE_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_slider_nav",
            gui_func = widgets_slider_nav_gui,
            test_func = widgets_slider_nav_test,
        }
    )
}

widgets_slider_nav_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.slider_float(g, "Slider 1", &vars.float_1, -100.0, 100.0, "%{.2}", imgui.ImGuiSliderFlags_None)
    _ = imgui.slider_int(g, "Slider 2", &vars.int_1, 0, 100, "%", imgui.ImGuiSliderFlags_None)
    imgui.end(g)
    return .Ok
}

widgets_slider_nav_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")

    item_nav_activate(ctx, "Slider 1")
    im_check_eq(ctx, vars.float_1, 0.0)?
    im_check_eq(ctx, vars.int_1, 0)?
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Slider 1"))?

    /*
     * FIXME-TESTS: the step/slow value are technically not exposed and bounds to change. Perhaps this test should only
     * compare the respective magnitude of changes.
     */
    slider_float_step : f32 : 2.0
    slider_float_step_slow : f32 : 0.2
    slider_float_value :: vars.float_1
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, vars.float_1, slider_float_value - slider_float_step)?
    key_down(ctx, imgui.ImGuiMod_Ctrl)
    key_press(ctx, key(.RightArrow))
    key_up(ctx, imgui.ImGuiMod_Ctrl)
    im_check_eq(ctx, vars.float_1, slider_float_value - slider_float_step + slider_float_step_slow)?

    key_press(ctx, key(.DownArrow))
    key_press(ctx, key(.Space))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Slider 2"))?

    slider_int_step : i32 : 1
    slider_int_step_slow : i32 : 1
    slider_int_value :: vars.int_1
    key_press(ctx, key(.RightArrow))
    // Upstream compares the int with slider_float_value + slider_int_step, as floats
    im_check_eq(ctx, cast[f32](vars.int_1), slider_float_value + cast[f32](slider_int_step))?
    key_down(ctx, imgui.ImGuiMod_Ctrl)
    key_press(ctx, key(.LeftArrow))
    key_up(ctx, imgui.ImGuiMod_Ctrl)
    im_check_eq(ctx, vars.int_1, slider_int_value + slider_int_step - slider_int_step_slow)?

    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Slider 1"))?
    return .Ok
}

// [SECTION] widgets_slider_format

/** Test whether numbers after format specifier do not influence widget value. */
widgets_slider_format #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_slider_format",
            gui_func = widgets_slider_format_gui,
            test_func = widgets_slider_format_test,
        }
    )
}

widgets_slider_format_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.slider_int(g, "Int", &vars.int_1, 10, 100, "22%00", imgui.ImGuiSliderFlags_None)
    // Upstream's "22%'d" groups thousands, which Hemera's formats have no option for; the digits before stay
    _ = imgui.slider_int(g, "Int2", &vars.int_2, 10, 100, "22%", imgui.ImGuiSliderFlags_None)
    _ = imgui.slider_float(g, "Float", &vars.float_1, 10.0, 100.0, "22%{.0}00", imgui.ImGuiSliderFlags_None)
    imgui.end(g)
    return .Ok
}

widgets_slider_format_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    item_click(ctx, "Int", .Left, ImGuiTestOpFlags_MoveToEdgeR)
    im_check_eq(ctx, vars.int_1, 100)?
    item_click(ctx, "Int2", .Left, ImGuiTestOpFlags_MoveToEdgeR)
    im_check_eq(ctx, vars.int_2, 100)?
    item_click(ctx, "Float", .Left, ImGuiTestOpFlags_MoveToEdgeR)
    im_check_eq(ctx, vars.float_1, 100.0)?
    return .Ok
}

// [SECTION] widgets_popup_positioning

/** widgets_popup_positioning's variables. */
TooltipPosVars :: struct {
    size : imgui.ImVec2 = f32.[50, 50],
}

/** One case of widgets_popup_positioning. */
TooltipPosTestCase :: struct {
    /** Window position */
    pos : imgui.ImVec2,
    /** Window position pivot */
    pivot : imgui.ImVec2,
    /** Expected default tooltip location */
    dir_small : imgui.ImGuiDir,
    /** Expected location when tooltip is as wide as viewport */
    dir_big_h : imgui.ImGuiDir,
    /** Expected location when tooltip is as high as viewport */
    dir_big_v : imgui.ImGuiDir,
}

/** Test tooltip positioning in various conditions. */
widgets_popup_positioning #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.IMGUI_TOOLTIPS_PORTED && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_popup_positioning",
            gui_func = widgets_popup_positioning_gui,
            test_func = widgets_popup_positioning_test,
        },
        TooltipPosVars.{}
    )
}

/** The GUI function's popup_debug_controls: arrow keys resize the tooltip, when run as a GUI function only. */
widgets_popup_positioning_debug_controls :: fn(ctx : ptr[mut ImGuiTestContext], vars : ptr[mut TooltipPosVars]) {
    g :: ctx.ui_context
    if is_gui_func_only(ctx) {
        step :: g.io.delta_time * 500.0
        if imgui.is_key_down(g, .UpArrow) {
            vars.size.y -= step
        }
        if imgui.is_key_down(g, .DownArrow) {
            vars.size.y += step
        }
        if imgui.is_key_down(g, .LeftArrow) {
            vars.size.x -= step
        }
        if imgui.is_key_down(g, .RightArrow) {
            vars.size.x += step
        }
    }
}

widgets_popup_positioning_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TooltipPosVars](ctx)

    _ = imgui.begin(
        g,
        "Test Window",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize | imgui.ImGuiWindowFlags_NoNav
    )
    if is_gui_func_only(ctx) {
        _ = imgui.drag_float2(g, "Tooltip Size", &vars.size, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    }
    _ = imgui.button(g, "Tooltip", f32.[100, 0])
    if imgui.is_item_hovered(g) {
        _ = imgui.begin_tooltip(g)
        _ = imgui.invisible_button(g, "Space", vars.size, imgui.ImGuiButtonFlags_None)
        widgets_popup_positioning_debug_controls(ctx, vars)
        imgui.end_tooltip(g)
    }
    if imgui.button(g, "Popup", f32.[100, 0]) {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        _ = imgui.invisible_button(g, "Space", vars.size, imgui.ImGuiButtonFlags_None)
        widgets_popup_positioning_debug_controls(ctx, vars)
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

widgets_popup_positioning_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TooltipPosVars](ctx)
    viewport_pos :: get_main_monitor_work_pos(ctx)
    viewport_size :: get_main_monitor_work_size(ctx)

    // Test tooltip positioning around viewport corners
    test_cases :: TooltipPosTestCase.[
        // [0] Top-left corner
        TooltipPosTestCase.{
            pos = viewport_pos,
            pivot = f32.[0.0, 0.0],
            dir_small = .Right,
            dir_big_h = .Down,
            dir_big_v = .Right,
        },
        // [1] Top edge
        TooltipPosTestCase.{
            pos = viewport_pos + f32.[viewport_size.x * 0.5, 0.0],
            pivot = f32.[0.5, 0.0],
            dir_small = .Right,
            dir_big_h = .Down,
            dir_big_v = .Right,
        },
        // [2] Top-right corner
        TooltipPosTestCase.{
            pos = viewport_pos + f32.[viewport_size.x, 0.0],
            pivot = f32.[1.0, 0.0],
            dir_small = .Down,
            dir_big_h = .Down,
            dir_big_v = .Left,
        },
        // [3] Right edge
        TooltipPosTestCase.{
            pos = viewport_pos + f32.[viewport_size.x, viewport_size.y * 0.5],
            pivot = f32.[1.0, 0.5],
            dir_small = .Down,
            dir_big_h = .Down,
            dir_big_v = .Left,
        },
        // [4] Bottom-right corner
        TooltipPosTestCase.{
            pos = viewport_pos + viewport_size,
            pivot = f32.[1.0, 1.0],
            dir_small = .Up,
            dir_big_h = .Up,
            dir_big_v = .Left,
        },
        // [5] Bottom edge
        TooltipPosTestCase.{
            pos = viewport_pos + f32.[viewport_size.x * 0.5, viewport_size.y],
            pivot = f32.[0.5, 1.0],
            dir_small = .Right,
            dir_big_h = .Up,
            dir_big_v = .Right,
        },
        // [6] Bottom-left corner
        TooltipPosTestCase.{
            pos = viewport_pos + f32.[0.0, viewport_size.y],
            pivot = f32.[0.0, 1.0],
            dir_small = .Right,
            dir_big_h = .Up,
            dir_big_v = .Right,
        },
        // [7] Left edge
        TooltipPosTestCase.{
            pos = viewport_pos + f32.[0.0, viewport_size.y * 0.5],
            pivot = f32.[0.0, 0.5],
            dir_small = .Right,
            dir_big_h = .Down,
            dir_big_v = .Right,
        }
    ]

    set_ref(ctx, "Test Window")

    for variant in 0..<2 {
        button_name :: if variant == 1 { "Popup" } else { "Tooltip" }
        driver.log_info(ctx, "VARIANT: %", button_name)
        item_click(ctx, button_name) // Force tooltip creation so we can grab the pointer
        found_tooltip :: if variant == 1 { g.nav_window } else { get_window_by_ref(ctx, "//##Tooltip_00") }
        tooltip :: found_tooltip or_return im_check(ctx, false)

        for test_case, case_n in test_cases {
            driver.log_info(ctx, "TEST CASE %", case_n)
            vars.size = f32.[50, 50]
            window_move(ctx, "", test_case.pos, test_case.pivot)
            item_click(ctx, button_name)

            // Check default tooltip location
            im_check_eq(ctx, g.hovered_id_previous_frame, driver.get_id(ctx, button_name))?
            im_check_eq(ctx, tooltip.auto_pos_last_direction, test_case.dir_small)?

            /*
             * Check tooltip location when it is real wide and verify that location does not change once it becomes too
             * wide
             * First iteration: tooltip is just wide enough to fit within viewport
             * First iteration: tooltip is wider than viewport
             */
            for j in 0..<2 {
                vars.size = f32.[
                    (cast[f32](j) * 0.25 * viewport_size.x)
                        + (viewport_size.x - (g.style.window_padding.x + g.style.display_safe_area_padding.x) * 2),
                    50
                ]
                item_click(ctx, button_name)
                im_check(ctx, tooltip.auto_pos_last_direction == test_case.dir_big_h)?
            }

            /*
             * Check tooltip location when it is real tall and verify that location does not change once it becomes too
             * tall
             * First iteration: tooltip is just tall enough to fit within viewport
             * First iteration: tooltip is taller than viewport
             */
            for j in 0..<2 {
                vars.size = f32.[
                    50,
                    (cast[f32](j) * 0.25 * viewport_size.x)
                        + (viewport_size.y - (g.style.window_padding.y + g.style.display_safe_area_padding.y) * 2)
                ]
                item_click(ctx, button_name)
                im_check(ctx, tooltip.auto_pos_last_direction == test_case.dir_big_v)?
            }

            im_check_eq(ctx, g.hovered_id_previous_frame, driver.get_id(ctx, button_name))?
        }
    }
    return .Ok
}

// [SECTION] widgets_disabled

/** widgets_disabled's variables; Reset() is assigning WidgetsDisabledVars.{}. */
WidgetsDisabledVars :: struct {
    widgets_disabled : bool,
    activated        : bool[4],
    hovered          : bool[4],
    hovered_disabled : bool[4],
}

/** The items widgets_disabled disables, matching the order of the arrays in WidgetsDisabledVars. */
WIDGETS_DISABLED_ITEMS :: string.["Button", "DragFloat", "Selectable", "SelectableFlag"]

/** Test disabled items setting g.HoveredId and taking clicks. */
widgets_disabled #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // It focuses the demo window, which isn't ported
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_NAV_PORTED
            && DEMO_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "widgets",
            name = "widgets_disabled",
            gui_func = widgets_disabled_gui,
            test_func = widgets_disabled_test,
        },
        WidgetsDisabledVars.{}
    )
}

/** After a disabled item: note what it returned and whether it was hovered, and show it. */
widgets_disabled_query :: fn(
    ctx : ptr[mut ImGuiTestContext],
    vars : ptr[mut WidgetsDisabledVars],
    index : usize,
    ret : bool,
    name : string
) -> testing.Outcome {
    g :: ctx.ui_context
    if index >= vars.activated.count {
        return im_check(ctx, false)
    }
    vars.activated[index] = vars.activated[index] || ret
    hovered :: imgui.is_item_hovered(g)
    vars.hovered[index] = vars.hovered[index] || hovered
    hovered_disabled :: imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenDisabled)
    vars.hovered_disabled[index] = vars.hovered_disabled[index] || hovered_disabled
    if ctx.frame_count == 0 {
        im_check_eq(ctx, imgui.get_item_id(g), imgui.get_id(g, name))? // Make sure widget has an ID
    }
    imgui.same_line(g)
    imgui.text(g, "%/%", count_of(vars.hovered[index]), count_of(vars.hovered_disabled[index]))
    return .Ok
}

widgets_disabled_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WidgetsDisabledVars](ctx)
    _ = imgui.begin(
        g,
        "Test Window",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize | imgui.ImGuiWindowFlags_MenuBar
    )
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "Menu 1", true) {
            if imgui.begin_menu(g, "Menu Enabled", true) {
                _ = imgui.menu_item(g, "Item", "", false, true)
                imgui.end_menu(g)
            }
            if imgui.begin_menu(g, "Menu Disabled", false) {
                _ = imgui.menu_item(g, "Item", "", false, true)
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }

    _ = imgui.checkbox(g, "WidgetsDisabled", &vars.widgets_disabled)
    _ = imgui.selectable(g, "Enabled A", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
    index : usize = 0

    if vars.widgets_disabled {
        imgui.begin_disabled(g)
    }

    widgets_disabled_query(ctx, vars, index, imgui.button(g, "Button"), "Button")?
    index += 1

    f : f32 = 0.0
    widgets_disabled_query(
        ctx,
        vars,
        index,
        imgui.drag_float(g, "DragFloat", &f, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None),
        "DragFloat"
    )?
    index += 1

    widgets_disabled_query(
        ctx,
        vars,
        index,
        imgui.selectable(g, "Selectable", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0]),
        "Selectable"
    )?
    index += 1

    if vars.widgets_disabled {
        imgui.end_disabled(g)
    }

    selectable_flags :: if vars.widgets_disabled {
        imgui.ImGuiSelectableFlags_Disabled
    }
    else {
        imgui.ImGuiSelectableFlags_None
    }
    widgets_disabled_query(
        ctx,
        vars,
        index,
        imgui.selectable(g, "SelectableFlag", false, selectable_flags, f32.[0, 0]),
        "SelectableFlag"
    )?
    index += 1

    _ = imgui.selectable(g, "Enabled B", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])

    // Simple nested check (#4655)
    style :: imgui.get_style(g)
    alpha0 :: style.alpha
    imgui.begin_disabled(g)
    im_check_eq(ctx, alpha0 * style.disabled_alpha, style.alpha)?
    imgui.begin_disabled(g)
    im_check_eq(ctx, alpha0 * style.disabled_alpha, style.alpha)?
    imgui.end_disabled(g)
    im_check_eq(ctx, alpha0 * style.disabled_alpha, style.alpha)?
    imgui.end_disabled(g)
    im_check_eq(ctx, alpha0, style.alpha)?

    imgui.end(g)
    return .Ok
}

widgets_disabled_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WidgetsDisabledVars](ctx)

    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    set_ref(ctx, "Test Window")
    vars.widgets_disabled = true

    // Navigating over disabled menu.
    menu_action(ctx, .Hover, "Menu 1/Menu Enabled/Item")
    im_check(ctx, g.nav_window != null)?
    /*
     * IM_CHECK_EQ(ImHashStr(g.NavWindow->Name), ImHashStr("###Menu_01")); // 2023/04/26 Incorrect since
     * FindHoveredWindowAtPos() addition, since we don't necessarily focus sub-menu.
     */
    menu_action(ctx, .Hover, "Menu 1/Menu Disabled")
    nav_window :: g.nav_window or_return im_check(ctx, false)
    im_check_eq(ctx, imgui.im_hash_str(imgui.window_name(nav_window), 0), imgui.im_hash_str("###Menu_00", 0))?

    // Navigating over a disabled item.
    item_click(ctx, "Enabled A")
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Enabled A"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Enabled B"))? // Make sure we have skipped disabled items.
    key_press(ctx, key(.Escape))

    // Clicking a disabled item.
    for name, i in WIDGETS_DISABLED_ITEMS {
        mouse_move(ctx, name)
        vars^ = WidgetsDisabledVars.{}
        vars.widgets_disabled = true
        item_click(ctx, name)
        state :: vars^
        im_check(ctx, state.activated[i] == false)? // Was not clicked because button is disabled.
        im_check(ctx, state.hovered[i] == false)? // Wont report as being hovered because button is disabled.
        im_check(ctx, state.hovered_disabled[i] == true)? // IsItemHovered with ImGuiHoveredFlags_AllowWhenDisabled.
        im_check(ctx, g.hovered_id == driver.get_id(ctx, name))? // Will set HoveredId even when disabled.
    }

    // Verify that clicking on a disabled item takes focus
    for name in WIDGETS_DISABLED_ITEMS {
        window_focus(ctx, "//Dear ImGui Demo")
        item_click(ctx, name)
        im_check(ctx, g.nav_window == window)?
    }

    // Dragging a disabled item.
    window_pos :: window.pos
    for name in WIDGETS_DISABLED_ITEMS {
        mouse_move(ctx, name)
        vars^ = WidgetsDisabledVars.{}
        vars.widgets_disabled = true
        item_drag_with_delta(ctx, name, f32.[30, 0])
        im_check(ctx, window_pos == window.pos)? // Disabled items consume click events.
    }

    // Disable active ID when widget gets disabled while held.
    for name in WIDGETS_DISABLED_ITEMS {
        vars.widgets_disabled = false
        mouse_move(ctx, name)
        mouse_down(ctx)
        im_check(ctx, g.active_id == driver.get_id(ctx, name))? // Enabled item is active.
        vars.widgets_disabled = true
        yield(ctx)
        im_check(ctx, g.active_id == 0)? // Disabling item while it is active deactivates it.
        mouse_up(ctx)
    }
    return .Ok
}

// [SECTION] widgets_disabled_2

/** The names of widgets_disabled_2's buttons, BeginDisabledItemInfo's Name, by index. */
BEGIN_DISABLED_NAMES :: string.["A", "B", "C", "D", "E", "F"]

/** One button of widgets_disabled_2; its name is BEGIN_DISABLED_NAMES's at its index. */
BeginDisabledItemInfo :: struct {
    status      : ImGuiTestGenericItemStatus,
    flags_begin : imgui.ImGuiItemFlags,
    flags_end   : imgui.ImGuiItemFlags,
    alpha_begin : f32,
    alpha_end   : f32,
}

/** widgets_disabled_2's variables. */
BeginDisabledVars :: struct {
    button_info : BeginDisabledItemInfo[6],
    /** The GUI function's index, which its begin_disabled and end_disabled lambdas share. */
    index : usize,
}

/** Test begin_disabled()/end_disabled(). */
widgets_disabled_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_disabled_2",
            gui_func = widgets_disabled_2_gui,
            test_func = widgets_disabled_2_test,
        },
        BeginDisabledVars.{}
    )
}

/** The GUI function's begin_disabled lambda. */
widgets_disabled_2_begin_disabled :: fn(
    g : ptr[mut imgui.ImGuiContext],
    vars : ptr[mut BeginDisabledVars],
    disabled : bool = true
) {
    index :: vars.index
    if index < vars.button_info.count {
        button_info :: &vars.button_info[index]
        button_info.flags_begin = g.current_item_flags
        button_info.alpha_begin = g.disabled_alpha_backup
    }
    imgui.begin_disabled(g, disabled)
    flag_enabled :: (index % 2) == 0
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_NoNav, flag_enabled) // Add a random flag to try mix things up.
    vars.index += 1
}

/** The GUI function's end_disabled lambda. */
widgets_disabled_2_end_disabled :: fn(g : ptr[mut imgui.ImGuiContext], vars : ptr[mut BeginDisabledVars]) {
    vars.index -= 1
    imgui.pop_item_flag(g) // ImGuiItemFlags_NoNav
    imgui.end_disabled(g)
    index :: vars.index
    if index < vars.button_info.count {
        button_info :: &vars.button_info[index]
        button_info.flags_end = g.current_item_flags
        button_info.alpha_end = g.disabled_alpha_backup
    }
}

/** Show a button's hovered counts beside it. */
widgets_disabled_2_show :: fn(g : ptr[mut imgui.ImGuiContext], info : ptr[BeginDisabledItemInfo]) {
    imgui.same_line(g)
    imgui.text(g, "%,%", info.status.hovered, info.status.hovered_allow_disabled)
}

widgets_disabled_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[BeginDisabledVars](ctx)
    _ = imgui.begin(
        g,
        "Test Window",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize | imgui.ImGuiWindowFlags_MenuBar
    )

    vars.index = 0

    widgets_disabled_2_begin_disabled(g, vars)
    test_generic_item_status_query_inc(g, &vars.button_info[0].status, imgui.button(g, "A"))
    widgets_disabled_2_show(g, &vars.button_info[0])
    widgets_disabled_2_begin_disabled(g, vars)
    test_generic_item_status_query_inc(g, &vars.button_info[1].status, imgui.button(g, "B"))
    widgets_disabled_2_show(g, &vars.button_info[1])
    widgets_disabled_2_end_disabled(g, vars)
    widgets_disabled_2_begin_disabled(g, vars, false)
    test_generic_item_status_query_inc(g, &vars.button_info[2].status, imgui.button(g, "C"))
    widgets_disabled_2_show(g, &vars.button_info[2])
    widgets_disabled_2_end_disabled(g, vars)
    test_generic_item_status_query_inc(g, &vars.button_info[3].status, imgui.button(g, "D"))
    widgets_disabled_2_show(g, &vars.button_info[3])
    widgets_disabled_2_end_disabled(g, vars)

    widgets_disabled_2_begin_disabled(g, vars)
    ret :: imgui.button(g, "E")
    widgets_disabled_2_end_disabled(g, vars)
    test_generic_item_status_query_inc(g, &vars.button_info[4].status, ret)
    widgets_disabled_2_show(g, &vars.button_info[4])

    imgui.begin_disabled(g, false)
    test_generic_item_status_query_inc(g, &vars.button_info[5].status, imgui.button(g, "F"))
    widgets_disabled_2_show(g, &vars.button_info[5])
    imgui.end_disabled(g)
    imgui.end(g)
    return .Ok
}

widgets_disabled_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[BeginDisabledVars](ctx)
    set_ref(ctx, "Test Window")
    for i in 0..<5 {
        name :: BEGIN_DISABLED_NAMES[i]
        driver.log_debug(ctx, "Button %", name)
        test_generic_item_status_clear(&vars.button_info[i].status)
        item_click(ctx, name)
        info := vars.button_info[i]
        im_check(ctx, info.status.ret_value == 0)? // No clicks
        im_check(ctx, info.status.clicked == 0)?
        im_check_gt(ctx, info.status.hovered_allow_disabled, 0)?
        im_check(ctx, g.hovered_id == driver.get_id(ctx, name))? // HoveredId is set
        im_check(ctx, info.flags_begin == info.flags_end)? // Flags and Alpha match between Begin/End calls
        im_check(ctx, info.alpha_begin == info.alpha_end)?
        mouse_down(ctx, .Left)
        for all_i in 0..<5 {
            test_generic_item_status_clear(&vars.button_info[all_i].status)
        }
        yield(ctx)
        info = vars.button_info[i]
        im_check_eq(ctx, info.status.hovered, 0)?
        im_check_eq(ctx, info.status.hovered_allow_disabled, 1)?

        // Check that other disabled items do NOT report as Disabled
        for all_i in 0..<5 {
            if all_i != i {
                other :: vars.button_info[all_i]
                im_check_eq(ctx, other.status.hovered, 0)?
                im_check_eq(ctx, other.status.hovered_allow_disabled, 0)?
            }
        }
        mouse_up(ctx)
    }
    item_click(ctx, "E")
    im_check(ctx, vars.button_info[4].status.hovered == 0)? // Ensure we rely on last item storage, not current state
    item_click(ctx, "F")
    im_check(ctx, vars.button_info[5].status.ret_value == 1)? // begin_disabled(false) does not prevent clicks
    im_check(ctx, vars.button_info[5].status.clicked == 1)?
    return .Ok
}

// [SECTION] widgets_disabled_nested

/** Test nested functions and Alpha values. */
widgets_disabled_nested #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.IMGUI_TOOLTIPS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{category = "widgets", name = "widgets_disabled_nested", gui_func = widgets_disabled_nested_gui}
    )
}

widgets_disabled_nested_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.push_style_var_float(g, .Alpha, 1.0)
    imgui.push_style_var_float(g, .DisabledAlpha, 0.4)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    imgui.begin_disabled(g)
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    im_check_float_eq(ctx, imgui.get_style(g).alpha, 1.0 * 0.4)?

    // Tooltip has specific feature (#7640, #9180)
    _ = imgui.button(g, "Button")
    if imgui.begin_item_tooltip(g) {
        imgui.text(g, "Hello")
        im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) == 0)?
        im_check_float_eq(ctx, imgui.get_style(g).alpha, 1.0)?
        imgui.end_tooltip(g)
    }

    _ = imgui.begin(g, "Nested window call")
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    im_check_float_ne(ctx, imgui.get_style(g).alpha, 1.0)?

    imgui.end(g)
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    im_check_float_eq(ctx, imgui.get_style(g).alpha, 1.0 * 0.4)?

    _ = imgui.begin_child(g, "Nested Child", f32.[200, 200])
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    im_check_float_eq(ctx, imgui.get_style(g).alpha, 1.0 * 0.4)?

    imgui.end_child(g)
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) != 0)?
    im_check_float_eq(ctx, imgui.get_style(g).alpha, 1.0 * 0.4)?

    imgui.end_disabled(g)
    im_check(ctx, (g.current_item_flags & imgui.ImGuiItemFlags_Disabled) == 0)?
    im_check_float_eq(ctx, imgui.get_style(g).alpha, 1.0)?

    imgui.end(g)
    imgui.pop_style_var(g)
    imgui.pop_style_var(g)
    return .Ok
}

// [SECTION] widgets_disabled_shortcuts

/** Test shortcuts on disabled items. */
widgets_disabled_shortcuts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_SELECTABLE_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_disabled_shortcuts",
            gui_func = widgets_disabled_shortcuts_gui,
            test_func = widgets_disabled_shortcuts_test,
        }
    )
}

widgets_disabled_shortcuts_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    imgui.begin_disabled(g)

    // Case 1: set_next_item_shortcut() within disabled block
    imgui.text(g, "Ctrl+S")
    imgui.set_next_item_shortcut(g, imgui.ImGuiMod_Ctrl | key(.S))
    // Buttons return true when clicked (most widgets return true when edited/activated)
    if imgui.button(g, "Button") {
        vars.count += 1
    }

    // Case 2: shortcut() within disabled block
    imgui.text(g, "Ctrl+T")
    if imgui.shortcut(g, imgui.ImGuiMod_Ctrl | key(.T)) {
        vars.count += 1
    }
    imgui.end_disabled(g)

    /*
     * Case 3: set_next_item_shortcut() NOT within disabled block but with disabled item
     * this will generally be handled by the 'if (g.last_item_data.item_flags & ImGuiItemFlags_Disabled)' check in
     * item_handle_shortcut()
     */
    imgui.set_next_item_shortcut(g, imgui.ImGuiMod_Ctrl | key(.U))
    if imgui.selectable(g, "Ctrl+U", false, imgui.ImGuiSelectableFlags_Disabled, f32.[0, 0]) {
        vars.count += 1
    }

    imgui.text(g, "Counter = %", vars.count)

    imgui.end(g)
    return .Ok
}

widgets_disabled_shortcuts_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    window_focus(ctx, "")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.S))
    im_check(ctx, vars.count == 0)?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.T))
    im_check(ctx, vars.count == 0)?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.U))
    im_check(ctx, vars.count == 0)?
    return .Ok
}

// [SECTION] widgets_item_using_mouse_wheel

/** Test set_item_key_owner(ImGuiKey_MouseWheelY) preventing scrolling. */
widgets_item_using_mouse_wheel #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_item_using_mouse_wheel",
            gui_func = widgets_item_using_mouse_wheel_gui,
            test_func = widgets_item_using_mouse_wheel_test,
        }
    )
}

widgets_item_using_mouse_wheel_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[0, 100], .Always)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysVerticalScrollbar)
    _ = imgui.button(g, "You! Shall! Not! Scroll!")
    _ = imgui.set_item_key_owner(g, .MouseWheelY)
    for i in 0..<10 {
        imgui.text(g, "Line %", i + 1)
    }
    imgui.end(g)
    return .Ok
}

widgets_item_using_mouse_wheel_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    scroll_to_top(ctx, "")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    im_check(ctx, window.scroll.y == 0.0)?
    mouse_move(ctx, "You! Shall! Not! Scroll!")
    mouse_wheel_y(ctx, -10.0)
    im_check(ctx, window.scroll.y == 0.0)?
    return .Ok
}

// [SECTION] widgets_splitter

/** Test splitter(). */
widgets_splitter #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_splitter",
            gui_func = widgets_splitter_gui,
            test_func = widgets_splitter_test,
        }
    )
}

widgets_splitter_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    axis :: if vars.step == 1 { imgui.ImGuiAxis.Y } else { imgui.ImGuiAxis.X }

    imgui.set_next_window_size(g, f32.[300, 200], .Always)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    _ = splitter(g, "splitter", &vars.window_size.x, &vars.window_size.y, axis, 1)

    if imgui.begin_child(
        g,
        "Child 1",
        f32.[if axis == .X { vars.window_size.x } else { 0.0 }, if axis == .Y { vars.window_size.x } else { 0.0 }]
    ) {
        imgui.text_unformatted(g, "Child 1")
    }
    imgui.end_child(g)

    if imgui.begin_child(
        g,
        "Child 2",
        f32.[if axis == .X { vars.window_size.y } else { 0.0 }, if axis == .Y { vars.window_size.y } else { 0.0 }]
    ) {
        imgui.text_unformatted(g, "Child 1")
    }
    imgui.end_child(g)

    imgui.end(g)
    return .Ok
}

widgets_splitter_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    child1 :: window_info(ctx, "Child 1").window or_return im_check(ctx, false)
    child2 :: window_info(ctx, "Child 2").window or_return im_check(ctx, false)
    for axis in 0..<2 {
        driver.log_debug(ctx, "Axis: ImGuiAxis_%", if axis == 1 { "Y" } else { "X" })
        vars.step = cast[i32](axis)
        vars.window_size = f32.[100, 100]
        yield(ctx)
        for i in -1..<1 {
            item_drag_with_delta(ctx, "splitter", f32.[50.0 * cast[f32](i), 50.0 * cast[f32](i)])
            sizes :: if axis == 0 { child1.size.x + child2.size.x } else { child1.size.y + child2.size.y }
            im_check_eq(ctx, sizes, vars.window_size.x + vars.window_size.y)?
        }
    }
    return .Ok
}

// [SECTION] widgets_dragint_float_format

// Upstream registers it only before 1.88 (IMGUI_VERSION_NUM < 18830, the legacy float formats in DragInt): not ported.
