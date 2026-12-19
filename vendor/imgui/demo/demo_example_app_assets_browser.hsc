package imgui_demo

import math from "std:math"
import slices from "std:slices"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Assets Browser / ShowExampleAppAssetsBrowser().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_ASSETS_BROWSER_PORTED :: true

// [SECTION] Example App: Assets Browser / ShowExampleAppAssetsBrowser()

// #include "imgui_internal.h" // NavMoveRequestTryWrapping()

ExampleAsset :: struct {
    id : imgui.ImGuiID,
    type_ : i32,
}

/*
 * Upstream stores the sort specs in a static, s_current_sort_specs, for qsort's compare function to read; the port
 * hands them to slices.sort_with, which passes them to the compare function, so the static isn't needed.
 */
example_asset_sort_with_sort_specs :: fn(sort_specs : ptr[imgui.ImGuiTableSortSpecs], items : mut ExampleAsset[]) {
    if items.count > 1 {
        slices.sort_with(items, sort_specs, example_asset_less_with_sort_specs)
    }
}

/** Compare function to be used by qsort() */
example_asset_compare_with_sort_specs :: fn(
    sort_specs : ptr[imgui.ImGuiTableSortSpecs],
    a : ptr[ExampleAsset],
    b : ptr[ExampleAsset]
) -> i32 {
    specs :: sort_specs.specs or_else compute[ptr[imgui.ImGuiTableColumnSortSpecs]] {
            return cast[i32](a.id) - cast[i32](b.id)
        }
    for n in 0..<sort_specs.specs_count {
        // Upstream indexes Specs[n], an array of SpecsCount
        sort_spec :: cast[ptr[imgui.ImGuiTableColumnSortSpecs]](cast[uintptr](specs)
            + cast[uintptr](n) * cast[uintptr](size_of(imgui.ImGuiTableColumnSortSpecs)))
        delta : i32 = 0
        if sort_spec.column_index == 0 {
            delta = cast[i32](a.id) - cast[i32](b.id)
        }
        else if sort_spec.column_index == 1 {
            delta = a.type_ - b.type_
        }
        if delta > 0 {
            return if sort_spec.sort_direction == imgui.ImGuiSortDirection.Ascending { 1 } else { -1 }
        }
        if delta < 0 {
            return if sort_spec.sort_direction == imgui.ImGuiSortDirection.Ascending { -1 } else { 1 }
        }
    }
    return cast[i32](a.id) - cast[i32](b.id)
}

/** The port's own: whether a sorts before b, for slices.sort_with, from example_asset_compare_with_sort_specs. */
example_asset_less_with_sort_specs :: fn(
    sort_specs : ptr[imgui.ImGuiTableSortSpecs],
    a : ExampleAsset,
    b : ExampleAsset
) -> bool {
    return example_asset_compare_with_sort_specs(sort_specs, &a, &b) < 0
}

/*
 * Upstream's constructor runs before ShowExampleAppAssetsBrowser first uses it; here make_example_assets_browser is
 * it, which the first use calls, and free_example_assets_browser is its destructor.
 */
