package imgui_test_suite

import runtime from "base:runtime"
import math from "std:math"
import testing from "std:testing"
import imgui_demo from "vendor:imgui/demo"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_perf.cpp: Copyright (c) 2018-2026 Omar Cornut,
 * MIT license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it; tests upstream registers
 * with one shared function keep it, and upstream's ctx->Test->ArgVariant is in the test's variables. A test first
 * skips itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM, IMGUI_HAS_DRAWLIST_193) keep the branch for the version the port is of, so the "_no_tex" line
 * tests, which upstream registers only before 1.93's draw lists, aren't here.
 *
 * Upstream's perf tests are its own group, run apart from the others; here they run with the suite, through the
 * driver's own perf captures (context.hsc, Performance): a capture times a few frames and logs the result, and its
 * difference from the test's perf_calc_ref, with no reference captures of other runs to compare against; the stress
 * amount is 1 unless a developer raises it (IMGUI_PERF_STRESS_AMOUNT, IMGUI_PERF_FRAMES).
 */

// [SECTION] Tests: Performances/Benchmarks

/** What every perf test needs: the window tests' sections (imgui_tests_core.hsc), and Button, which most draw. */
PERF_TESTS_PORTED :: WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED

/** What a perf test drawing into a window's draw list needs: the draw list's section. */
PERF_DRAW_TESTS_PORTED :: PERF_TESTS_PORTED && imgui.DRAW_DRAW_LIST_PORTED

/** Init state to any non-zero number as seed. */
xor_shift32 :: fn(state : ptr[mut u32]) -> u32 {
    x := state^
    x ~= x << 13
    x ~= x >> 17
    x ~= x << 5
    state^ = x
    return x
}

/** Random number inf range [low, high) */
rand_float_range :: fn(state : ptr[mut u32], range_min : f32, range_max : f32) -> f32 {
    u_bits :: 0x3f800000 | xor_shift32(state) >> 9
    u := bit_cast[f32](u_bits)
    u -= 1.0
    return range_min + (range_max - range_min) * u
}

/** PerfCaptureFunc: the test function of every test here but perf_demo_all's. */
perf_capture_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // key_down(ctx, imgui.ImGuiMod_Shift)
    perf_capture(ctx)
    // key_up(ctx, imgui.ImGuiMod_Shift)
    return .Ok
}

/**
 * The variables of a test that upstream registers with a shared function: its ctx->Test->ArgVariant, a function's
 * variant or a count.
 */
PerfVariantVars :: struct {
    arg_variant : i32,
}

/** The test's ctx->Test->ArgVariant. */
perf_arg_variant :: fn(ctx : ptr[mut ImGuiTestContext]) -> i32 {
    return get_vars[PerfVariantVars](ctx).arg_variant
}

/**
 * IM_REGISTER_TEST(e, "perf", name), with a GUI function and PerfCaptureFunc, and its ArgVariant: run it.
 *
 * @param t The #test function's state.
 * @param name The test's name.
 * @param gui_func Its GUI function.
 * @param arg_variant Its ctx->Test->ArgVariant.
 * @return As run_test's.
 */
run_perf_test :: fn(
    t : ptr[mut testing.T],
    name #escaping : string,
    gui_func : ImGuiTestFunc,
    arg_variant : i32 = 0
) -> testing.Outcome {
    return run_test_with_vars(
        t,
        ImGuiTest.{category = "perf", name = name, gui_func = gui_func, test_func = perf_capture_func},
        PerfVariantVars.{arg_variant = arg_variant}
    )
}

// [SECTION] perf_demo_all

/*
 * ## Measure the cost all demo contents
 * DemoAllFunc's variants.
 */
DEMO_ALL_FUNC_STYLE_NONE           :: 0
DEMO_ALL_FUNC_STYLE_BORDER         :: 1
DEMO_ALL_FUNC_STYLE_ROUNDED        :: 2
DEMO_ALL_FUNC_STYLE_BORDER_ROUNDED :: 3

/**
 * What a perf_demo_all test needs: the demo (DEMO_PORTED), the driver's input for opening it all, its menus, and what
 * the demo shows opened in full, its Examples and Tools menus checked: the logging buttons, the metrics window, the
 * debug log, the ID stack tool, the style editor and the about window.
 */
PERF_DEMO_ALL_TESTS_PORTED :: DEMO_PORTED
    && DRIVER_INPUT_PORTED
    && imgui.WIDGETS_MENU_PORTED
    && imgui.IMGUI_POPUPS_PORTED
    && imgui.IMGUI_LOGGING_PORTED
    && imgui.IMGUI_METRICS_PORTED
    && imgui_demo.DEMO_STYLE_EDITOR_PORTED
    && imgui_demo.DEMO_ABOUT_WINDOW_PORTED

/**
 * The display perf_demo_all gives itself: upstream's checks want one over 820 by 1020 pixels, which its perf runs have
 * in the app's window, and the driver's, DISPLAY_SIZE, isn't as tall.
 */
PERF_DEMO_ALL_DISPLAY_SIZE :: f32.[1280, 1100]

/** DemoAllFunc: the test function of the perf_demo_all tests, over the suite app's windows. */
perf_demo_all_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Upstream: the display is set as upstream's perf runs have it (PERF_DEMO_ALL_DISPLAY_SIZE)
    g.io.display_size = PERF_DEMO_ALL_DISPLAY_SIZE
    yield(ctx)

    style :: imgui.get_style(g)
    arg_variant :: perf_arg_variant(ctx)

    use_borders :: arg_variant == DEMO_ALL_FUNC_STYLE_BORDER || arg_variant == DEMO_ALL_FUNC_STYLE_BORDER_ROUNDED
    style.child_border_size = if use_borders { 2.0 } else { 0.0 }
    style.frame_border_size = if use_borders { 1.0 } else { 0.0 }
    style.window_border_size = if use_borders { 2.0 } else { 0.0 }
    style.tab_bar_border_size = if use_borders { 1.0 } else { 0.0 }

    use_rounding :: arg_variant == DEMO_ALL_FUNC_STYLE_ROUNDED || arg_variant == DEMO_ALL_FUNC_STYLE_BORDER_ROUNDED
    style.child_rounding = if use_rounding { 4.0 } else { 0.0 }
    style.frame_rounding = if use_rounding { 3.0 } else { 0.0 }
    style.tab_rounding = if use_rounding { 2.0 } else { 0.0 }
    style.scrollbar_rounding = if use_rounding { 3.0 } else { 0.0 }
    style.window_rounding = if use_rounding { 4.0 } else { 0.0 }
    style.tree_lines_rounding = if use_rounding { 4.0 } else { 0.0 }
    perf_calc_ref(ctx)

    set_ref(ctx, "Dear ImGui Demo")
    item_open_all(ctx, "")
    menu_check_all(ctx, "Examples")
    menu_check_all(ctx, "Tools")

    im_check_silent(ctx, g.io.display_size.x > 820)
    im_check_silent(ctx, g.io.display_size.y > 1020)
    if test_is_error(ctx) {
        return .Ok
    }

    // FIXME-TESTS: Provide a feature in test engine to restore/backup full layout when requested by test.
    pos :: main_viewport_pos(g) + f32.[20, 20]
    for window in g.windows {
        window.pos = pos
        window.size_full = f32.[800, 1000]
    }
    perf_capture(ctx)

    set_ref(ctx, "Dear ImGui Demo")
    item_close_all(ctx, "")
    menu_uncheck_all(ctx, "Examples")
    menu_uncheck_all(ctx, "Tools")
    return .Ok
}

/**
 * IM_REGISTER_TEST(e, "perf", name) with DemoAllFunc and its variant, over the suite app's windows: run it.
 *
 * @param t The #test function's state.
 * @param name The test's name.
 * @param arg_variant Its DEMO_ALL_FUNC_STYLE_ variant.
 * @return As run_test's.
 */
run_perf_demo_all :: fn(t : ptr[mut testing.T], name #escaping : string, arg_variant : i32) -> testing.Outcome {
    return run_test_with_vars(
        t,
        ImGuiTest.{flags = ImGuiTestFlags_ShowAppUi, category = "perf", name = name, test_func = perf_demo_all_test},
        PerfVariantVars.{arg_variant = arg_variant}
    )
}

perf_demo_all #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DEMO_ALL_TESTS_PORTED)?
    return run_perf_demo_all(t, "perf_demo_all", DEMO_ALL_FUNC_STYLE_NONE)
}

// [SECTION] perf_demo_all_border

perf_demo_all_border #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DEMO_ALL_TESTS_PORTED)?
    return run_perf_demo_all(t, "perf_demo_all_border", DEMO_ALL_FUNC_STYLE_BORDER)
}

// [SECTION] perf_demo_all_rounded

perf_demo_all_rounded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DEMO_ALL_TESTS_PORTED)?
    return run_perf_demo_all(t, "perf_demo_all_rounded", DEMO_ALL_FUNC_STYLE_ROUNDED)
}

// [SECTION] perf_demo_all_border_rounded

perf_demo_all_border_rounded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DEMO_ALL_TESTS_PORTED)?
    return run_perf_demo_all(t, "perf_demo_all_border_rounded", DEMO_ALL_FUNC_STYLE_BORDER_ROUNDED)
}

