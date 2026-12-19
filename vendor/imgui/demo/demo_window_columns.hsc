package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's DemoWindowColumns(), at the end of section DemoWindowTables(), which calls it.
 */

/** Whether all of DemoWindowColumns() is ported. */
DEMO_WINDOW_COLUMNS_PORTED :: true

/** DemoWindowColumns's statics. */
DemoWindowColumnsState :: struct {
    // Basic
    selected : i32 = -1,

    // Borders
    h_borders : bool = true,
    v_borders : bool = true,
    columns_count : i32 = 4,

    // Mixed items
    foo : f32 = 1.0,
    bar : f32 = 1.0,
}

/** The "Basic" demo's names. */
DEMO_WINDOW_COLUMNS_NAMES :: string.["One", "Two", "Three"]

/** The "Basic" demo's paths. */
DEMO_WINDOW_COLUMNS_PATHS :: string.["/path/one", "/path/two", "/path/three"]

/*
 * Demonstrate old/legacy Columns API!
 * [2020: Columns are under-featured and not maintained. Prefer using the more flexible and powerful BeginTable() API!]
 */
demo_window_columns :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowColumnsState]) {
    open :: imgui.tree_node(g, "Legacy Columns API")
    imgui.same_line(g)
    help_marker(g, "Columns() is an old API! Prefer using the more flexible and powerful BeginTable() API!")
    if !open {
        return void
    }

    // Basic columns
    if imgui.tree_node(g, "Basic") {
        imgui_demo_marker(g, 8026, "Columns (legacy API)/Basic")
        imgui.text(g, "Without border:")
        // 3-ways, no border
        imgui.columns(g, 3, "mycolumns3", false)
        imgui.separator(g)
        for n in 0..<cast[i32](14) {
            buf : u8[32]
            label :: format_to_buffer(buf[..], "Item %", n)
            if imgui.selectable(g, label) {}
            // if (ImGui::Button(label, ImVec2(-FLT_MIN,0.0f))) {}
            imgui.next_column(g)
        }
        imgui.columns(g, 1)
        imgui.separator(g)

        imgui.text(g, "With border:")
        // 4-ways, with border
        imgui.columns(g, 4, "mycolumns")
        imgui.separator(g)
        imgui.text(g, "ID")
        imgui.next_column(g)
        imgui.text(g, "Name")
        imgui.next_column(g)
        imgui.text(g, "Path")
        imgui.next_column(g)
        imgui.text(g, "Hovered")
        imgui.next_column(g)
        imgui.separator(g)
        names :: DEMO_WINDOW_COLUMNS_NAMES
        paths :: DEMO_WINDOW_COLUMNS_PATHS
        for i in 0..<cast[i32](3) {
            buf : u8[32]
            label :: format_to_buffer(buf[..], "%{04}", i)
            if imgui.selectable(g, label, state.selected == i, imgui.ImGuiSelectableFlags_SpanAllColumns) {
                state.selected = i
            }
            hovered :: imgui.is_item_hovered(g)
            imgui.next_column(g)
            imgui.text_unformatted(g, names[i])
            imgui.next_column(g)
            imgui.text_unformatted(g, paths[i])
            imgui.next_column(g)
            imgui.text(g, "%", if hovered { 1 } else { 0 })
            imgui.next_column(g)
        }
        imgui.columns(g, 1)
        imgui.separator(g)
        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Borders") {
        imgui_demo_marker(g, 8071, "Columns (legacy API)/Borders")
        // NB: Future columns API should allow automatic horizontal borders.
        lines_count :: 3
        imgui.set_next_item_width(g, imgui.get_font_size(g) * 8)
        _ = imgui.drag_int(g, "##columns_count", &state.columns_count, 0.1, 2, 10, "% columns")
        if state.columns_count < 2 {
            state.columns_count = 2
        }
        imgui.same_line(g)
        _ = imgui.checkbox(g, "horizontal", &state.h_borders)
        imgui.same_line(g)
        _ = imgui.checkbox(g, "vertical", &state.v_borders)
        imgui.columns(g, state.columns_count, null, state.v_borders)
        for i in 0..<state.columns_count * lines_count {
            if state.h_borders && imgui.get_column_index(g) == 0 {
                imgui.separator(g)
            }
            imgui.push_id_int(g, i)
            c :: cast[char](cast[i32]('a') + i)
            imgui.text(g, "%1%1%1", c)
            imgui.text(g, "Width %{.2}", imgui.get_column_width(g))
            imgui.text(g, "Avail %{.2}", imgui.get_content_region_avail(g).x)
            imgui.text(g, "Offset %{.2}", imgui.get_column_offset(g, -1))
            imgui.text(g, "Long text that is likely to clip")
            _ = imgui.button(g, "Button", f32.[-imgui.FLT_MIN, 0.0])
            imgui.pop_id(g)
            imgui.next_column(g)
        }
        imgui.columns(g, 1)
        if state.h_borders {
            imgui.separator(g)
        }
        imgui.tree_pop(g)
    }

    // Create multiple items in a same cell before switching to next column
    if imgui.tree_node(g, "Mixed items") {
        imgui_demo_marker(g, 8109, "Columns (legacy API)/Mixed items")
        imgui.columns(g, 3, "mixed")
        imgui.separator(g)

        imgui.text(g, "Hello")
        _ = imgui.button(g, "Banana")
        imgui.next_column(g)

        imgui.text(g, "ImGui")
        _ = imgui.button(g, "Apple")
        _ = imgui.input_float(g, "red", &state.foo, 0.05, 0, "%{.3}")
        imgui.text(g, "An extra line here.")
        imgui.next_column(g)

        imgui.text(g, "Sailor")
        _ = imgui.button(g, "Corniflower")
        _ = imgui.input_float(g, "blue", &state.bar, 0.05, 0, "%{.3}")
        imgui.next_column(g)

        if imgui.collapsing_header(g, "Category A") {
            imgui.text(g, "Blah blah blah")
        }
        imgui.next_column(g)
        if imgui.collapsing_header(g, "Category B") {
            imgui.text(g, "Blah blah blah")
        }
        imgui.next_column(g)
        if imgui.collapsing_header(g, "Category C") {
            imgui.text(g, "Blah blah blah")
        }
        imgui.next_column(g)
        imgui.columns(g, 1)
        imgui.separator(g)
        imgui.tree_pop(g)
    }

    // Word wrapping
    if imgui.tree_node(g, "Word-wrapping") {
        imgui_demo_marker(g, 8141, "Columns (legacy API)/Word-wrapping")
        imgui.columns(g, 2, "word-wrapping")
        imgui.separator(g)
        imgui.text_wrapped(g, "The quick brown fox jumps over the lazy dog.")
        imgui.text_wrapped(g, "Hello Left")
        imgui.next_column(g)
        imgui.text_wrapped(g, "The quick brown fox jumps over the lazy dog.")
        imgui.text_wrapped(g, "Hello Right")
        imgui.columns(g, 1)
        imgui.separator(g)
        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Horizontal Scrolling") {
        imgui_demo_marker(g, 8156, "Columns (legacy API)/Horizontal Scrolling")
        imgui.set_next_window_content_size(g, f32.[1500.0, 0.0])
        child_size :: f32.[0, imgui.get_font_size(g) * 20.0]
        _ = imgui.begin_child(
            g,
            "##ScrollingRegion",
            child_size,
            imgui.ImGuiChildFlags_None,
            imgui.ImGuiWindowFlags_HorizontalScrollbar
        )
        imgui.columns(g, 10)

        // Also demonstrate using clipper for large vertical lists
        ITEMS_COUNT :: 2000
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, ITEMS_COUNT)
        loop {
            for i in clipper.display_start..<clipper.display_end {
                for j in 0..<cast[i32](10) {
                    imgui.text(g, "Line % Column %...", i, j)
                    imgui.next_column(g)
                }
            }
        }
        while imgui.list_clipper_step(g, &clipper)
        imgui.free_list_clipper(g, &clipper)
        imgui.columns(g, 1)
        imgui.end_child(g)
        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Tree") {
        imgui_demo_marker(g, 8182, "Columns (legacy API)/Tree")
        imgui.columns(g, 2, "tree", true)
        for x in 0..<cast[i32](3) {
            open1 :: imgui.tree_node_ptr(g, tree_nodes_ptr_id(cast[i32](x)), "Node%", x)
            imgui.next_column(g)
            imgui.text(g, "Node contents")
            imgui.next_column(g)
            if open1 {
                for y in 0..<cast[i32](3) {
                    open2 :: imgui.tree_node_ptr(g, tree_nodes_ptr_id(cast[i32](y)), "Node%1.%2", x, y)
                    imgui.next_column(g)
                    imgui.text(g, "Node contents")
                    if open2 {
                        imgui.text(g, "Even more contents")
                        if imgui.tree_node(g, "Tree in column") {
                            imgui.text(g, "The quick brown fox jumps over the lazy dog")
                            imgui.tree_pop(g)
                        }
                    }
                    imgui.next_column(g)
                    if open2 {
                        imgui.tree_pop(g)
                    }
                }
                imgui.tree_pop(g)
            }
        }
        imgui.columns(g, 1)
        imgui.tree_pop(g)
    }

    imgui.tree_pop(g)
}