ExampleAssetsBrowser :: struct {
    // Options
    show_type_overlay : bool = true,
    allow_sorting : bool = true,
    /** Will set ImGuiMultiSelectFlags_BoxSelect2d */
    allow_box_select : bool = true,
    /** Will set ImGuiMultiSelectFlags_SelectOnClickAlways */
    allow_box_select_inside_selection : bool = false,
    /** Will set ImGuiMultiSelectFlags_SelectOnClickRelease */
    allow_drag_unselected : bool = false,
    icon_size : f32 = 0,
    icon_spacing : i32 = 10,
    /**
     * Increase hit-spacing if you want to make it possible to clear or box-select from gaps. Some spacing is required
     * to able to amend with Shift+box-select. Value is small in Explorer.
     */
    icon_hit_spacing : i32 = 4,
    stretch_spacing : bool = true,
    /** Debug: submit twice the number of items per line (overflow horizontally to exercise ScrollX + box-select) */
    use_scroll_x : bool = false,

    // State
    /** Our items, on the heap, freed with the browser */
    items : ExampleAsset[..],
    /** Our selection (ImGuiSelectionBasicStorage + helper funcs to handle deletion) */
    selection : ExampleSelectionWithDeletion,
    /** Unique identifier when creating new items */
    next_item_id : imgui.ImGuiID = 0,
    /** Deferred deletion request */
    request_delete : bool = false,
    /** Deferred sort request */
    request_sort : bool = false,
    /** Mouse wheel accumulator to handle smooth wheels better */
    zoom_wheel_accum : f32 = 0.0,

    // Calculated sizes for layout, output of UpdateLayoutSizes(). Could be locals but our code is simpler this way.
    layout_item_size : imgui.ImVec2,
    /** == LayoutItemSize + LayoutItemSpacing */
    layout_item_step          : imgui.ImVec2,
    layout_item_spacing       : f32 = 0.0,
    layout_selectable_spacing : f32 = 0.0,
    layout_outer_padding      : f32 = 0.0,
    layout_column_count       : i32 = 0,
    layout_line_count         : i32 = 0,
}

/**
 * ExampleAssetsBrowser(): a browser on the heap, as upstream's constructor leaves it; freed with
 * free_example_assets_browser.
 */
make_example_assets_browser :: fn() -> ptr[mut ExampleAssetsBrowser] {
    browser :: new(ExampleAssetsBrowser)
    example_assets_browser_add_items(browser, 10000)
    return browser
}

/** ~ExampleAssetsBrowser(): frees the browser and what it holds. */
free_example_assets_browser :: fn(browser : ptr[mut ExampleAssetsBrowser]) {
    array_free(&browser.items)
    array_free(&browser.selection.base.storage.data)
    free(browser)
}

example_assets_browser_add_items :: fn(browser : ptr[mut ExampleAssetsBrowser], count : i32) {
    if browser.items.count == 0 {
        browser.next_item_id = 0
    }
    array_reserve(&browser.items, browser.items.count + cast[usize](count))
    for n in 0..<count {
        id :: browser.next_item_id
        array_add(&browser.items, ExampleAsset.{id, if (id % 20) < 15 { 0 } else if (id % 20) < 18 { 1 } else { 2 }})
        browser.next_item_id += 1
    }
    browser.request_sort = true
}

example_assets_browser_clear_items :: fn(g : ptr[mut imgui.ImGuiContext], browser : ptr[mut ExampleAssetsBrowser]) {
    array_resize(&browser.items, 0)
    imgui.selection_basic_storage_clear(g, &browser.selection.base)
}

/*
 * Logic would be written in the main code BeginChild() and outputting to local variables.
 * We extracted it into a function so we can call it easily from multiple places.
 */
example_assets_browser_update_layout_sizes :: fn(browser : ptr[mut ExampleAssetsBrowser], avail_width_in : f32) {
    avail_width := avail_width_in
    // Layout: when not stretching: allow extending into right-most spacing.
    browser.layout_item_spacing = cast[f32](browser.icon_spacing)
    if browser.stretch_spacing == false {
        avail_width += imgui.im_floor(browser.layout_item_spacing * 0.5)
    }

    // Layout: calculate number of icon per line and number of lines
    browser.layout_item_size = f32.[imgui.im_floor(browser.icon_size), imgui.im_floor(browser.icon_size)]
    browser.layout_column_count = max(
        cast[i32](avail_width / (browser.layout_item_size.x + browser.layout_item_spacing)),
        1
    )

    /*
     * Layout: when stretching: allocate remaining space to more spacing. Round before division, so item_spacing may be
     * non-integer.
     */
    if browser.stretch_spacing && browser.layout_column_count > 1 {
        browser.layout_item_spacing = imgui.im_floor(
            avail_width - browser.layout_item_size.x * cast[f32](browser.layout_column_count)
        )
            / cast[f32](browser.layout_column_count)
    }

    if browser.use_scroll_x {
        browser.layout_column_count *= 2
    }
    browser.layout_line_count = (cast[i32](browser.items.count) + browser.layout_column_count - 1)
        / browser.layout_column_count

    browser.layout_item_step = f32.[
        browser.layout_item_size.x + browser.layout_item_spacing,
        browser.layout_item_size.y + browser.layout_item_spacing
    ]
    browser.layout_selectable_spacing = max(
        imgui.im_floor(browser.layout_item_spacing) - cast[f32](browser.icon_hit_spacing),
        0.0
    )
    browser.layout_outer_padding = imgui.im_floor(browser.layout_item_spacing * 0.5)
}