// [SECTION] perf_draw_prim_rect_stroke

/*
 * ## Measure the drawing cost of various ImDrawList primitives
 * DrawPrimFunc's variants. Upstream's DrawPrimFunc_LineAANoTex and _LineThickAANoTex are only before 1.93's draw lists
 * (IMGUI_HAS_DRAWLIST_193).
 */
DRAW_PRIM_FUNC_RECT_STROKE               :: 0
DRAW_PRIM_FUNC_RECT_STROKE_THICK         :: 1
DRAW_PRIM_FUNC_RECT_FILLED               :: 2
DRAW_PRIM_FUNC_RECT_ROUNDED_STROKE       :: 3
DRAW_PRIM_FUNC_RECT_ROUNDED_STROKE_THICK :: 4
DRAW_PRIM_FUNC_RECT_ROUNDED_FILLED       :: 5
DRAW_PRIM_FUNC_CIRCLE_STROKE             :: 6
DRAW_PRIM_FUNC_CIRCLE_STROKE_THICK       :: 7
DRAW_PRIM_FUNC_CIRCLE_FILLED             :: 8
DRAW_PRIM_FUNC_TRIANGLE_STROKE           :: 9
DRAW_PRIM_FUNC_TRIANGLE_STROKE_THICK     :: 10
DRAW_PRIM_FUNC_LONG_STROKE               :: 11
DRAW_PRIM_FUNC_LONG_STROKE_THICK         :: 12
DRAW_PRIM_FUNC_LONG_JAGGED_STROKE        :: 13
DRAW_PRIM_FUNC_LONG_JAGGED_STROKE_THICK  :: 14
DRAW_PRIM_FUNC_LINE                      :: 15
DRAW_PRIM_FUNC_LINE_AA                   :: 16
DRAW_PRIM_FUNC_LINE_THICK                :: 17
DRAW_PRIM_FUNC_LINE_THICK_AA             :: 18

/** DrawPrimFunc: the GUI function of the perf_draw_prim_ tests, drawing its variant's primitive many times. */
perf_draw_prim_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    stress_amount :: perf_stress_amount(ctx)
    loop_count :: 500 * stress_amount
    draw_list :: imgui.get_window_draw_list(g)
    segments :: 0
    _ = imgui.button(g, "##CircleFilled", f32.[120, 120])
    bounds_min :: imgui.get_item_rect_min(g)
    bounds_size :: imgui.get_item_rect_size(g)
    center :: imgui.im_trunc_vec2(bounds_min + bounds_size * 0.5)
    r :: imgui.im_trunc(min(bounds_size.x, bounds_size.y) * 0.8 * 0.5)
    rounding :: 8.0
    col :: imgui.im_col32(255, 255, 0, 255)
    // Save old flags as some of these tests manipulate them
    old_flags :: draw_list.flags
    if is_first_test_frame(ctx) {
        driver.log_debug(ctx, "Drawing % primitives...", loop_count)
    }
    match perf_arg_variant(ctx) {
        case DRAW_PRIM_FUNC_RECT_STROKE => {
            for n in 0..<loop_count {
                imgui.draw_list_add_rect(draw_list, center - f32.[r, r], center + f32.[r, r], col, 0.0, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_RECT_STROKE_THICK => {
            for n in 0..<loop_count {
                imgui.draw_list_add_rect(draw_list, center - f32.[r, r], center + f32.[r, r], col, 0.0, 4.0)
            }
        }
        case DRAW_PRIM_FUNC_RECT_FILLED => {
            for n in 0..<loop_count {
                imgui.draw_list_add_rect_filled(draw_list, center - f32.[r, r], center + f32.[r, r], col, 0.0)
            }
        }
        case DRAW_PRIM_FUNC_RECT_ROUNDED_STROKE => {
            for n in 0..<loop_count {
                imgui.draw_list_add_rect(draw_list, center - f32.[r, r], center + f32.[r, r], col, rounding, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_RECT_ROUNDED_STROKE_THICK => {
            for n in 0..<loop_count {
                imgui.draw_list_add_rect(draw_list, center - f32.[r, r], center + f32.[r, r], col, rounding, 4.0)
            }
        }
        case DRAW_PRIM_FUNC_RECT_ROUNDED_FILLED => {
            for n in 0..<loop_count {
                imgui.draw_list_add_rect_filled(draw_list, center - f32.[r, r], center + f32.[r, r], col, rounding)
            }
        }
        case DRAW_PRIM_FUNC_CIRCLE_STROKE => {
            for n in 0..<loop_count {
                imgui.draw_list_add_circle(draw_list, center, r, col, segments, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_CIRCLE_STROKE_THICK => {
            for n in 0..<loop_count {
                imgui.draw_list_add_circle(draw_list, center, r, col, segments, 4.0)
            }
        }
        case DRAW_PRIM_FUNC_CIRCLE_FILLED => {
            for n in 0..<loop_count {
                imgui.draw_list_add_circle_filled(draw_list, center, r, col, segments)
            }
        }
        case DRAW_PRIM_FUNC_TRIANGLE_STROKE => {
            for n in 0..<loop_count {
                imgui.draw_list_add_ngon(draw_list, center, r, col, 3, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_TRIANGLE_STROKE_THICK => {
            for n in 0..<loop_count {
                imgui.draw_list_add_ngon(draw_list, center, r, col, 3, 4.0)
            }
        }
        case DRAW_PRIM_FUNC_LONG_STROKE => {
            for i in 0..<stress_amount {
                imgui.draw_list_add_ngon(draw_list, center, r, col, 4000, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_LONG_STROKE_THICK => {
            for i in 0..<stress_amount {
                imgui.draw_list_add_ngon(draw_list, center, r, col, 4000, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_LONG_JAGGED_STROKE => {
            for i in 0..<stress_amount {
                for step in 0..<4000 {
                    n :: cast[f32](step)
                    imgui.draw_list_path_line_to(
                        draw_list,
                        center + f32.[r * math.sin(n * 2.51327412287), r * math.cos(n * 2.51327412287)]
                    )
                }
                imgui.draw_list_path_stroke(draw_list, col, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_LONG_JAGGED_STROKE_THICK => {
            for i in 0..<stress_amount {
                for step in 0..<4000 {
                    n :: cast[f32](step)
                    imgui.draw_list_path_line_to(
                        draw_list,
                        center + f32.[r * math.sin(n * 2.51327412287), r * math.cos(n * 2.51327412287)]
                    )
                }
                imgui.draw_list_path_stroke(draw_list, col, 4.0)
            }
        }
        case DRAW_PRIM_FUNC_LINE => {
            draw_list.flags &= ~imgui.ImDrawFlags_AALines
            for n in 0..<loop_count {
                imgui.draw_list_add_line(draw_list, center - f32.[r, r], center + f32.[r, r], col, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_LINE_AA => {
            draw_list.flags |= imgui.ImDrawFlags_AALines
            for n in 0..<loop_count {
                imgui.draw_list_add_line(draw_list, center - f32.[r, r], center + f32.[r, r], col, 1.0)
            }
        }
        case DRAW_PRIM_FUNC_LINE_THICK => {
            draw_list.flags &= ~imgui.ImDrawFlags_AALines
            for n in 0..<loop_count {
                imgui.draw_list_add_line(draw_list, center - f32.[r, r], center + f32.[r, r], col, 4.0)
            }
        }
        case DRAW_PRIM_FUNC_LINE_THICK_AA => {
            draw_list.flags |= imgui.ImDrawFlags_AALines
            for n in 0..<loop_count {
                imgui.draw_list_add_line(draw_list, center - f32.[r, r], center + f32.[r, r], col, 4.0)
            }
        }
        case _ => assert(false, "perf_draw_prim_gui: an unknown variant")
    }
    // Restore flags
    draw_list.flags = old_flags
    imgui.end(g)
    return .Ok
}

perf_draw_prim_rect_stroke #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_rect_stroke", perf_draw_prim_gui, DRAW_PRIM_FUNC_RECT_STROKE)
}

// [SECTION] perf_draw_prim_rect_stroke_thick

perf_draw_prim_rect_stroke_thick #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_rect_stroke_thick", perf_draw_prim_gui, DRAW_PRIM_FUNC_RECT_STROKE_THICK)
}

// [SECTION] perf_draw_prim_rect_filled

perf_draw_prim_rect_filled #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_rect_filled", perf_draw_prim_gui, DRAW_PRIM_FUNC_RECT_FILLED)
}

// [SECTION] perf_draw_prim_rect_rounded_stroke

perf_draw_prim_rect_rounded_stroke #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(
        t,
        "perf_draw_prim_rect_rounded_stroke",
        perf_draw_prim_gui,
        DRAW_PRIM_FUNC_RECT_ROUNDED_STROKE
    )
}

// [SECTION] perf_draw_prim_rect_rounded_stroke_thick

perf_draw_prim_rect_rounded_stroke_thick #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(
        t,
        "perf_draw_prim_rect_rounded_stroke_thick",
        perf_draw_prim_gui,
        DRAW_PRIM_FUNC_RECT_ROUNDED_STROKE_THICK
    )
}

// [SECTION] perf_draw_prim_rect_rounded_filled

perf_draw_prim_rect_rounded_filled #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(
        t,
        "perf_draw_prim_rect_rounded_filled",
        perf_draw_prim_gui,
        DRAW_PRIM_FUNC_RECT_ROUNDED_FILLED
    )
}

// [SECTION] perf_draw_prim_circle_stroke

perf_draw_prim_circle_stroke #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_circle_stroke", perf_draw_prim_gui, DRAW_PRIM_FUNC_CIRCLE_STROKE)
}

// [SECTION] perf_draw_prim_circle_stroke_thick

perf_draw_prim_circle_stroke_thick #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(
        t,
        "perf_draw_prim_circle_stroke_thick",
        perf_draw_prim_gui,
        DRAW_PRIM_FUNC_CIRCLE_STROKE_THICK
    )
}

// [SECTION] perf_draw_prim_circle_filled

perf_draw_prim_circle_filled #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_circle_filled", perf_draw_prim_gui, DRAW_PRIM_FUNC_CIRCLE_FILLED)
}

// [SECTION] perf_draw_prim_triangle_stroke

perf_draw_prim_triangle_stroke #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_triangle_stroke", perf_draw_prim_gui, DRAW_PRIM_FUNC_TRIANGLE_STROKE)
}

// [SECTION] perf_draw_prim_triangle_stroke_thick

perf_draw_prim_triangle_stroke_thick #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(
        t,
        "perf_draw_prim_triangle_stroke_thick",
        perf_draw_prim_gui,
        DRAW_PRIM_FUNC_TRIANGLE_STROKE_THICK
    )
}

// [SECTION] perf_draw_prim_long_stroke

perf_draw_prim_long_stroke #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_long_stroke", perf_draw_prim_gui, DRAW_PRIM_FUNC_LONG_STROKE)
}

// [SECTION] perf_draw_prim_long_stroke_thick

perf_draw_prim_long_stroke_thick #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_long_stroke_thick", perf_draw_prim_gui, DRAW_PRIM_FUNC_LONG_STROKE_THICK)
}

// [SECTION] perf_draw_prim_long_jagged_stroke

perf_draw_prim_long_jagged_stroke #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_long_jagged_stroke", perf_draw_prim_gui, DRAW_PRIM_FUNC_LONG_JAGGED_STROKE)
}

// [SECTION] perf_draw_prim_long_jagged_stroke_thick

perf_draw_prim_long_jagged_stroke_thick #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(
        t,
        "perf_draw_prim_long_jagged_stroke_thick",
        perf_draw_prim_gui,
        DRAW_PRIM_FUNC_LONG_JAGGED_STROKE_THICK
    )
}

// [SECTION] perf_draw_prim_line

perf_draw_prim_line #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_line", perf_draw_prim_gui, DRAW_PRIM_FUNC_LINE)
}

// [SECTION] perf_draw_prim_line_antialiased

perf_draw_prim_line_antialiased #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_line_antialiased", perf_draw_prim_gui, DRAW_PRIM_FUNC_LINE_AA)
}

