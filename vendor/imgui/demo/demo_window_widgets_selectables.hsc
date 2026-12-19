package imgui_demo

import math from "std:math"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsSelectables().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_SELECTABLES_PORTED :: true

// [SECTION] DemoWindowWidgetsSelectables()

/** DemoWindowWidgetsSelectables's statics. */
DemoWindowWidgetsSelectablesState :: struct {
    /** Upstream: `selection`, in "Basic". */
    selection : bool[5] = bool.[false, true, false, false, false],
    /** Upstream: `selected`, in "Multiple items on the same line"'s first block. */
    same_line_selected : bool[3],
    checked : bool[5],
    selected_n : i32 = 0,
    /** Upstream: `selected`, in "In Tables". */
    tables_selected : bool[10],
    /** Upstream: `selected`, in "Grid": rows of columns, upstream's char[4][4]. */
    grid_selected : u8[4][4] = u8[4].[u8.[1, 0, 0, 0], u8.[0, 1, 0, 0], u8.[0, 0, 1, 0], u8.[0, 0, 0, 1]],
    /** Upstream: `selected`, in "Alignment". */
    alignment_selected : bool[9] = bool.[true, false, true, false, true, false, true, false, true],
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_selectables_state :: fn(state : ptr[mut DemoWindowWidgetsSelectablesState]) {}

demo_window_widgets_selectables :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsSelectablesState]
) {
    // ImGui::SetNextItemOpen(true, ImGuiCond_Once);
    if imgui.tree_node(g, "Selectables") {
        imgui_demo_marker(g, 2613, "Widgets/Selectables")
        /*
         * Selectable() has 2 overloads:
         * - The one taking "bool selected" as read-only selection information.
         *   When Selectable() has been clicked it returns true and you can alter selection state accordingly.
         * - The one taking "bool* p_selected" as read-write selection information (convenient in some cases)
         * The former is more flexible, as in a real application your selection may be stored in many different ways
         * and not necessarily inside a bool value (e.g. in flags within objects, as an external list, etc).
         */
        imgui_demo_marker(g, 2620, "Widgets/Selectables/Basic")
        if imgui.tree_node(g, "Basic") {
            selection :: &state.selection
            _ = imgui.selectable_bool_ptr(g, "1. I am selectable", &selection[0])
            _ = imgui.selectable_bool_ptr(g, "2. I am selectable", &selection[1])
            _ = imgui.selectable_bool_ptr(g, "3. I am selectable", &selection[2])
            if imgui.selectable(
                g,
                "4. I am double clickable",
                selection[3],
                imgui.ImGuiSelectableFlags_AllowDoubleClick
            ) {
                if imgui.is_mouse_double_clicked(g, .Left) {
                    selection[3] = !selection[3]
                }
            }
            imgui.tree_pop(g)
        }

        imgui_demo_marker(g, 2633, "Widgets/Selectables/Rendering more items on the same line")
        if imgui.tree_node(g, "Multiple items on the same line") {
            imgui_demo_marker(g, 2636, "Widgets/Selectables/Multiple items on the same line")
            /*
             * - Using SetNextItemAllowOverlap()
             * - Using the Selectable() override that takes "bool* p_selected" parameter, the bool value is toggled
             *   automatically.
             */
            {
                selected :: &state.same_line_selected
                imgui.set_next_item_allow_overlap(g)
                _ = imgui.selectable_bool_ptr(g, "main.c", &selected[0])
                imgui.same_line(g)
                _ = imgui.small_button(g, "Link 1")
                imgui.set_next_item_allow_overlap(g)
                _ = imgui.selectable_bool_ptr(g, "hello.cpp", &selected[1])
                imgui.same_line(g)
                _ = imgui.small_button(g, "Link 2")
                imgui.set_next_item_allow_overlap(g)
                _ = imgui.selectable_bool_ptr(g, "hello.h", &selected[2])
                imgui.same_line(g)
                _ = imgui.small_button(g, "Link 3")
            }

            /*
             * (2)
             * - Using ImGuiSelectableFlags_AllowOverlap is a shortcut for calling SetNextItemAllowOverlap()
             * - No visible label, display contents inside the selectable bounds.
             * - We don't maintain actual selection in this example to keep things simple.
             */
            imgui.spacing(g)
            {
                color_marker_w :: imgui.calc_text_size(g, "x").x
                for n in 0..<5 {
                    imgui.push_id_int(g, cast[i32](n))
                    imgui.align_text_to_frame_padding(g)
                    if imgui.selectable(
                        g,
                        "##selectable",
                        state.selected_n == cast[i32](n),
                        imgui.ImGuiSelectableFlags_AllowOverlap
                    ) {
                        state.selected_n = cast[i32](n)
                    }
                    imgui.same_line(g, 0, 0)
                    _ = imgui.checkbox(g, "##check", &state.checked[n])
                    imgui.same_line(g)
                    color :: f32.[if (n & 1) != 0 { 1.0 } else { 0.2 }, if (n & 2) != 0 { 1.0 } else { 0.2 }, 0.2, 1.0]
                    _ = imgui.color_button(
                        g,
                        "##color",
                        color,
                        imgui.ImGuiColorEditFlags_NoTooltip,
                        f32.[color_marker_w, 0]
                    )
                    imgui.same_line(g)
                    imgui.text(g, "Some label")
                    imgui.pop_id(g)
                }
            }

            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "In Tables") {
            imgui_demo_marker(g, 2677, "Widgets/Selectables/In Tables")
            selected :: &state.tables_selected

            // Until Tables: Columns changes is ported
            if imgui.TABLES_COLUMN_CHANGES_PORTED {
                if imgui.begin_table(
                    g,
                    "split1",
                    3,
                    imgui.ImGuiTableFlags_Resizable
                        | imgui.ImGuiTableFlags_NoSavedSettings
                        | imgui.ImGuiTableFlags_Borders,
                    f32.[0, 0],
                    0.0
                ) {
                    for i in 0..<10 {
                        label_buf : u8[32]
                        label :: format_to_buffer(label_buf[..], "Item %", i)
                        _ = imgui.table_next_column(g)
                        // FIXME-TABLE: Selection overlap
                        _ = imgui.selectable_bool_ptr(g, label, &selected[i])
                    }
                    imgui.end_table(g)
                }
                imgui.spacing(g)
                if imgui.begin_table(
                    g,
                    "split2",
                    3,
                    imgui.ImGuiTableFlags_Resizable
                        | imgui.ImGuiTableFlags_NoSavedSettings
                        | imgui.ImGuiTableFlags_Borders,
                    f32.[0, 0],
                    0.0
                ) {
                    for i in 0..<10 {
                        label_buf : u8[32]
                        label :: format_to_buffer(label_buf[..], "Item %", i)
                        imgui.table_next_row(g)
                        _ = imgui.table_next_column(g)
                        _ = imgui.selectable_bool_ptr(g, label, &selected[i], imgui.ImGuiSelectableFlags_SpanAllColumns)
                        _ = imgui.table_next_column(g)
                        imgui.text(g, "Some other contents")
                        _ = imgui.table_next_column(g)
                        imgui.text(g, "123456")
                    }
                    imgui.end_table(g)
                }
            }
            else {
                imgui.text_disabled(g, "(TableNextColumn isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Grid") {
            imgui_demo_marker(g, 2713, "Widgets/Selectables/Grid")
            selected :: &state.grid_selected

            // Add in a bit of silly fun...
            time :: cast[f32](imgui.get_time(g))
            // If all cells are selected...
            winning_state := true
            for y in 0..<4 {
                for x in 0..<4 {
                    if selected[y][x] == 0 {
                        winning_state = false
                    }
                }
            }
            if winning_state {
                imgui.push_style_var(
                    g,
                    .SelectableTextAlign,
                    f32.[0.5 + 0.5 * math.cos(time * 2.0), 0.5 + 0.5 * math.sin(time * 3.0)]
                )
            }

            size :: imgui.calc_text_size(g, "Sailor").x
            for y in 0..<4 {
                for x in 0..<4 {
                    if x > 0 {
                        imgui.same_line(g)
                    }
                    imgui.push_id_int(g, cast[i32](y * 4 + x))
                    if imgui.selectable(g, "Sailor", selected[y][x] != 0, 0, f32.[size, size]) {
                        // Toggle clicked cell + toggle neighbors
                        selected[y][x] ~= 1
                        if x > 0 {
                            selected[y][x - 1] ~= 1
                        }
                        if x < 3 {
                            selected[y][x + 1] ~= 1
                        }
                        if y > 0 {
                            selected[y - 1][x] ~= 1
                        }
                        if y < 3 {
                            selected[y + 1][x] ~= 1
                        }
                    }
                    imgui.pop_id(g)
                }
            }

            if winning_state {
                imgui.pop_style_var(g)
            }
            imgui.tree_pop(g)
        }
        if imgui.tree_node(g, "Alignment") {
            imgui_demo_marker(g, 2747, "Widgets/Selectables/Alignment")
            help_marker(
                g,
                "By default, Selectables uses style.SelectableTextAlign but it can be overridden on a per-item "
                    + "basis using PushStyleVar(). You'll probably want to always keep your default situation to "
                    + "left-align otherwise it becomes difficult to layout multiple items on a same line"
            )

            selected :: &state.alignment_selected
            size :: imgui.calc_text_size(g, "(1.0,1.0)").x
            for y in 0..<3 {
                for x in 0..<3 {
                    alignment :: f32.[cast[f32](x) / 2.0, cast[f32](y) / 2.0]
                    name_buf : u8[32]
                    name :: format_to_buffer(name_buf[..], "(%{.1},%{.1})", alignment.x, alignment.y)
                    if x > 0 {
                        imgui.same_line(g)
                    }
                    imgui.push_style_var(g, .SelectableTextAlign, alignment)
                    _ = imgui.selectable_bool_ptr(
                        g,
                        name,
                        &selected[3 * y + x],
                        imgui.ImGuiSelectableFlags_None,
                        f32.[size, size]
                    )
                    imgui.pop_style_var(g)
                }
            }
            imgui.tree_pop(g)
        }
        imgui.tree_pop(g)
    }
}