/** Use custom selection adapter: store ID in selection (recommended) */
example_assets_browser_index_to_storage_id :: fn(
    self_ : ptr[mut imgui.ImGuiSelectionBasicStorage],
    idx : i32
) -> imgui.ImGuiID {
    self :: cast[ptr[mut ExampleAssetsBrowser]](self_.user_data)
    // Bounds: the selection only asks for the index of an item it was given
    i :: cast[usize](idx)
    if i >= self.items.count {
        return 0
    }
    return self.items[i].id
}

/** @param p_open Set false by its Close item; null for none. */
example_assets_browser_draw :: fn(
    g : ptr[mut imgui.ImGuiContext],
    browser #escaping : ptr[mut ExampleAssetsBrowser],
    title : string,
    p_open : ptr[mut bool]?
) {
    if browser.icon_size <= 0.0 {
        browser.icon_size = imgui.calc_text_size(g, "99999").x
    }

    imgui.set_next_window_size(g, f32.[browser.icon_size * 25, browser.icon_size * 15], imgui.ImGuiCond.FirstUseEver)
    if !imgui.begin(g, title, p_open, imgui.ImGuiWindowFlags_MenuBar) {
        imgui.end(g)
        return void
    }
    imgui_demo_marker(g, 11649, "Examples/Assets Browser")

    // Menu bar
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "File") {
            if imgui.menu_item(g, "Add 10000 items") {
                example_assets_browser_add_items(browser, 10000)
            }
            if imgui.menu_item(g, "Clear items") {
                example_assets_browser_clear_items(g, browser)
            }
            imgui.separator(g)
            if imgui.menu_item(g, "Close", "", false, p_open != null) {
                match p_open {
                    case Some(open) => open^ = false
                    case None => {}
                }
            }
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Edit") {
            if imgui.menu_item(g, "Delete", "Del", false, browser.selection.base.size > 0) {
                browser.request_delete = true
            }
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Options") {
            imgui.push_item_width(g, imgui.get_font_size(g) * 10)

            imgui.separator_text(g, "Contents")
            _ = imgui.checkbox(g, "Show Type Overlay", &browser.show_type_overlay)
            _ = imgui.checkbox(g, "Allow Sorting", &browser.allow_sorting)

            imgui.separator_text(g, "Selection Behavior")
            _ = imgui.checkbox(g, "Allow box-selection", &browser.allow_box_select)
            if imgui.checkbox(g, "Allow box-selection from selected items", &browser.allow_box_select_inside_selection)
                && browser.allow_box_select_inside_selection {
                browser.allow_drag_unselected = false
            }
            if imgui.checkbox(g, "Allow dragging unselected item", &browser.allow_drag_unselected)
                && browser.allow_drag_unselected {
                browser.allow_box_select_inside_selection = false
            }

            imgui.separator_text(g, "Layout")
            _ = imgui.slider_float(g, "Icon Size", &browser.icon_size, 16.0, 128.0, "%{.0}")
            imgui.same_line(g)
            help_marker(g, "Use Ctrl+Wheel to zoom")
            _ = imgui.slider_int(g, "Icon Spacing", &browser.icon_spacing, 0, 32)
            _ = imgui.slider_int(g, "Icon Hit Spacing", &browser.icon_hit_spacing, 0, 32)
            _ = imgui.checkbox(g, "Stretch Spacing", &browser.stretch_spacing)
            _ = imgui.checkbox(g, "Use ScrollX", &browser.use_scroll_x)
            imgui.pop_item_width(g)
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }

    // Show a table with ONLY one header row to showcase the idea/possibility of using this to provide a sorting UI
    if browser.allow_sorting {
        imgui.push_style_var(g, imgui.ImGuiStyleVar.ItemSpacing, f32.[0, 0])
        table_flags_for_sort_specs :: imgui.ImGuiTableFlags_Sortable
            | imgui.ImGuiTableFlags_SortMulti
            | imgui.ImGuiTableFlags_SizingFixedFit
            | imgui.ImGuiTableFlags_Borders
        // Until Tables are ported
        if imgui.TABLES_MAIN_PORTED
            && imgui.TABLES_HEADERS_PORTED
            && imgui.TABLES_SORTING_PORTED
            && imgui.begin_table(
                g,
                "for_sort_specs_only",
                2,
                table_flags_for_sort_specs,
                f32.[0.0, imgui.get_frame_height(g)]
            ) {
            imgui.table_setup_column(g, "Index")
            imgui.table_setup_column(g, "Type")
            imgui.table_headers_row(g)
            match imgui.table_get_sort_specs(g) {
                case Some(sort_specs) => if sort_specs.specs_dirty || browser.request_sort {
                    example_asset_sort_with_sort_specs(sort_specs, browser.items[..])
                    browser.request_sort = false
                    sort_specs.specs_dirty = false
                }
                case None => {}
            }
            imgui.end_table(g)
        }
        imgui.pop_style_var(g)
    }

    io :: imgui.get_io(g)
    imgui.set_next_window_content_size(
        g,
        f32.[
            0.0,
            browser.layout_outer_padding
                + cast[f32](browser.layout_line_count) * (browser.layout_item_size.y + browser.layout_item_spacing)
        ]
    )
    if imgui.begin_child(
        g,
        "Assets",
        f32.[0.0, -imgui.get_text_line_height_with_spacing(g)],
        imgui.ImGuiChildFlags_Borders,
        imgui.ImGuiWindowFlags_NoMove | imgui.ImGuiWindowFlags_HorizontalScrollbar
    ) {
        draw_list :: imgui.get_window_draw_list(g)

        avail_width :: imgui.get_content_region_avail(g).x
        example_assets_browser_update_layout_sizes(browser, avail_width)

        // Calculate and store start position.
        start_pos := imgui.get_cursor_screen_pos(g)
        start_pos = f32.[start_pos.x + browser.layout_outer_padding, start_pos.y + browser.layout_outer_padding]
        imgui.set_cursor_screen_pos(g, start_pos)

        // Multi-select
        ms_flags := imgui.ImGuiMultiSelectFlags_ClearOnEscape | imgui.ImGuiMultiSelectFlags_ClearOnClickVoid

        /*
         * - Enable box-select (in 2D mode, so that changing box-select rectangle X1/X2 boundaries will affect clipped
         *   items)
         */
        if browser.allow_box_select {
            ms_flags |= imgui.ImGuiMultiSelectFlags_BoxSelect2d
        }

        // - Selection mode
        if browser.allow_drag_unselected {
            // Rarely used: Allows dragging an unselected item without selecting it(rarely used)
            ms_flags |= imgui.ImGuiMultiSelectFlags_SelectOnClickRelease
        }
        else if browser.allow_box_select_inside_selection {
            /*
             * Rarely used: Prevents Drag and Drop from being used on multiple-selection, but allows e.g. BoxSelect to
             * always reselect even when clicking inside an existing selection.
             */
            ms_flags |= imgui.ImGuiMultiSelectFlags_SelectOnClickAlways
        }

        /*
         * - Enable keyboard wrapping on X axis
         * (FIXME-MULTISELECT: We haven't designed/exposed a general nav wrapping api yet, so this flag is provided as a
         * courtesy to avoid doing:
         *    ImGui::NavMoveRequestTryWrapping(ImGui::GetCurrentWindow(), ImGuiNavMoveFlags_WrapX);
         * When we finish implementing a more general API for this, we will obsolete this flag in favor of the new
         * system)
         */
        ms_flags |= imgui.ImGuiMultiSelectFlags_NavWrapX

        ms_io_opt := imgui.begin_multi_select(g, ms_flags, browser.selection.base.size, cast[i32](browser.items.count))
        // Upstream reads BeginMultiSelect()'s result unchecked: it's never null after a Begin
        ms_io := ms_io_opt or_else compute[ptr[mut imgui.ImGuiMultiSelectIO]] {
                imgui.end_child(g)
                imgui.end(g)
                return void
            }

        // Use custom selection adapter: store ID in selection (recommended)
        browser.selection.base.user_data = cast[rawptr](browser)
        browser.selection.base.adapter_index_to_storage_id = example_assets_browser_index_to_storage_id
        imgui.selection_basic_storage_apply_requests(g, &browser.selection.base, ms_io)

        want_delete :: (imgui.shortcut(
            g,
            cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.Delete),
            imgui.ImGuiInputFlags_Repeat
        )
            && browser.selection.base.size > 0)
            || browser.request_delete
        item_curr_idx_to_focus :: if want_delete {
            example_selection_with_deletion_apply_deletion_pre_loop(
                &browser.selection,
                ms_io,
                cast[i32](browser.items.count)
            )
        }
        else {
            -1
        }
        browser.request_delete = false

        /*
         * Push LayoutSelectableSpacing (which is LayoutItemSpacing minus hit-spacing, if we decide to have hit gaps
         * between items)
         * Altering style ItemSpacing may seem unnecessary as we position every item using SetCursorScreenPos()...
         * But it is necessary for two reasons:
         * - Selectables use it by default to visually fill the space between two items.
         * - The vertical spacing would be measured by Clipper to calculate line height if we didn't provide it
         *   explicitly (here we do).
         */
        imgui.push_style_var(
            g,
            imgui.ImGuiStyleVar.ItemSpacing,
            f32.[browser.layout_selectable_spacing, browser.layout_selectable_spacing]
        )

        // Rendering parameters
        icon_type_overlay_colors :: u32.[0, imgui.im_col32(200, 70, 70, 255), imgui.im_col32(70, 170, 70, 255)]
        icon_bg_color :: imgui.get_color_u32_u32(g, imgui.im_col32(35, 35, 35, 220))
        icon_type_overlay_size :: f32.[4.0, 4.0]
        display_label :: browser.layout_item_size.x >= imgui.calc_text_size(g, "999").x

        column_count :: browser.layout_column_count
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, browser.layout_line_count, browser.layout_item_step.y)
        if item_curr_idx_to_focus != -1 {
            // Ensure focused item line is not clipped.
            imgui.list_clipper_include_item_by_index(&clipper, item_curr_idx_to_focus / column_count)
        }
        if ms_io.range_src_item != -1 {
            // Ensure RangeSrc item line is not clipped.
            imgui.list_clipper_include_item_by_index(&clipper, cast[i32](ms_io.range_src_item) / column_count)
        }
        loop {
            for line_idx in clipper.display_start..<clipper.display_end {
                item_min_idx_for_current_line :: line_idx * column_count
                item_max_idx_for_current_line :: min((line_idx + 1) * column_count, cast[i32](browser.items.count))
                for item_idx in item_min_idx_for_current_line..<item_max_idx_for_current_line {
                    // Bounds: the line's items are fewer than the items, and nothing removes any in the loop
                    item_at :: cast[usize](item_idx)
                    if item_at >= browser.items.count {
                        break
                    }
                    item_data :: browser.items[item_at]
                    imgui.push_id_int(g, cast[i32](item_data.id))

                    // Position item
                    pos :: f32.[
                        start_pos.x + cast[f32](item_idx % column_count) * browser.layout_item_step.x,
                        start_pos.y + cast[f32](line_idx) * browser.layout_item_step.y
                    ]
                    imgui.set_cursor_screen_pos(g, pos)

                    imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](item_idx))
                    item_is_selected := imgui.selection_basic_storage_contains(&browser.selection.base, item_data.id)
                    item_is_visible :: imgui.is_rect_visible(g, browser.layout_item_size)
                    _ = imgui.selectable(
                        g,
                        "",
                        item_is_selected,
                        imgui.ImGuiSelectableFlags_None,
                        browser.layout_item_size
                    )

                    /*
                     * Update our selection state immediately (without waiting for EndMultiSelect() requests)
                     * because we use this to alter the color of our text/icon.
                     */
                    if imgui.is_item_toggled_selection(g) {
                        item_is_selected = !item_is_selected
                    }

                    // Focus (for after deletion)
                    if item_curr_idx_to_focus == item_idx {
                        imgui.set_keyboard_focus_here(g, -1)
                    }

                    // Drag and drop
                    if imgui.begin_drag_drop_source(g) {
                        /*
                         * Create payload with full selection OR single unselected item.
                         * (the later is only possible when using ImGuiMultiSelectFlags_SelectOnClickRelease)
                         */
                        if imgui.get_drag_drop_payload(g) == null {
                            payload_items : imgui.ImGuiID[..]
                            defer array_free(&payload_items)
                            it : rawptr = null
                            id : imgui.ImGuiID = 0
                            if !item_is_selected {
                                array_add(&payload_items, item_data.id)
                            }
                            else {
                                loop {
                                    array_add(&payload_items, id)
                                }
                                while imgui.selection_basic_storage_get_next_selected_item(
                                    &browser.selection.base,
                                    &it,
                                    &id
                                )
                            }
                            _ = imgui.set_drag_drop_payload(
                                g,
                                "ASSETS_BROWSER_ITEMS",
                                if payload_items.count > 0 { cast[rawptr](&payload_items[0]) } else { null },
                                payload_items.count * size_of(imgui.ImGuiID)
                            )
                        }

                        /*
                         * Display payload content in tooltip, by extracting it from the payload data
                         * (we could read from selection, but it is more correct and reusable to read from payload)
                         */
                        match imgui.get_drag_drop_payload(g) {
                            case Some(payload) => {
                                payload_count :: payload.data_size / cast[i32](size_of(imgui.ImGuiID))
                                imgui.text(g, "% assets", payload_count)
                            }
                            case None => {}
                        }

                        imgui.end_drag_drop_source(g)
                    }

                    /*
                     * Render icon (a real app would likely display an image/thumbnail here)
                     * Because we use ImGuiMultiSelectFlags_BoxSelect2d, clipping vertical may occasionally be larger,
                     * so we coarse-clip our rendering as well.
                     */
                    if item_is_visible {
                        box_min :: f32.[pos.x - 1, pos.y - 1]
                        // Dubious
                        box_max :: f32.[
                            box_min.x + browser.layout_item_size.x + 2,
                            box_min.y + browser.layout_item_size.y + 2
                        ]
                        // Background color
                        imgui.draw_list_add_rect_filled(draw_list, box_min, box_max, icon_bg_color)
                        if browser.show_type_overlay && item_data.type_ != 0 {
                            // Bounds: a type is never negative, so the remainder is an index
                            type_col :: icon_type_overlay_colors[min(
                                cast[usize](item_data.type_) % icon_type_overlay_colors.count,
                                icon_type_overlay_colors.count - 1
                            )]
                            imgui.draw_list_add_rect_filled(
                                draw_list,
                                f32.[box_max.x - 2 - icon_type_overlay_size.x, box_min.y + 2],
                                f32.[box_max.x - 2, box_min.y + 2 + icon_type_overlay_size.y],
                                type_col
                            )
                        }
                        if display_label {
                            label_col :: imgui.get_color_u32(
                                g,
                                if item_is_selected { imgui.ImGuiCol.Text } else { imgui.ImGuiCol.TextDisabled }
                            )
                            label_buf : u8[32]
                            label :: format_to_buffer(label_buf[..], "%", item_data.id)
                            imgui.draw_list_add_text(
                                draw_list,
                                f32.[box_min.x, box_max.y - imgui.get_font_size(g)],
                                label_col,
                                label
                            )
                        }
                    }

                    imgui.pop_id(g)
                }
            }
        }
        while imgui.list_clipper_step(g, &clipper)
        imgui.list_clipper_end(g, &clipper)
        if browser.items.count == 0 {
            imgui.dummy(g, f32.[0, 0])
        }
        // ImGuiStyleVar_ItemSpacing
        imgui.pop_style_var(g)

        // Context menu
        if imgui.begin_popup_context_window(g) {
            imgui.text(g, "Selection: % items", browser.selection.base.size)
            imgui.separator(g)
            if imgui.menu_item(g, "Delete", "Del", false, browser.selection.base.size > 0) {
                browser.request_delete = true
            }
            imgui.end_popup(g)
        }

        match imgui.end_multi_select(g) {
            case Some(end_ms_io) => {
                ms_io = end_ms_io
                imgui.selection_basic_storage_apply_requests(g, &browser.selection.base, ms_io)
                if want_delete {
                    example_selection_with_deletion_apply_deletion_post_loop(
                        g,
                        &browser.selection,
                        ms_io,
                        &browser.items,
                        item_curr_idx_to_focus
                    )
                }
            }
            case None => {}
        }

        // Zooming with Ctrl+Wheel
        if imgui.is_window_appearing(g) {
            browser.zoom_wheel_accum = 0.0
        }
        if imgui.is_window_hovered(g)
            && io.mouse_wheel != 0.0
            && imgui.is_key_down(g, cast[imgui.ImGuiKey](imgui.ImGuiMod_Ctrl))
            && imgui.is_any_item_active(g) == false {
            browser.zoom_wheel_accum += io.mouse_wheel
            if abs(browser.zoom_wheel_accum) >= 1.0 {
                /*
                 * Calculate hovered item index from mouse location
                 * FIXME: Locking aiming on 'hovered_item_idx' (with a cool-down timer) would ensure zoom keeps on it.
                 */
                hovered_item_nx :: (io.mouse_pos.x - start_pos.x + browser.layout_item_spacing * 0.5)
                    / browser.layout_item_step.x
                hovered_item_ny :: (io.mouse_pos.y - start_pos.y + browser.layout_item_spacing * 0.5)
                    / browser.layout_item_step.y
                hovered_item_idx :: (cast[i32](hovered_item_ny) * browser.layout_column_count)
                    + cast[i32](hovered_item_nx)
                /*
                 * Move those 4 lines in block above for easy debugging
                 * ImGui::SetTooltip("%f,%f -> item %d", hovered_item_nx, hovered_item_ny, hovered_item_idx);
                 */

                // Zoom
                browser.icon_size *= math.power(1.1, cast[f32](cast[i32](browser.zoom_wheel_accum)))
                browser.icon_size = clamp(browser.icon_size, 16.0, 128.0)
                browser.zoom_wheel_accum -= cast[f32](cast[i32](browser.zoom_wheel_accum))
                example_assets_browser_update_layout_sizes(browser, avail_width)

                /*
                 * Manipulate scroll to that we will land at the same Y location of currently hovered item.
                 * - Calculate next frame position of item under mouse
                 * - Set new scroll position to be used in next ImGui::BeginChild() call.
                 */
                hovered_item_rel_pos_y := (cast[f32](hovered_item_idx / browser.layout_column_count)
                    + math.truncated_remainder(hovered_item_ny, 1.0))
                    * browser.layout_item_step.y
                hovered_item_rel_pos_y += imgui.get_style(g).window_padding.y
                mouse_local_y :: io.mouse_pos.y - imgui.get_window_pos(g).y
                imgui.set_scroll_y(g, hovered_item_rel_pos_y - mouse_local_y)
            }
        }
    }
    imgui.end_child(g)

    imgui.text(g, "Selected: %/% items", browser.selection.base.size, browser.items.count)
    imgui.end(g)
}

/**
 * @param assets_browser Upstream's static ExampleAssetsBrowser, made on the heap the first time; the caller frees it
 *     with free_example_assets_browser.
 */
show_example_app_assets_browser :: fn(
    g : ptr[mut imgui.ImGuiContext],
    assets_browser : ptr[mut Optional[ptr[mut ExampleAssetsBrowser]]],
    p_open : ptr[mut bool]?
) {
    imgui_demo_marker(g, 11925, "Examples/Assets Browser")
    // Upstream's static is constructed before its first use
    browser :: assets_browser^ or_else make_example_assets_browser()
    assets_browser^ = browser
    example_assets_browser_draw(g, browser, "Example: Assets Browser", p_open)
}