// [SECTION] perf_draw_prim_line_thick

perf_draw_prim_line_thick #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_line_thick", perf_draw_prim_gui, DRAW_PRIM_FUNC_LINE_THICK)
}

// [SECTION] perf_draw_prim_line_thick_antialiased

perf_draw_prim_line_thick_antialiased #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_line_thick_antialiased", perf_draw_prim_gui, DRAW_PRIM_FUNC_LINE_THICK_AA)
}

// [SECTION] perf_draw_prim_mixed_no_draw

/** DrawPrimMixedFunc's variants. */
DRAW_PRIM_MIXED_FUNC_NO_DRAW :: 0
DRAW_PRIM_MIXED_FUNC_SHAPES :: 1
DRAW_PRIM_MIXED_FUNC_SHAPES_TRUNC :: 2

/** DrawPrimMixedFunc: the GUI function of the perf_draw_prim_mixed_ tests, drawing random shapes. */
perf_draw_prim_mixed_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 200 * perf_stress_amount(ctx)
    draw_list :: imgui.get_window_draw_list(g)
    _ = imgui.button(g, "##CircleFilled", f32.[400, 200])
    bounds_min :: imgui.get_item_rect_min(g)
    bounds_size :: imgui.get_item_rect_size(g)
    bounds_max :: bounds_min + bounds_size

    // Add some colors to see better if the test works.
    colors :: u32.[
        imgui.im_col32(255, 0, 0, 220),
        imgui.im_col32(255, 255, 0, 220),
        imgui.im_col32(0, 255, 0, 220),
        imgui.im_col32(0, 255, 255, 220),
        imgui.im_col32(0, 0, 255, 220),
        imgui.im_col32(255, 0, 255, 220),
        imgui.im_col32(255, 255, 255, 220),
        imgui.im_col32(0, 0, 0, 220)
    ]

    // Save old flags as some of these tests manipulate them
    old_flags :: draw_list.flags
    if is_first_test_frame(ctx) {
        driver.log_debug(ctx, "Drawing % primitives...", loop_count)
    }
    match perf_arg_variant(ctx) {
        case DRAW_PRIM_MIXED_FUNC_NO_DRAW => {
            // Test as base line to see how much we spend on the randoms
            rnd_state := cast[u32](1234)
            for n in 0..<loop_count {
                {
                    p0 :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    p1 :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // imgui.draw_list_add_line(draw_list, p0, p1, col, thickness, flags)
                    _ = p0
                    _ = p1
                    _ = thickness
                }
                {
                    min_x :: rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)
                    max_x :: min_x + rand_float_range(&rnd_state, 0.0, bounds_size.x)
                    y :: rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // imgui.draw_list_add_line_h(draw_list, min_x, max_x, y, col, thickness, flags)
                    _ = max_x
                    _ = y
                    _ = thickness
                }
                {
                    x :: rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)
                    min_y :: rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    max_y :: min_y + rand_float_range(&rnd_state, 0.0, bounds_size.y)
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // imgui.draw_list_add_line_v(draw_list, x, min_y, max_y, col, thickness, flags)
                    _ = x
                    _ = max_y
                    _ = thickness
                }
                {
                    p_min :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    p_max :: f32.[
                        p_min.x + rand_float_range(&rnd_state, bounds_size.x, bounds_size.x),
                        p_min.y + rand_float_range(&rnd_state, bounds_size.y, bounds_size.y)
                    ]
                    rounding :: rand_float_range(&rnd_state, 0.0, 15.0)
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // imgui.draw_list_add_rect(draw_list, p_min, p_max, col, rounding, thickness, flags)
                    _ = p_min
                    _ = p_max
                    _ = rounding
                    _ = thickness
                }
                {
                    p_min :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    p_max :: f32.[
                        p_min.x + rand_float_range(&rnd_state, bounds_size.x, bounds_size.x),
                        p_min.y + rand_float_range(&rnd_state, bounds_size.y, bounds_size.y)
                    ]
                    rounding :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, col, rounding, flags)
                    _ = p_min
                    _ = p_max
                    _ = rounding
                }
            }
        }
        case DRAW_PRIM_MIXED_FUNC_SHAPES => {
            /*
             * Test random common UI shapes.
             * This test tries to hit all specialized code paths and act as a general measure how the common functions
             * perform.
             */
            rnd_state := cast[u32](1234)
            flags :: imgui.ImDrawFlags_None

            for n in 0..<loop_count {
                col :: colors[cast[usize](n) % colors.count]
                {
                    p0 :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    p1 :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // , flags);
                    imgui.draw_list_add_line(draw_list, p0, p1, col, thickness)
                }
                {
                    min_x :: rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)
                    max_x :: min_x + rand_float_range(&rnd_state, 0.0, bounds_size.x)
                    y :: rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // , flags);
                    imgui.draw_list_add_line_h(draw_list, min_x, max_x, y, col, thickness)
                }
                {
                    x :: rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)
                    min_y :: rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    max_y :: min_y + rand_float_range(&rnd_state, 0.0, bounds_size.y)
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    // , flags);
                    imgui.draw_list_add_line_v(draw_list, x, min_y, max_y, col, thickness)
                }
                {
                    p_min :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    p_max :: f32.[
                        p_min.x + rand_float_range(&rnd_state, bounds_size.x, bounds_size.x),
                        p_min.y + rand_float_range(&rnd_state, bounds_size.y, bounds_size.y)
                    ]
                    rounding :: rand_float_range(&rnd_state, 0.0, 15.0)
                    thickness :: rand_float_range(&rnd_state, 0.0, 15.0)
                    imgui.draw_list_add_rect(draw_list, p_min, p_max, col, rounding, thickness, flags)
                }
                {
                    p_min :: f32.[
                        rand_float_range(&rnd_state, bounds_min.x, bounds_max.x),
                        rand_float_range(&rnd_state, bounds_min.y, bounds_max.y)
                    ]
                    p_max :: f32.[
                        p_min.x + rand_float_range(&rnd_state, bounds_size.x, bounds_size.x),
                        p_min.y + rand_float_range(&rnd_state, bounds_size.y, bounds_size.y)
                    ]
                    rounding :: rand_float_range(&rnd_state, 0.0, 15.0)
                    imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, col, rounding, flags)
                }
            }
        }
        case DRAW_PRIM_MIXED_FUNC_SHAPES_TRUNC => {
            /*
             * Test random common UI shapes, truncated to integer coordinates.
             * This test tries to hit the specialized codepaths that handle pixel perfect rendering (int coords).
             */
            rnd_state := cast[u32](1234)
            flags :: imgui.ImDrawFlags_None

            for n in 0..<loop_count {
                col :: colors[cast[usize](n) % colors.count]
                {
                    p0 :: f32.[
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)),
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.y, bounds_max.y))
                    ]
                    p1 :: f32.[
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)),
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.y, bounds_max.y))
                    ]
                    thickness :: imgui.im_trunc(rand_float_range(&rnd_state, 0.0, 15.0))
                    // , flags);
                    imgui.draw_list_add_line(draw_list, p0, p1, col, thickness)
                }
                {
                    min_x :: imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.x, bounds_max.x))
                    max_x :: min_x + imgui.im_trunc(rand_float_range(&rnd_state, 0.0, bounds_size.x))
                    y :: imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.y, bounds_max.y))
                    thickness :: imgui.im_trunc(rand_float_range(&rnd_state, 0.0, 15.0))
                    // , flags);
                    imgui.draw_list_add_line_h(draw_list, min_x, max_x, y, col, thickness)
                }
                {
                    x :: imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.x, bounds_max.x))
                    min_y :: imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.y, bounds_max.y))
                    max_y :: min_y + imgui.im_trunc(rand_float_range(&rnd_state, 0.0, bounds_size.y))
                    thickness :: imgui.im_trunc(rand_float_range(&rnd_state, 0.0, 15.0))
                    // , flags);
                    imgui.draw_list_add_line_v(draw_list, x, min_y, max_y, col, thickness)
                }
                {
                    p_min :: f32.[
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)),
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.y, bounds_max.y))
                    ]
                    p_max :: f32.[
                        p_min.x + imgui.im_trunc(rand_float_range(&rnd_state, bounds_size.x, bounds_size.x)),
                        p_min.y + imgui.im_trunc(rand_float_range(&rnd_state, bounds_size.y, bounds_size.y))
                    ]
                    rounding :: imgui.im_trunc(rand_float_range(&rnd_state, 0.0, 15.0))
                    thickness :: imgui.im_trunc(rand_float_range(&rnd_state, 0.0, 15.0))
                    imgui.draw_list_add_rect(draw_list, p_min, p_max, col, rounding, thickness, flags)
                }
                {
                    p_min :: f32.[
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.x, bounds_max.x)),
                        imgui.im_trunc(rand_float_range(&rnd_state, bounds_min.y, bounds_max.y))
                    ]
                    p_max :: f32.[
                        p_min.x + imgui.im_trunc(rand_float_range(&rnd_state, bounds_size.x, bounds_size.x)),
                        p_min.y + imgui.im_trunc(rand_float_range(&rnd_state, bounds_size.y, bounds_size.y))
                    ]
                    rounding :: imgui.im_trunc(rand_float_range(&rnd_state, 0.0, 15.0))
                    imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, col, rounding, flags)
                }
            }
        }
        case _ => assert(false, "perf_draw_prim_mixed_gui: an unknown variant")
    }
    // Restore flags
    draw_list.flags = old_flags
    imgui.end(g)
    return .Ok
}

perf_draw_prim_mixed_no_draw #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_mixed_no_draw", perf_draw_prim_mixed_gui, DRAW_PRIM_MIXED_FUNC_NO_DRAW)
}

// [SECTION] perf_draw_prim_mixed_shapes

perf_draw_prim_mixed_shapes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_prim_mixed_shapes", perf_draw_prim_mixed_gui, DRAW_PRIM_MIXED_FUNC_SHAPES)
}

// [SECTION] perf_draw_prim_mixed_shapes_trunc

perf_draw_prim_mixed_shapes_trunc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(
        t,
        "perf_draw_prim_mixed_shapes_trunc",
        perf_draw_prim_mixed_gui,
        DRAW_PRIM_MIXED_FUNC_SHAPES_TRUNC
    )
}

// [SECTION] perf_draw_split_1

/**
 * ## Measure the cost of ImDrawListSplitter split/merge functions
 * DrawSplittedFunc: the GUI function of the perf_draw_split_ tests, its ArgVariant the channels to split in.
 */
perf_draw_split_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    draw_list :: imgui.get_window_draw_list(g)

    split_count :: perf_arg_variant(ctx)
    loop_count := 200 * perf_stress_amount(ctx)

    _ = imgui.button(g, "##CircleFilled", f32.[200, 200])
    bounds_min :: imgui.get_item_rect_min(g)
    bounds_size :: imgui.get_item_rect_size(g)
    center :: bounds_min + bounds_size * 0.5
    r :: cast[f32](cast[i32](min(bounds_size.x, bounds_size.y) * 0.8 * 0.5))

    if ctx.frame_count == 0 {
        driver.log_debug(ctx, "% primitives over % channels", loop_count, split_count)
    }
    if split_count != 1 {
        im_check_silent(ctx, (loop_count % split_count) == 0)
        loop_count /= split_count
        imgui.draw_list_channels_split(draw_list, split_count)
        for n in 0..<loop_count {
            for ch in 0..<split_count {
                imgui.draw_list_channels_set_current(draw_list, ch)
                imgui.draw_list_add_circle_filled(draw_list, center, r, imgui.im_col32(255, 255, 0, 255), 12)
            }
        }
        imgui.draw_list_channels_merge(draw_list)
    }
    else {
        for n in 0..<loop_count {
            imgui.draw_list_add_circle_filled(draw_list, center, r, imgui.im_col32(255, 255, 0, 255), 12)
        }
    }
    if ctx.frame_count == 0 {
        driver.log_debug(ctx, "Vertices: %", draw_list.vtx_buffer.count)
    }

    imgui.end(g)
    return .Ok
}

perf_draw_split_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_split_1", perf_draw_split_gui, 1)
}

// [SECTION] perf_draw_split_10

perf_draw_split_10 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED)?
    return run_perf_test(t, "perf_draw_split_10", perf_draw_split_gui, 10)
}

// [SECTION] perf_stress_button

/** ## Measure the cost of simple Button() calls */
perf_stress_button #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_button", perf_stress_button_gui)
}

perf_stress_button_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        _ = imgui.button(g, "Hello, world")
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_button_disabled

/** ## Measure the cost of simple Button() calls + BeginDisabled()/EndDisabled() */
perf_stress_button_disabled #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_button_disabled", perf_stress_button_disabled_gui)
}

perf_stress_button_disabled_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.begin_disabled(g)
        _ = imgui.button(g, "Hello, world")
        imgui.end_disabled(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_checkbox

/** ## Measure the cost of simple Checkbox() calls */
perf_stress_checkbox #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_checkbox", perf_stress_checkbox_gui)
}

perf_stress_checkbox_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    v1 := false
    v2 := true
    for n in 0..<loop_count / 2 {
        imgui.push_id_int(g, n)
        _ = imgui.checkbox(g, "Hello, world", &v1)
        _ = imgui.checkbox(g, "Hello, world", &v2)
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_rows_1a

/** What a perf test of text in rows or legacy columns needs: text, and the legacy Columns API. */
PERF_COLUMNS_TESTS_PORTED :: PERF_TESTS_PORTED
    && imgui.WIDGETS_TEXT_PORTED
    && imgui.WIDGETS_LAYOUT_PORTED
    && imgui.TABLES_LEGACY_COLUMNS_PORTED

/** ## Measure the cost of dumb column-like setup using SameLine() */
perf_stress_rows_1a #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_COLUMNS_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_rows_1a", perf_stress_rows_1a_gui)
}

perf_stress_rows_1a_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[400, 0])
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 50 * 2 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.text_unformatted(g, "Cell 1")
        imgui.same_line(g, 100)
        imgui.text_unformatted(g, "Cell 2")
        imgui.same_line(g, 200)
        imgui.text_unformatted(g, "Cell 3")
    }
    imgui.columns(g, 1)
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_rows_1b

perf_stress_rows_1b #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_COLUMNS_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_rows_1b", perf_stress_rows_1b_gui)
}

perf_stress_rows_1b_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[400, 0])
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 50 * 2 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.text(g, "Cell 1")
        imgui.same_line(g, 100)
        imgui.text(g, "Cell 2")
        imgui.same_line(g, 200)
        imgui.text(g, "Cell 3")
    }
    imgui.columns(g, 1)
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_columns_1

/** ## Measure the cost of NextColumn(): one column set, many rows */
perf_stress_columns_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_COLUMNS_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_columns_1", perf_stress_columns_1_gui)
}

perf_stress_columns_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[400, 0])
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.columns(g, 3, "Columns", true)
    loop_count :: 50 * 2 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.text(g, "Cell 1,%", n)
        imgui.next_column(g)
        imgui.text_unformatted(g, "Cell 2")
        imgui.next_column(g)
        imgui.text_unformatted(g, "Cell 3")
        imgui.next_column(g)
    }
    imgui.columns(g, 1)
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_columns_2

/** ## Measure the cost of Columns(): many columns sets, few rows */
perf_stress_columns_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_COLUMNS_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_columns_2", perf_stress_columns_2_gui)
}

perf_stress_columns_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[400, 0])
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 50 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.push_id_int(g, n)
        imgui.columns(g, 3, "Columns", true)
        for row in 0..<2 {
            imgui.text(g, "Cell 1,%", n)
            imgui.next_column(g)
            imgui.text_unformatted(g, "Cell 2")
            imgui.next_column(g)
            imgui.text_unformatted(g, "Cell 3")
            imgui.next_column(g)
        }
        imgui.columns(g, 1)
        imgui.separator(g)
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_columns_3_selectable

/** ## Measure the cost of Columns() + Selectable() spanning all columns. */
perf_stress_columns_3_selectable #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_COLUMNS_TESTS_PORTED && imgui.WIDGETS_SELECTABLE_PORTED)?
    return run_perf_test(t, "perf_stress_columns_3_selectable", perf_stress_columns_3_selectable_gui)
}

perf_stress_columns_3_selectable_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[400, 0])
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.columns(g, 3, "Columns", true)
    loop_count :: 50 * 2 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        _ = imgui.selectable(g, "Hello", true, imgui.ImGuiSelectableFlags_SpanAllColumns)
        imgui.next_column(g)
        imgui.text_unformatted(g, "Cell 2")
        imgui.next_column(g)
        imgui.text_unformatted(g, "Cell 3")
        imgui.next_column(g)
    }
    imgui.columns(g, 1)
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_tables_basic_tables_lo_cols_lo_rows_hi

/** Shared function to test basic table performances: its variables. */
TablePerfFuncVars :: struct {
    tables_count : i32 = 1,
    rows_count : i32 = 50,
    columns_count : i32 = 3,
}

/** TablePerfFunc: the GUI function of the perf_tables_ tests. */
perf_tables_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TablePerfFuncVars](ctx)
    imgui.set_next_window_size(g, f32.[800, 800])
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    tables_count :: vars.tables_count
    columns_count :: vars.columns_count
    rows_count :: vars.rows_count
    if is_first_gui_frame(ctx) {
        driver.log_debug(ctx, "% tables x % columns x % rows", tables_count, columns_count, rows_count)
    }
    for n in 0..<tables_count {
        imgui.push_id_int(g, n)
        if imgui.begin_table(g, "table1", columns_count, imgui.ImGuiTableFlags_BordersV) {
            for row in 0..<rows_count {
                for col in 0..<columns_count {
                    _ = imgui.table_next_column(g)
                    if col == 0 {
                        imgui.text(g, "Cell 0,%", n)
                    }
                    else if col == 1 {
                        imgui.text_unformatted(g, "Cell 1")
                    }
                    else if col == 2 {
                        imgui.text_unformatted(g, "Cell 2")
                    }
                    // No output on further columns to not interfere with performances more than necessary
                }
            }
            imgui.end_table(g)
        }
        imgui.separator(g)
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

/**
 * IM_REGISTER_TEST(e, "perf", name) with TablePerfFunc and its variables: run it.
 *
 * @param t The #test function's state.
 * @param name The test's name.
 * @param vars Its variables, as its SetVarsDataType's function sets them.
 * @return As run_test's.
 */
run_perf_tables_test :: fn(
    t : ptr[mut testing.T],
    name #escaping : string,
    vars : TablePerfFuncVars
) -> testing.Outcome {
    return run_test_with_vars(
        t,
        ImGuiTest.{category = "perf", name = name, gui_func = perf_tables_gui, test_func = perf_capture_func},
        vars
    )
}

/** What a perf_tables_ test needs: the tables (imgui_tests_tables.hsc's gate). */
PERF_TABLES_TESTS_PORTED :: PERF_TESTS_PORTED && TABLE_TESTS_PORTED

/** ## Measure the cost of TableNextCell(), TableNextRow(): one table, few columns, many rows */
perf_tables_basic_tables_lo_cols_lo_rows_hi #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TABLES_TESTS_PORTED)?
    return run_perf_tables_test(
        t,
        "perf_tables_basic_tables_lo_cols_lo_rows_hi",
        TablePerfFuncVars.{tables_count = 1, columns_count = 3, rows_count = 100 * perf_stress_amount_setting()}
    )
}

// [SECTION] perf_tables_basic_tables_hi_cols_lo_rows_lo

/** ## Measure the cost of BeginTable(): many tables, few columns, few rows */
perf_tables_basic_tables_hi_cols_lo_rows_lo #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TABLES_TESTS_PORTED)?
    return run_perf_tables_test(
        t,
        "perf_tables_basic_tables_hi_cols_lo_rows_lo",
        TablePerfFuncVars.{tables_count = 30 * perf_stress_amount_setting(), columns_count = 3, rows_count = 3}
    )
}

// [SECTION] perf_tables_basic_tables_hi_cols_hi_rows_lo

/** ## Measure the cost of BeginTable(): many tables, many columns, few rows */
perf_tables_basic_tables_hi_cols_hi_rows_lo #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TABLES_TESTS_PORTED)?
    return run_perf_tables_test(
        t,
        "perf_tables_basic_tables_hi_cols_hi_rows_lo",
        TablePerfFuncVars.{tables_count = 30 * perf_stress_amount_setting(), columns_count = 32, rows_count = 3}
    )
}

// [SECTION] perf_tables_basic_tables_lo_cols_hi_rows_hi

/** ## Measure the cost of BeginTable(): one table, many columns, many rows */
perf_tables_basic_tables_lo_cols_hi_rows_hi #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TABLES_TESTS_PORTED)?
    return run_perf_tables_test(
        t,
        "perf_tables_basic_tables_lo_cols_hi_rows_hi",
        TablePerfFuncVars.{tables_count = 1, columns_count = 32, rows_count = 30 * perf_stress_amount_setting()}
    )
}

// [SECTION] perf_stress_coloredit4

/**
 * ## Measure the cost of simple ColorEdit4() calls (multi-component, group based widgets are quite heavy)
 * ColorEdit4 draws drags, a color button, and the tooltips and popups it would open.
 */
perf_stress_coloredit4 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        PERF_TESTS_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.IMGUI_TOOLTIPS_PORTED
            && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_perf_test(t, "perf_stress_coloredit4", perf_stress_coloredit4_gui)
}

perf_stress_coloredit4_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 500 * perf_stress_amount(ctx)
    col := f32.[1.0, 0.0, 0.0, 1.0]
    for n in 0..<loop_count / 2 {
        imgui.push_id_int(g, n)
        _ = imgui.color_edit4(g, "Color", &col)
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_input_text

/** ## Measure the cost of simple InputText() calls */
perf_stress_input_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_perf_test(t, "perf_stress_input_text", perf_stress_input_text_gui)
}

perf_stress_input_text_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    buf : u8[32]
    imgui.im_strncpy(buf[..], "123", buf.count)
    for n in 0..<loop_count {
        imgui.push_id_int(g, n)
        _ = imgui.input_text(g, "InputText", buf[..], imgui.ImGuiInputTextFlags_None)
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_input_text_multiline

/**
 * ## Measure the cost of simple InputTextMultiline() calls
 * (this is creating a child window for every non-clipped widget, so doesn't scale very well)
 */
perf_stress_input_text_multiline #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_perf_test(t, "perf_stress_input_text_multiline", perf_stress_input_text_multiline_gui)
}

perf_stress_input_text_multiline_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    buf : u8[32]
    imgui.im_strncpy(buf[..], "123", buf.count)
    for n in 0..<loop_count {
        imgui.push_id_int(g, n)
        _ = imgui.input_text_multiline(
            g,
            "InputText",
            buf[..],
            f32.[0, imgui.get_frame_height_with_spacing(g) * 2],
            imgui.ImGuiInputTextFlags_None
        )
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_hash

/** ## Measure the cost of our ImHashXXX functions */
perf_stress_hash #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.IMGUI_HELPERS_STRING_PORTED)?
    return run_perf_test(t, "perf_stress_hash", perf_stress_hash_gui)
}

perf_stress_hash_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.text(g, "Hashing..")
    loop_count :: 5000 * perf_stress_amount(ctx)
    buf : u8[32]
    seed := cast[imgui.ImGuiID](0)
    for n in 0..<loop_count {
        seed = imgui.im_hash_data(buf[..], seed)
        // Upstream: ImHashStr("Hash me tender", 0, seed) hashes up to the zero terminator, the whole string
        seed = imgui.im_hash_str("Hash me tender", seed)
        // Upstream: ImHashStr("Hash me true", 12, seed) hashes its 12 bytes, the whole string
        seed = imgui.im_hash_str("Hash me true", seed)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_list_box

/**
 * ## Measure the cost of simple Listbox() calls
 * (this is creating a child window for every non-clipped widget, so doesn't scale very well)
 */
perf_stress_list_box #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        PERF_TESTS_PORTED
            && imgui.WIDGETS_LIST_BOX_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_TEXT_PORTED
    )?
    return run_perf_test(t, "perf_stress_list_box", perf_stress_list_box_gui)
}

perf_stress_list_box_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.push_id_int(g, n)
        if imgui.begin_list_box(g, "ListBox", f32.[0, imgui.get_frame_height_with_spacing(g) * 2]) {
            _ = imgui.menu_item(g, "Hello")
            _ = imgui.menu_item(g, "World")
            imgui.end_list_box(g)
        }
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_slider

/** What a perf test of sliders needs. */
PERF_SLIDER_TESTS_PORTED :: PERF_TESTS_PORTED
    && imgui.WIDGETS_SLIDER_PORTED
    && imgui.WIDGETS_DATA_TYPE_PORTED
    && imgui.WIDGETS_TEXT_PORTED

/** ## Measure the cost of simple SliderFloat() calls */
perf_stress_slider #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_SLIDER_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_slider", perf_stress_slider_gui)
}

perf_stress_slider_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    f := cast[f32](1.234)
    for n in 0..<loop_count {
        imgui.push_id_int(g, n)
        _ = imgui.slider_float(g, "SliderFloat", &f, 0.0, 10.0)
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_slider2

/**
 * ## Measure the cost of simple SliderFloat2() calls
 * This at a glance by compared to SliderFloat() test shows us the overhead of group-based multi-component widgets
 */
perf_stress_slider2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_SLIDER_TESTS_PORTED)?
    return run_perf_test(t, "perf_stress_slider2", perf_stress_slider2_gui)
}

perf_stress_slider2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    loop_count :: 1000 * perf_stress_amount(ctx)
    v := f32.[0.0, 0.0]
    for n in 0..<loop_count {
        imgui.push_id_int(g, n)
        _ = imgui.slider_float2(g, "SliderFloat2", &v, 0.0, 10.0)
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_text_unformatted_1

/** ## Measure the cost of TextUnformatted() calls with relatively short text */
perf_stress_text_unformatted_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_perf_test(t, "perf_stress_text_unformatted_1", perf_stress_text_unformatted_1_gui)
}

perf_stress_text_unformatted_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    buf :: "0123456789 The quick brown fox jumps over the lazy dog.\n"
        + "0123456789   The quick brown fox jumps over the lazy dog.\n"
        + "0123456789     The quick brown fox jumps over the lazy dog.\n"
    loop_count :: 1000 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.text_unformatted(g, buf)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_text_unformatted_2

/** perf_stress_text_unformatted_2's variables: upstream's static text buffer. */
PerfStressTextUnformatted2Vars :: struct {
    buf : imgui.ImGuiTextBuffer,
}

/** Free what the text buffer holds. */
free_perf_stress_text_unformatted_2_vars :: fn(vars : ptr[mut PerfStressTextUnformatted2Vars]) {
    runtime.array_free(&vars.buf.buf)
}

/** ## Measure the cost of TextUnformatted() calls with long text */
perf_stress_text_unformatted_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.IMGUI_TEXT_BUFFER_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "perf",
            name = "perf_stress_text_unformatted_2",
            gui_func = perf_stress_text_unformatted_2_gui,
            test_func = perf_capture_func,
        },
        PerfStressTextUnformatted2Vars.{},
        free_perf_stress_text_unformatted_2_vars
    )
}

perf_stress_text_unformatted_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[PerfStressTextUnformatted2Vars](ctx)
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    buf :: &vars.buf
    if imgui.text_buffer_empty(buf) {
        for i in 0..<1000 {
            imgui.text_buffer_appendf(buf, "% The quick brown fox jumps over the lazy dog\n", i)
        }
    }
    loop_count :: 100 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.text_unformatted(g, imgui.text_buffer_begin(buf))
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_stress_window

/** ## Measure the cost/overhead of creating too many windows */
perf_stress_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_perf_test(t, "perf_stress_window", perf_stress_window_gui)
}

perf_stress_window_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    pos :: main_viewport_pos(g) + f32.[20, 20]
    loop_count :: 200 * perf_stress_amount(ctx)
    for n in 0..<loop_count {
        imgui.set_next_window_pos(g, pos)
        storage : u8[16]
        _ = imgui.begin(
            g,
            format_into(storage, "Window_%{05}", n + 1),
            flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize
        )
        imgui.text_unformatted(g, "Opening many windows!")
        imgui.end(g)
    }
    return .Ok
}

// [SECTION] perf_circle_segment_counts

/** perf_circle_segment_counts' variables: upstream's GUI function's static ones. */
PerfCircleSegmentCountsVars :: struct {
    /** Size of window content on last frame */
    content_size         : imgui.ImVec2 = f32.[32.0, 32.0],
    line_width           : f32          = 1.0,
    radius               : f32          = 32.0,
    segment_count_manual : i32          = 32,
    no_aa                : bool,
    overdraw             : bool,
    color_bg             : imgui.ImVec4 = f32.[1.0, 0.2, 0.2, 1.0],
    color_fg             : imgui.ImVec4 = f32.[1.0, 1.0, 1.0, 1.0],
    fill_mode            : i32,
}

/** ## Circle segment count comparisons */
perf_circle_segment_counts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        PERF_DRAW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.IMGUI_TOOLTIPS_PORTED
            && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "perf",
            name = "perf_circle_segment_counts",
            gui_func = perf_circle_segment_counts_gui,
            test_func = perf_capture_func,
        },
        PerfCircleSegmentCountsVars.{}
    )
}

perf_circle_segment_counts_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[PerfCircleSegmentCountsVars](ctx)
    // Number of columns to draw
    num_cols :: 3
    // Number of rows to draw
    num_rows :: 3
    // Maximum allowed radius
    max_radius :: 400.0
    style :: imgui.get_style(g)

    // imgui.set_next_window_size(g, f32.[(num_cols + 0.5) * item_spacing.x, (num_rows * item_spacing.y) + 128.0])
    if imgui.begin(g, "perf_circle_segment_counts", flags = imgui.ImGuiWindowFlags_HorizontalScrollbar) {
        // Control area
        _ = imgui.slider_float(g, "Line width", &vars.line_width, 1.0, 10.0)
        _ = imgui.slider_float(g, "Radius", &vars.radius, 1.0, max_radius)
        _ = imgui.slider_int(g, "Segments", &vars.segment_count_manual, 1, 512)
        _ = imgui.drag_float(g, "Circle Max Error", &style.circle_tessellation_max_error, 0.005, 0.1, 5.0, "%{.2}")
        _ = imgui.checkbox(g, "No anti-aliasing", &vars.no_aa)
        imgui.same_line(g)
        _ = imgui.checkbox(g, "Overdraw", &vars.overdraw)
        if imgui.is_item_hovered(g) {
            imgui.set_tooltip(g, "Draws each primitive repeatedly so that stray low-alpha pixels are easier to spot")
        }
        imgui.same_line(g)
        fill_modes :: string.["Stroke", "Fill", "Stroke+Fill", "Fill+Stroke"]
        imgui.set_next_item_width(g, 128.0)
        _ = imgui.combo_str_array(g, "Fill mode", &vars.fill_mode, fill_modes[..])

        _ = imgui.color_edit4(g, "Color BG", &vars.color_bg)
        _ = imgui.color_edit4(g, "Color FG", &vars.color_fg)

        // Display area
        imgui.set_next_window_content_size(g, vars.content_size)
        _ = imgui.begin_child(
            g,
            "Display",
            imgui.get_content_region_avail(g),
            imgui.ImGuiChildFlags_None,
            imgui.ImGuiWindowFlags_HorizontalScrollbar
        )
        draw_list :: imgui.get_window_draw_list(g)

        // Set up the grid layout
        line_width :: vars.line_width
        radius :: vars.radius
        spacing :: max(96.0, (radius * 2.0) + line_width + 8.0)
        // Spacing between rows/columns
        item_spacing :: f32.[spacing, spacing]
        cursor_pos :: imgui.get_cursor_screen_pos(g)

        // Draw the first <n> radius/segment size pairs in a quasi-logarithmic down the side
        pair_rad := 1
        step := 1
        loop {
            segment_count :: imgui.im_drawlist_circle_auto_segment_calc(
                cast[f32](pair_rad),
                style.circle_tessellation_max_error
            )
            imgui.text_colored(
                g,
                if pair_rad == cast[i32](radius) { vars.color_bg } else { vars.color_fg },
                "Rad % = % segs",
                pair_rad,
                segment_count
            )
            if (pair_rad >= 16) && ((pair_rad & (pair_rad - 1)) == 0) {
                step *= 2
            }
            pair_rad += step
        }
        while pair_rad <= 512

        // Calculate the worst-case width for the size pairs
        max_pair_width :: imgui.calc_text_size(g, "Rad 0000 = 0000 segs").x

        // How much space to leave for the size list and labels
        text_standoff :: f32.[max_pair_width + 64.0, 16.0]
        base_pos :: f32.[cursor_pos.x + (item_spacing.x * 0.5) + text_standoff.x, cursor_pos.y + text_standoff.y]

        // Update content size for next frame
        vars.content_size = f32.[
            cursor_pos.x + (item_spacing.x * num_cols) + text_standoff.x,
            max(cursor_pos.y + (item_spacing.y * num_rows) + text_standoff.y, imgui.get_cursor_pos_y(g))
        ]

        // Save old flags
        backup_draw_list_flags :: draw_list.flags
        if vars.no_aa {
            draw_list.flags &= ~imgui.ImDrawFlags_AALines
        }

        // Get the suggested segment count for this radius
        segment_count_suggested :: imgui.im_drawlist_circle_auto_segment_calc(
            radius,
            style.circle_tessellation_max_error
        )
        segment_count_by_column :: i32.[segment_count_suggested, vars.segment_count_manual, 512]
        desc_by_column :: string.["auto", "manual", "max"]

        // Draw row/column labels
        for i in 0..<num_cols {
            storage : u8[64]
            name :: format_into(storage, "%\n% segs", desc_by_column[i], segment_count_by_column[i])
            imgui.draw_list_add_text(
                draw_list,
                f32.[
                    cursor_pos.x + max_pair_width + 8.0,
                    cursor_pos.y + text_standoff.y + ((cast[f32](i) + 0.5) * item_spacing.y)
                ],
                imgui.get_color_u32_vec4(g, vars.color_fg),
                name
            )
            imgui.draw_list_add_text(
                draw_list,
                f32.[cursor_pos.x + text_standoff.x + ((cast[f32](i) + 0.2) * item_spacing.x), cursor_pos.y],
                imgui.get_color_u32_vec4(g, vars.color_bg),
                name
            )
        }

        // Draw circles
        for y in 0..<num_rows {
            for x in 0..<num_cols {
                center :: f32.[
                    base_pos.x + (item_spacing.x * cast[f32](x)),
                    base_pos.y + (item_spacing.y * (cast[f32](y) + 0.5))
                ]
                for pass in 0..<2 {
                    type_index :: if pass == 0 { x } else { y }
                    color :: imgui.color_convert_float4_to_u32(if pass == 0 { vars.color_bg } else { vars.color_fg })
                    num_segment_count :: segment_count_by_column[type_index]
                    num_shapes_to_draw :: if vars.overdraw { 20 } else { 1 }

                    /*
                     * We fill either if fill mode was selected, or in stroke+fill mode for the first pass (so we can
                     * see what varying segment count fill+stroke looks like)
                     */
                    fill :: (vars.fill_mode == 1)
                        || (vars.fill_mode == 2 && pass == 1)
                        || (vars.fill_mode == 3 && pass == 0)
                    for i in 0..<num_shapes_to_draw {
                        if fill {
                            imgui.draw_list_add_circle_filled(draw_list, center, radius, color, num_segment_count)
                        }
                        else {
                            imgui.draw_list_add_circle(draw_list, center, radius, color, num_segment_count, line_width)
                        }
                    }
                }
            }
        }

        // Restore draw list flags
        draw_list.flags = backup_draw_list_flags
        imgui.end_child(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_misc_lines

/** perf_misc_lines' variables: upstream's GUI function's static ones. */
PerfMiscLinesVars :: struct {
    base_rot : f32,
    line_width : f32 = 1.0,
}

/** ## Draw various AA/non-AA lines (not really a perf test, more a correctness one) */
perf_misc_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && PERF_SLIDER_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "perf",
            name = "perf_misc_lines",
            gui_func = perf_misc_lines_gui,
            test_func = perf_capture_func,
        },
        PerfMiscLinesVars.{}
    )
}

/**
 * Set a row's anti-aliasing on a draw list, as perf_misc_lines' switch does, and give the row's name.
 * IMGUI_HAS_DRAWLIST_193 defines ImDrawListFlags_AntiAliasedLinesUseTex as 0, so row 1 ("AA no texturing") sets only
 * what row 2 does; the GUI function skips it.
 */
perf_misc_lines_row_flags :: fn(draw_list : ptr[mut imgui.ImDrawList], row_idx : int) -> string {
    name := ""
    match row_idx {
        case 0 => {
            name = "No AA"
            draw_list.flags &= ~imgui.ImDrawFlags_AALines
        }
        case 1 => {
            name = "AA no texturing"
            draw_list.flags |= imgui.ImDrawFlags_AALines
        }
        case 2 => {
            name = "AA w/ texturing"
            draw_list.flags |= imgui.ImDrawFlags_AALines
        }
        case _ => {}
    }
    return name
}

perf_misc_lines_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[PerfMiscLinesVars](ctx)
    // Number of columns (line rotations) to draw
    num_cols :: 16
    // Number of rows (line variants) to draw
    num_rows :: 3
    // Length of line to draw
    line_len :: 64.0
    // Spacing between lines
    line_spacing :: f32.[80.0, 96.0]

    imgui.set_next_window_size(
        g,
        f32.[(num_cols + 0.5) * line_spacing.x, (num_rows * 2 * line_spacing.y) + 128.0],
        .Appearing
    )
    if imgui.begin(g, "perf_misc_lines", flags = NO_SAVED) {
        draw_list :: imgui.get_window_draw_list(g)

        _ = imgui.slider_float(g, "Base rotation", &vars.base_rot, 0.0, 360.0)
        _ = imgui.slider_float(g, "Line width", &vars.line_width, 1.0, 10.0)
        base_rot :: vars.base_rot
        line_width :: vars.line_width

        imgui.text(g, "Press SHIFT to toggle textured/non-textured rows")
        tex_toggle :: g.io.key_shift

        // Rotating lines
        cursor_pos := imgui.get_cursor_pos(g)
        cursor_screen_pos := imgui.get_cursor_screen_pos(g)
        base_pos := f32.[cursor_screen_pos.x + (line_spacing.x * 0.5), cursor_screen_pos.y]

        for i in 0..<num_rows {
            row_idx := i
            if tex_toggle {
                if i == 1 {
                    row_idx = 2
                }
                else if i == 2 {
                    row_idx = 1
                }
            }

            // IMGUI_HAS_DRAWLIST_193
            if row_idx == 1 {
                continue
            }

            name :: perf_misc_lines_row_flags(draw_list, row_idx)

            initial_vtx_count :: cast[i32](draw_list.vtx_buffer.count)
            initial_idx_count :: cast[i32](draw_list.idx_buffer.count)

            for j in 0..<num_cols {
                r :: (base_rot * imgui.IM_PI / 180.0) + ((cast[f32](j) * imgui.IM_PI * 0.5) / (num_cols - 1))

                center :: f32.[
                    base_pos.x + (line_spacing.x * cast[f32](j)),
                    base_pos.y + (line_spacing.y * (cast[f32](i) + 0.5))
                ]
                start :: f32.[center.x + (math.sin(r) * line_len * 0.5), center.y + (math.cos(r) * line_len * 0.5)]
                end :: f32.[center.x - (math.sin(r) * line_len * 0.5), center.y - (math.cos(r) * line_len * 0.5)]

                imgui.draw_list_add_line(draw_list, start, end, imgui.im_col32(255, 255, 255, 255), line_width)
            }

            imgui.set_cursor_pos_y(g, cursor_pos.y + (cast[f32](i) * line_spacing.y))
            imgui.text(
                g,
                "% - % vertices, % indices",
                name,
                cast[i32](draw_list.vtx_buffer.count) - initial_vtx_count,
                cast[i32](draw_list.idx_buffer.count) - initial_idx_count
            )
        }

        imgui.set_cursor_pos_y(g, cursor_pos.y + (num_rows * line_spacing.y))

        // Squares
        cursor_pos = imgui.get_cursor_pos(g)
        cursor_screen_pos = imgui.get_cursor_screen_pos(g)
        base_pos = f32.[cursor_screen_pos.x + (line_spacing.x * 0.5), cursor_screen_pos.y]

        for i in 0..<num_rows {
            row_idx := i

            if tex_toggle {
                if i == 1 {
                    row_idx = 2
                }
                else if i == 2 {
                    row_idx = 1
                }
            }

            // IMGUI_HAS_DRAWLIST_193
            if row_idx == 1 {
                continue
            }

            name :: perf_misc_lines_row_flags(draw_list, row_idx)

            initial_vtx_count :: cast[i32](draw_list.vtx_buffer.count)
            initial_idx_count :: cast[i32](draw_list.idx_buffer.count)

            for j in 0..<num_cols {
                cell_line_width :: line_width + ((cast[f32](j) * 4.0) / (num_cols - 1))

                center :: f32.[
                    base_pos.x + (line_spacing.x * cast[f32](j)),
                    base_pos.y + (line_spacing.y * (cast[f32](i) + 0.5))
                ]
                top_left :: f32.[center.x - (line_len * 0.5), center.y - (line_len * 0.5)]
                bottom_right :: f32.[center.x + (line_len * 0.5), center.y + (line_len * 0.5)]

                imgui.draw_list_add_rect(
                    draw_list,
                    top_left,
                    bottom_right,
                    imgui.im_col32(255, 255, 255, 255),
                    0.0,
                    cell_line_width
                )

                imgui.set_cursor_pos(
                    g,
                    f32.[
                        cursor_pos.x + ((cast[f32](j) + 0.5) * line_spacing.x) - 16.0,
                        cursor_pos.y + ((cast[f32](i) + 0.5) * line_spacing.y) - (imgui.get_text_line_height(g) * 0.5)
                    ]
                )
                imgui.text(g, "%{.2}", cell_line_width)
            }

            imgui.set_cursor_pos_y(g, cursor_pos.y + (cast[f32](i) * line_spacing.y))
            imgui.text(
                g,
                "% - % vertices, % indices",
                name,
                cast[i32](draw_list.vtx_buffer.count) - initial_vtx_count,
                cast[i32](draw_list.idx_buffer.count) - initial_idx_count
            )
        }
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] perf_draw_text_short

/*
 * ## "perf_draw_text_XXXX" tests: measure performance of drawlist text rendering
 * Upstream registers them in a loop, named base_name + a text suffix ("_short", "_long", "_too_long") + a wrap suffix
 * ("", "_wrapped") + a clip suffix ("", "_clipped"), its variant the PerfTestTextFlags for each part; here they're a
 * #test each, in that order.
 */

/** PerfTestTextFlags: the perf_draw_text_ tests' variants. */
PERF_TEST_TEXT_FLAGS_TEXT_SHORT              :: 1 << 0
PERF_TEST_TEXT_FLAGS_TEXT_LONG               :: 1 << 1
PERF_TEST_TEXT_FLAGS_TEXT_WAY_TOO_LONG       :: 1 << 2
PERF_TEST_TEXT_FLAGS_NO_WRAP_WIDTH           :: 1 << 3
PERF_TEST_TEXT_FLAGS_WITH_WRAP_WIDTH         :: 1 << 4
PERF_TEST_TEXT_FLAGS_NO_CPU_FINE_CLIP_RECT   :: 1 << 5
PERF_TEST_TEXT_FLAGS_WITH_CPU_FINE_CLIP_RECT :: 1 << 6

/** PerfDrawTextVars: the text drawn and its measures, made on the first frame; and the test's ArgVariant. */
PerfDrawTextVars :: struct {
    str         : u8[..],
    line_count  : i32,
    line_length : i32,
    text_size   : imgui.ImVec2,
    /** Upstream's ctx->Test->ArgVariant: PERF_TEST_TEXT_FLAGS_ bits. */
    arg_variant : i32,
}

/** Free the text. */
free_perf_draw_text_vars :: fn(vars : ptr[mut PerfDrawTextVars]) {
    runtime.array_free(&vars.str)
}

/** gui_func_measure_text_rendering_perf: the GUI function of the perf_draw_text_ tests. */
perf_draw_text_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[PerfDrawTextVars](ctx)
    imgui.set_next_window_size(g, f32.[300, 120], .Always)
    _ = imgui.begin(g, "Test Func", flags = NO_SAVED)

    window :: imgui.get_current_window(g)
    draw_list :: imgui.get_window_draw_list(g)
    test_variant :: vars.arg_variant
    wrap_width := cast[f32](0.0)

    str :: &vars.str
    line_count :: &vars.line_count
    line_length :: &vars.line_length
    text_size :: &vars.text_size
    with_cpu_fine_clip_rect :: (test_variant & PERF_TEST_TEXT_FLAGS_WITH_CPU_FINE_CLIP_RECT) != 0
    window_padding :: imgui.get_cursor_screen_pos(g) - window.pos

    if (test_variant & PERF_TEST_TEXT_FLAGS_WITH_WRAP_WIDTH) != 0 {
        wrap_width = 250.0
    }

    // :)
    cpu_fine_clip_rect :: &ctx.generic_vars.color_1

    // Set up test string.
    if str.count == 0 {
        if (test_variant & PERF_TEST_TEXT_FLAGS_TEXT_LONG) != 0 {
            line_count^ = 6
            line_length^ = 2000
        }
        else if (test_variant & PERF_TEST_TEXT_FLAGS_TEXT_WAY_TOO_LONG) != 0 {
            line_count^ = 1
            line_length^ = 10000
        }
        else {
            line_count^ = 400
            line_length^ = 30
        }

        // Support variable stress.
        line_count^ *= perf_stress_amount(ctx)

        // Create a test string.
        runtime.array_resize(str, cast[usize](line_length^ * line_count^))
        for i in 0..<str.count {
            str^[i] = cast[u8]('0')
                + cast[u8](((2166136261 ~ cast[u64](i)) * 16777619) & 0x7F) % (cast[u8]('z') - cast[u8]('0'))
        }
        i := 14
        loop {
            // Spaces for word wrap.
            str^[cast[usize](i)] = ' '
            i += 15
        }
        while cast[usize](i) < str.count
        /*
         * Null-terminate
         * Bounds: the text has line_count lines of line_length bytes, so it isn't empty
         */
        if str.count > 0 {
            str^[str.count - 1] = 0
        }

        /*
         * Measure text size and cache result.
         * Bounds: a line is never longer than the text
         */
        first_line_end :: min(cast[usize](line_length^), str.count)
        text_size^ = imgui.calc_text_size(g, string_of_bytes(str^[0..<first_line_end]), false, wrap_width)

        // Set up a cpu fine clip rect which should be about half of rect rendered text would occupy.
        if with_cpu_fine_clip_rect {
            cpu_fine_clip_rect.x = window.pos.x + window_padding.x
            cpu_fine_clip_rect.y = window.pos.y + window_padding.y
            cpu_fine_clip_rect.z = window.pos.x + window_padding.x + text_size.x * 0.5
            cpu_fine_clip_rect.w = window.pos.y + window_padding.y + text_size.y * cast[f32](line_count^) * 0.5
        }
    }

    // Push artificially large clip rect to prevent coarse clipping of text on CPU side.
    text_pos :: window.pos + window_padding
    imgui.draw_list_push_clip_rect(
        draw_list,
        text_pos,
        text_pos + f32.[text_size.x * 1.0, text_size.y * cast[f32](line_count^)]
    )
    for i in 0..<line_count^ {
        text_begin :: cast[usize](i * line_length^)
        text_end :: cast[usize]((i + 1) * line_length^)
        // Bounds: the text has line_count lines of line_length bytes
        if text_begin > text_end || text_end > str.count {
            break
        }
        imgui.draw_list_add_text_font(
            draw_list,
            null,
            0.0,
            text_pos + f32.[0.0, text_size.y * cast[f32](i)],
            imgui.IM_COL32_WHITE,
            string_of_bytes(str^[text_begin..<text_end]),
            wrap_width,
            if with_cpu_fine_clip_rect { cpu_fine_clip_rect } else { null }
        )
    }
    imgui.draw_list_pop_clip_rect(draw_list)

    imgui.end(g)
    return .Ok
}

/** What a perf_draw_text_ test needs: text drawing, with its fonts. */
PERF_DRAW_TEXT_TESTS_PORTED :: PERF_DRAW_TESTS_PORTED && imgui.DRAW_FONT_PORTED

/**
 * Register and run a perf_draw_text_ test, as upstream's loop does for each of its names.
 *
 * @param t The #test function's state.
 * @param name The test's name.
 * @param text 0, 1 or 2: upstream's i, the text's length ("_short", "_long", "_too_long").
 * @param wrap 0 or 1: upstream's j, whether it's wrapped ("", "_wrapped").
 * @param clip 0 or 1: upstream's k, whether it's clipped on the CPU ("", "_clipped").
 * @return As run_test's.
 */
run_perf_draw_text_test :: fn(
    t : ptr[mut testing.T],
    name #escaping : string,
    text : u32,
    wrap : u32,
    clip : u32
) -> testing.Outcome {
    return run_test_with_vars(
        t,
        ImGuiTest.{category = "perf", name = name, gui_func = perf_draw_text_gui, test_func = perf_capture_func},
        PerfDrawTextVars.{
            arg_variant = (PERF_TEST_TEXT_FLAGS_TEXT_SHORT << text)
                | (PERF_TEST_TEXT_FLAGS_NO_WRAP_WIDTH << wrap)
                | (PERF_TEST_TEXT_FLAGS_NO_CPU_FINE_CLIP_RECT << clip),
        },
        free_perf_draw_text_vars
    )
}

perf_draw_text_short #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_short", 0, 0, 0)
}

// [SECTION] perf_draw_text_short_clipped

perf_draw_text_short_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_short_clipped", 0, 0, 1)
}

// [SECTION] perf_draw_text_short_wrapped

perf_draw_text_short_wrapped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_short_wrapped", 0, 1, 0)
}

// [SECTION] perf_draw_text_short_wrapped_clipped

perf_draw_text_short_wrapped_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_short_wrapped_clipped", 0, 1, 1)
}

// [SECTION] perf_draw_text_long

perf_draw_text_long #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_long", 1, 0, 0)
}

// [SECTION] perf_draw_text_long_clipped

perf_draw_text_long_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_long_clipped", 1, 0, 1)
}

// [SECTION] perf_draw_text_long_wrapped

perf_draw_text_long_wrapped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_long_wrapped", 1, 1, 0)
}

// [SECTION] perf_draw_text_long_wrapped_clipped

perf_draw_text_long_wrapped_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_long_wrapped_clipped", 1, 1, 1)
}

// [SECTION] perf_draw_text_too_long

perf_draw_text_too_long #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_too_long", 2, 0, 0)
}

// [SECTION] perf_draw_text_too_long_clipped

perf_draw_text_too_long_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_too_long_clipped", 2, 0, 1)
}

// [SECTION] perf_draw_text_too_long_wrapped

perf_draw_text_too_long_wrapped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_too_long_wrapped", 2, 1, 0)
}

// [SECTION] perf_draw_text_too_long_wrapped_clipped

perf_draw_text_too_long_wrapped_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, PERF_DRAW_TEXT_TESTS_PORTED)?
    return run_perf_draw_text_test(t, "perf_draw_text_too_long_wrapped_clipped", 2, 1, 1)
}
