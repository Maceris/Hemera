package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowTables(). DemoWindowColumns(), which it calls at the end, is in
 * demo_window_columns.hsc.
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_TABLES_PORTED :: true

// [SECTION] DemoWindowTables()

/** Upstream's local enum ContentsType in the "Borders, background" demo, named for the section here. */
TablesBordersContentsType :: enum {
    CT_Text,
    CT_FillButton,
}

/** Upstream's local enum ContentsType in the "Sizing policies" demo, named for the section here. */
TablesSizingContentsType :: enum {
    CT_ShowWidth,
    CT_ShortText,
    CT_LongText,
    CT_Button,
    CT_FillButton,
    CT_InputText,
}

/** Upstream's local enum ContentsType in the "Advanced" demo, named for the section here. */
TablesAdvancedContentsType :: enum {
    CT_Text,
    CT_Button,
    CT_SmallButton,
    CT_FillButton,
    CT_Selectable,
    CT_SelectableSpanRow,
}

/** "Borders, background"'s statics. */
DemoWindowTablesBordersBackgroundState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_RowBg,
    display_headers : bool,
    contents_type : i32 = cast[i32](TablesBordersContentsType.CT_Text),
}

/** "Resizable, stretch"'s statics. */
DemoWindowTablesResizableStretchState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_SizingStretchSame
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_BordersV
        | imgui.ImGuiTableFlags_ContextMenuInBody,
}

/** "Resizable, fixed"'s statics. */
DemoWindowTablesResizableFixedState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_SizingFixedFit
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_BordersV
        | imgui.ImGuiTableFlags_ContextMenuInBody,
}

/** "Resizable, mixed"'s statics. */
DemoWindowTablesResizableMixedState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_SizingFixedFit
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable,
}

/** "Reorderable, hideable, with headers"'s statics. */
DemoWindowTablesReorderableState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_BordersV,
}

/** "Padding"'s statics. */
DemoWindowTablesPaddingState :: struct {
    flags1               : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_BordersV,
    show_headers         : bool,
    flags2               : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_RowBg,
    cell_padding         : imgui.ImVec2          = f32.[0.0, 0.0],
    show_widget_frame_bg : bool,
    /** Mini text storage for 3x5 cells */
    text_bufs : u8[15][16],
    init : bool = true,
}

/** "Sizing policies"'s statics. */
DemoWindowTablesSizingPoliciesState :: struct {
    flags1              : imgui.ImGuiTableFlags    = imgui.ImGuiTableFlags_BordersV
        | imgui.ImGuiTableFlags_BordersOuterH
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_ContextMenuInBody,
    sizing_policy_flags : imgui.ImGuiTableFlags[4] = imgui.ImGuiTableFlags.[
        imgui.ImGuiTableFlags_SizingFixedFit,
        imgui.ImGuiTableFlags_SizingFixedSame,
        imgui.ImGuiTableFlags_SizingStretchProp,
        imgui.ImGuiTableFlags_SizingStretchSame
    ],
    flags               : imgui.ImGuiTableFlags    = imgui.ImGuiTableFlags_ScrollY
        | imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_Resizable,
    contents_type       : i32                      = cast[i32](TablesSizingContentsType.CT_ShowWidth),
    column_count        : i32                      = 3,
    text_buf            : u8[32],
}

/** "Vertical scrolling, with clipping"'s statics. */
DemoWindowTablesVerticalScrollingState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_ScrollY
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_BordersV
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable,
}

/** "Horizontal scrolling"'s statics. */
DemoWindowTablesHorizontalScrollingState :: struct {
    flags       : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_ScrollX
        | imgui.ImGuiTableFlags_ScrollY
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_BordersV
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable,
    freeze_cols : i32                   = 1,
    freeze_rows : i32                   = 1,
    flags2      : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_SizingStretchSame
        | imgui.ImGuiTableFlags_ScrollX
        | imgui.ImGuiTableFlags_ScrollY
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_ContextMenuInBody,
    inner_width : f32                   = 1000.0,
}

/** "Columns flags"'s statics. */
DemoWindowTablesColumnsFlagsState :: struct {
    column_flags : imgui.ImGuiTableColumnFlags[3] = imgui.ImGuiTableColumnFlags.[
        imgui.ImGuiTableColumnFlags_DefaultSort,
        imgui.ImGuiTableColumnFlags_None,
        imgui.ImGuiTableColumnFlags_DefaultHide
    ],
    /** Output from TableGetColumnFlags() */
    column_flags_out : imgui.ImGuiTableColumnFlags[3],
}

/** "Columns widths"'s statics. */
DemoWindowTablesColumnsWidthsState :: struct {
    flags1 : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_NoBordersInBodyUntilResize,
    flags3 : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_None,
}

/** "Outer size"'s statics. */
DemoWindowTablesOuterSizeState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_ContextMenuInBody
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_SizingFixedFit
        | imgui.ImGuiTableFlags_NoHostExtendX,
}

/** "Background color"'s statics. */
DemoWindowTablesBackgroundColorState :: struct {
    flags         : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_RowBg,
    row_bg_type   : i32                   = 1,
    row_bg_target : i32                   = 1,
    cell_bg_type  : i32                   = 1,
}

/** "Tree view"'s statics. */
DemoWindowTablesTreeViewState :: struct {
    table_flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_BordersV
        | imgui.ImGuiTableFlags_BordersOuterH
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_NoBordersInBody,
    tree_node_flags_base : imgui.ImGuiTreeNodeFlags = imgui.ImGuiTreeNodeFlags_SpanAllColumns
        | imgui.ImGuiTreeNodeFlags_DefaultOpen
        | imgui.ImGuiTreeNodeFlags_DrawLinesFull,
}

/** "Angled headers"' column names. */
TABLES_ANGLED_HEADERS_COLUMN_NAMES :: string.[
    "Track",
    "cabasa",
    "ride",
    "smash",
    "tom-hi",
    "tom-mid",
    "tom-low",
    "hihat-o",
    "hihat-c",
    "snare-s",
    "snare-c",
    "clap",
    "rim",
    "kick"
]

/** "Angled headers"' row count. */
TABLES_ANGLED_HEADERS_ROWS_COUNT :: 12

/** "Angled headers"'s statics. */
DemoWindowTablesAngledHeadersState :: struct {
    table_flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_SizingFixedFit
        | imgui.ImGuiTableFlags_ScrollX
        | imgui.ImGuiTableFlags_ScrollY
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_BordersInnerH
        | imgui.ImGuiTableFlags_Hideable
        | imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_HighlightHoveredColumn,
    column_flags : imgui.ImGuiTableColumnFlags = imgui.ImGuiTableColumnFlags_AngledHeader
        | imgui.ImGuiTableColumnFlags_WidthFixed,
    /** Dummy storage selection storage */
    bools : bool[TABLES_ANGLED_HEADERS_COLUMN_NAMES.count * TABLES_ANGLED_HEADERS_ROWS_COUNT],
    frozen_cols : i32 = 1,
    frozen_rows : i32 = 2,
}

/** "Context menus"'s statics. */
DemoWindowTablesContextMenusState :: struct {
    flags1 : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable
        | imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_ContextMenuInBody,
}

/** "Synced instances"'s statics. */
DemoWindowTablesSyncedInstancesState :: struct {
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable
        | imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_SizingFixedFit
        | imgui.ImGuiTableFlags_NoSavedSettings,
}

/** "Sorting"'s statics. */
DemoWindowTablesSortingState :: struct {
    /** The items, made the first time the demo is shown; freed with the state. */
    items : MyItem[..],
    flags : imgui.ImGuiTableFlags = imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable
        | imgui.ImGuiTableFlags_Sortable
        | imgui.ImGuiTableFlags_SortMulti
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_BordersOuter
        | imgui.ImGuiTableFlags_BordersV
        | imgui.ImGuiTableFlags_NoBordersInBody
        | imgui.ImGuiTableFlags_ScrollY,
}

/** "Advanced"'s statics. */
DemoWindowTablesAdvancedState :: struct {
    flags              : imgui.ImGuiTableFlags       = imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable
        | imgui.ImGuiTableFlags_Sortable
        | imgui.ImGuiTableFlags_SortMulti
        | imgui.ImGuiTableFlags_RowBg
        | imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_NoBordersInBody
        | imgui.ImGuiTableFlags_ScrollX
        | imgui.ImGuiTableFlags_ScrollY
        | imgui.ImGuiTableFlags_SizingFixedFit,
    columns_base_flags : imgui.ImGuiTableColumnFlags = imgui.ImGuiTableColumnFlags_None,
    contents_type      : i32                         = cast[i32](TablesAdvancedContentsType.CT_SelectableSpanRow),
    freeze_cols        : i32                         = 1,
    freeze_rows        : i32                         = 1,
    items_count        : i32                         = cast[i32](TABLES_TEMPLATE_ITEMS_NAMES.count) * 2,
    /**
     * Upstream's initial value is ImVec2(0.0f, TEXT_BASE_HEIGHT * 12): outer_size_value_init sets it the first time.
     */
    outer_size_value : imgui.ImVec2,
    outer_size_value_init : bool,
    /** Auto */
    row_min_height : f32 = 0.0,
    /** Auto-extend */
    inner_width_with_scroll : f32  = 0.0,
    outer_size_enabled      : bool = true,
    show_headers            : bool = true,
    show_wrapped_text       : bool,
    // static ImGuiTextFilter filter;
    items              : MyItem[..],
    selection          : i32[..],
    items_need_sort    : bool,
    show_debug_details : bool,
}

/** DemoWindowTables's statics. */
DemoWindowTablesState :: struct {
    disable_indent       : bool,
    borders_background   : DemoWindowTablesBordersBackgroundState,
    resizable_stretch    : DemoWindowTablesResizableStretchState,
    resizable_fixed      : DemoWindowTablesResizableFixedState,
    resizable_mixed      : DemoWindowTablesResizableMixedState,
    reorderable          : DemoWindowTablesReorderableState,
    padding              : DemoWindowTablesPaddingState,
    sizing_policies      : DemoWindowTablesSizingPoliciesState,
    vertical_scrolling   : DemoWindowTablesVerticalScrollingState,
    horizontal_scrolling : DemoWindowTablesHorizontalScrollingState,
    columns_flags        : DemoWindowTablesColumnsFlagsState,
    columns_widths       : DemoWindowTablesColumnsWidthsState,
    outer_size           : DemoWindowTablesOuterSizeState,
    background_color     : DemoWindowTablesBackgroundColorState,
    tree_view            : DemoWindowTablesTreeViewState,
    /** "Item width"'s static dummy_f */
    item_width_dummy_f : f32 = 0.0,
    /** "Custom headers"' static column_selected: dummy entire-column selection storage */
    custom_headers_column_selected : bool[3],
    angled_headers                 : DemoWindowTablesAngledHeadersState,
    context_menus                  : DemoWindowTablesContextMenusState,
    synced_instances               : DemoWindowTablesSyncedInstancesState,
    sorting                        : DemoWindowTablesSortingState,
    advanced                       : DemoWindowTablesAdvancedState,
    /** DemoWindowColumns's statics */
    demo_window_columns : DemoWindowColumnsState,
}

/** Frees what the state holds on the heap: the item lists of "Sorting" and "Advanced". */
free_demo_window_tables_state :: fn(state : ptr[mut DemoWindowTablesState]) {
    array_free(&state.sorting.items)
    array_free(&state.advanced.items)
    array_free(&state.advanced.selection)
}

/** "Tree view"'s simple storage to output a dummy file-system. */
MyTreeNode :: struct {
    name        : string,
    type_       : string,
    size        : i32,
    child_idx   : i32,
    child_count : i32,
}

/*
 * MyTreeNode::DisplayNode. Upstream reads the static tree_node_flags_base and compares the node's address with
 * all_nodes[0]'s: here the flags are a parameter, and the node is its index in all_nodes, since a pointer into a
 * constant can't be handed out.
 */
my_tree_node_display_node :: fn(
    g : ptr[mut imgui.ImGuiContext],
    node_n : i32,
    all_nodes : MyTreeNode[],
    tree_node_flags_base : imgui.ImGuiTreeNodeFlags
) {
    // Bounds: the nodes' child indices stay inside the table, which the checks can't see through a constant
    if node_n < 0 || cast[usize](node_n) >= all_nodes.count {
        return void
    }
    node :: all_nodes[cast[usize](node_n)]
    imgui.table_next_row(g)
    _ = imgui.table_next_column(g)
    is_folder :: node.child_count > 0

    node_flags := tree_node_flags_base
    if node_n != 0 {
        // Only demonstrate this on the root node.
        node_flags &= ~imgui.ImGuiTreeNodeFlags_LabelSpanAllColumns
    }

    if is_folder {
        open :: imgui.tree_node_ex(g, node.name, node_flags)
        if (node_flags & imgui.ImGuiTreeNodeFlags_LabelSpanAllColumns) == 0 {
            _ = imgui.table_next_column(g)
            imgui.text_disabled(g, "--")
            _ = imgui.table_next_column(g)
            imgui.text_unformatted(g, node.type_)
        }
        if open {
            for child_n in 0..<node.child_count {
                my_tree_node_display_node(g, node.child_idx + child_n, all_nodes, tree_node_flags_base)
            }
            imgui.tree_pop(g)
        }
    }
    else {
        _ = imgui.tree_node_ex(
            g,
            node.name,
            node_flags
                | imgui.ImGuiTreeNodeFlags_Leaf
                | imgui.ImGuiTreeNodeFlags_Bullet
                | imgui.ImGuiTreeNodeFlags_NoTreePushOnOpen
        )
        _ = imgui.table_next_column(g)
        imgui.text(g, "%", node.size)
        _ = imgui.table_next_column(g)
        imgui.text_unformatted(g, node.type_)
    }
}

/** "Tree view"'s static nodes. */
TABLES_TREE_VIEW_NODES :: MyTreeNode.[
    MyTreeNode.{"Root with Long Name", "Folder", -1, 1, 3}, // 0
    MyTreeNode.{"Music", "Folder", -1, 4, 2}, // 1
    MyTreeNode.{"Textures", "Folder", -1, 6, 3}, // 2
    MyTreeNode.{"desktop.ini", "System file", 1024, -1, -1}, // 3
    MyTreeNode.{"File1_a.wav", "Audio file", 123000, -1, -1}, // 4
    MyTreeNode.{"File1_b.wav", "Audio file", 456000, -1, -1}, // 5
    MyTreeNode.{"Image001.png", "Image file", 203128, -1, -1}, // 6
    MyTreeNode.{"Copy of Image001.png", "Image file", 203256, -1, -1}, // 7
    MyTreeNode.{"Copy of Image001 (Final2).png", "Image file", 203512, -1, -1} // 8
]

/*
 * Demonstrate using Sorting facilities
 * This is a simplified version of the "Advanced" example, where we mostly focus on the code necessary to handle
 * sorting. Note that the "Advanced" example also showcase manually triggering a sort (e.g. if item quantities have been
 * modified)
 */
TABLES_TEMPLATE_ITEMS_NAMES :: string.[
    "Banana",
    "Apple",
    "Cherry",
    "Watermelon",
    "Grapefruit",
    "Strawberry",
    "Mango",
    "Kiwi",
    "Orange",
    "Pineapple",
    "Blueberry",
    "Plum",
    "Coconut",
    "Pear",
    "Apricot"
]

/** "Advanced"'s contents_type_names. */
TABLES_ADVANCED_CONTENTS_TYPE_NAMES :: string.[
    "Text",
    "Button",
    "SmallButton",
    "FillButton",
    "Selectable",
    "Selectable (span row)"
]

demo_window_tables :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowTablesState]) {
    // ImGui::SetNextItemOpen(true, ImGuiCond_Once);
    if !imgui.collapsing_header(g, "Tables & Columns") {
        return void
    }

    // Using those as a base value to create width/height that are factor of the size of our font
    TEXT_BASE_WIDTH :: imgui.calc_text_size(g, "A").x
    TEXT_BASE_HEIGHT :: imgui.get_text_line_height_with_spacing(g)

    imgui.push_id(g, "Tables")

    open_action := -1
    if imgui.button(g, "Expand all") {
        open_action = 1
    }
    imgui.same_line(g)
    if imgui.button(g, "Collapse all") {
        open_action = 0
    }
    imgui.same_line(g)

    // Options
    _ = imgui.checkbox(g, "Disable tree indentation", &state.disable_indent)
    imgui.same_line(g)
    help_marker(g, "Disable the indenting of tree nodes so demo tables can use the full window width.")
    imgui.separator(g)
    if state.disable_indent {
        imgui.push_style_var_float(g, imgui.ImGuiStyleVar.IndentSpacing, 0.0)
    }

    /*
     * About Styling of tables
     * Most settings are configured on a per-table basis via the flags passed to BeginTable() and TableSetupColumns
     * APIs. There are however a few settings that are shared and part of the ImGuiStyle structure:
     *   style.CellPadding                          // Padding within each cell
     *   style.Colors[ImGuiCol_TableHeaderBg]       // Table header background
     *   style.Colors[ImGuiCol_TableBorderStrong]   // Table outer and header borders
     *   style.Colors[ImGuiCol_TableBorderLight]    // Table inner borders
     *   style.Colors[ImGuiCol_TableRowBg]          // Table row background when ImGuiTableFlags_RowBg is enabled
     *                                              // (even rows)
     *   style.Colors[ImGuiCol_TableRowBgAlt]       // Table row background when ImGuiTableFlags_RowBg is enabled
     *                                              // (odd rows)
     */

    // Demos
    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Basic") {
        imgui_demo_marker(g, 6133, "Tables/Basic")
        /*
         * Here we will showcase three different ways to output a table.
         * They are very simple variations of the same thing!
         */

        /*
         * [Method 1] Using TableNextRow() to create a new row, and TableSetColumnIndex() to select the column.
         * In many situations, this is the most flexible and easy to use pattern.
         */
        help_marker(g, "Using TableNextRow() + calling TableSetColumnIndex() _before_ each cell, in a loop.")
        if imgui.begin_table(g, "table1", 3) {
            for row in 0..<cast[i32](4) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "Row % Column %", row, column)
                }
            }
            imgui.end_table(g)
        }

        /*
         * [Method 2] Using TableNextColumn() called multiple times, instead of using a for loop +
         * TableSetColumnIndex(). This is generally more convenient when you have code manually submitting the contents
         * of each column.
         */
        help_marker(g, "Using TableNextRow() + calling TableNextColumn() _before_ each cell, manually.")
        if imgui.begin_table(g, "table2", 3) {
            for row in 0..<cast[i32](4) {
                imgui.table_next_row(g)
                _ = imgui.table_next_column(g)
                imgui.text(g, "Row %", row)
                _ = imgui.table_next_column(g)
                imgui.text(g, "Some contents")
                _ = imgui.table_next_column(g)
                imgui.text(g, "123.456")
            }
            imgui.end_table(g)
        }

        /*
         * [Method 3] We call TableNextColumn() _before_ each cell. We never call TableNextRow(),
         * as TableNextColumn() will automatically wrap around and create new rows as needed.
         * This is generally more convenient when your cells all contains the same type of data.
         */
        help_marker(
            g,
            "Only using TableNextColumn(), which tends to be convenient for tables where every cell contains "
                + "the same type of contents.\n This is also more similar to the old NextColumn() function of the "
                + "Columns API, and provided to facilitate the Columns->Tables API transition."
        )
        if imgui.begin_table(g, "table3", 3) {
            for item in 0..<14 {
                _ = imgui.table_next_column(g)
                imgui.text(g, "Item %", item)
            }
            imgui.end_table(g)
        }

        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Borders, background") {
        imgui_demo_marker(g, 6196, "Tables/Borders, background")
        // Expose a few Borders related flags interactively
        s :: &state.borders_background
        CT_Text :: cast[i32](TablesBordersContentsType.CT_Text)
        CT_FillButton :: cast[i32](TablesBordersContentsType.CT_FillButton)

        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_RowBg", &s.flags, imgui.ImGuiTableFlags_RowBg)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Borders", &s.flags, imgui.ImGuiTableFlags_Borders)
        imgui.same_line(g)
        help_marker(
            g,
            "ImGuiTableFlags_Borders\n = ImGuiTableFlags_BordersInnerV\n | ImGuiTableFlags_BordersOuterV\n | ImGuiTableFlags_BordersInnerH\n | ImGuiTableFlags_BordersOuterH"
        )
        imgui.indent(g)

        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersH", &s.flags, imgui.ImGuiTableFlags_BordersH)
        imgui.indent(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersOuterH", &s.flags, imgui.ImGuiTableFlags_BordersOuterH)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersInnerH", &s.flags, imgui.ImGuiTableFlags_BordersInnerH)
        imgui.unindent(g)

        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersV", &s.flags, imgui.ImGuiTableFlags_BordersV)
        imgui.indent(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersOuterV", &s.flags, imgui.ImGuiTableFlags_BordersOuterV)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersInnerV", &s.flags, imgui.ImGuiTableFlags_BordersInnerV)
        imgui.unindent(g)

        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersOuter", &s.flags, imgui.ImGuiTableFlags_BordersOuter)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersInner", &s.flags, imgui.ImGuiTableFlags_BordersInner)
        imgui.unindent(g)

        imgui.align_text_to_frame_padding(g)
        imgui.text(g, "Cell contents:")
        imgui.same_line(g)
        _ = imgui.radio_button(g, "Text", &s.contents_type, CT_Text)
        imgui.same_line(g)
        _ = imgui.radio_button(g, "FillButton", &s.contents_type, CT_FillButton)
        _ = imgui.checkbox(g, "Display headers", &s.display_headers)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_PadOuterX", &s.flags, imgui.ImGuiTableFlags_PadOuterX)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoBordersInBody", &s.flags, imgui.ImGuiTableFlags_NoBordersInBody)
        imgui.same_line(g)
        help_marker(g, "Disable vertical borders in columns Body (borders will always appear in Headers)")
        pop_style_compact(g)

        if imgui.begin_table(g, "table1", 3, s.flags) {
            /*
             * Display headers so we can inspect their interaction with borders
             * (Headers are not the main purpose of this section of the demo, so we are not elaborating on them now. See
             * other sections for details)
             */
            if s.display_headers {
                imgui.table_setup_column(g, "One")
                imgui.table_setup_column(g, "Two")
                imgui.table_setup_column(g, "Three")
                imgui.table_headers_row(g)
            }

            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    buf : u8[32]
                    label :: format_to_buffer(buf[..], "Hello %,%", column, row)
                    if s.contents_type == CT_Text {
                        imgui.text_unformatted(g, label)
                    }
                    else if s.contents_type == CT_FillButton {
                        _ = imgui.button(g, label, f32.[-imgui.FLT_MIN, 0.0])
                    }
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Resizable, stretch") {
        imgui_demo_marker(g, 6268, "Tables/Resizable, stretch")
        /*
         * By default, if we don't enable ScrollX the sizing policy for each column is "Stretch"
         * All columns maintain a sizing weight, and they will occupy all available width.
         */
        s :: &state.resizable_stretch
        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersV", &s.flags, imgui.ImGuiTableFlags_BordersV)
        imgui.same_line(g)
        help_marker(
            g,
            "Using the _Resizable flag automatically enables the _BordersInnerV flag as well, "
                + "this is why the resize borders are still showing when unchecking this."
        )
        pop_style_compact(g)

        if imgui.begin_table(g, "table1", 3, s.flags) {
            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "Hello %,%", column, row)
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Resizable, fixed") {
        imgui_demo_marker(g, 6300, "Tables/Resizable, fixed")
        /*
         * Here we use ImGuiTableFlags_SizingFixedFit (even though _ScrollX is not set)
         * So columns will adopt the "Fixed" policy and will maintain a fixed width regardless of the whole available
         * width (unless table is small) If there is not enough available width to fit all columns, they will however be
         * resized down. FIXME-TABLE: Providing a stretch-on-init would make sense especially for tables which don't
         * have saved settings
         */
        help_marker(
            g,
            "Using _Resizable + _SizingFixedFit flags.\n"
                + "Fixed-width columns generally makes more sense if you want to use horizontal scrolling.\n\n"
                + "Double-click a column border to auto-fit the column to its contents."
        )
        push_style_compact(g)
        s :: &state.resizable_fixed
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoHostExtendX", &s.flags, imgui.ImGuiTableFlags_NoHostExtendX)
        pop_style_compact(g)

        if imgui.begin_table(g, "table1", 3, s.flags) {
            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "Hello %,%", column, row)
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Resizable, mixed") {
        imgui_demo_marker(g, 6334, "Tables/Resizable, mixed")
        help_marker(
            g,
            "Using TableSetupColumn() to alter resizing policy on a per-column basis.\n\n"
                + "When combining Fixed and Stretch columns, generally you only want one, maybe two trailing columns to use _WidthStretch."
        )
        s :: &state.resizable_mixed

        if imgui.begin_table(g, "table1", 3, s.flags) {
            imgui.table_setup_column(g, "AAA", imgui.ImGuiTableColumnFlags_WidthFixed)
            imgui.table_setup_column(g, "BBB", imgui.ImGuiTableColumnFlags_WidthFixed)
            imgui.table_setup_column(g, "CCC", imgui.ImGuiTableColumnFlags_WidthStretch)
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "% %,%", if column == 2 { "Stretch" } else { "Fixed" }, column, row)
                }
            }
            imgui.end_table(g)
        }
        if imgui.begin_table(g, "table2", 6, s.flags) {
            imgui.table_setup_column(g, "AAA", imgui.ImGuiTableColumnFlags_WidthFixed)
            imgui.table_setup_column(g, "BBB", imgui.ImGuiTableColumnFlags_WidthFixed)
            imgui.table_setup_column(
                g,
                "CCC",
                imgui.ImGuiTableColumnFlags_WidthFixed | imgui.ImGuiTableColumnFlags_DefaultHide
            )
            imgui.table_setup_column(g, "DDD", imgui.ImGuiTableColumnFlags_WidthStretch)
            imgui.table_setup_column(g, "EEE", imgui.ImGuiTableColumnFlags_WidthStretch)
            imgui.table_setup_column(
                g,
                "FFF",
                imgui.ImGuiTableColumnFlags_WidthStretch | imgui.ImGuiTableColumnFlags_DefaultHide
            )
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](6) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "% %,%", if column >= 3 { "Stretch" } else { "Fixed" }, column, row)
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Reorderable, hideable, with headers") {
        imgui_demo_marker(g, 6384, "Tables/Reorderable, hideable, with headers")
        help_marker(
            g,
            "Click and drag column headers to reorder columns.\n\n" + "Right-click on a header to open a context menu."
        )
        s :: &state.reorderable
        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Reorderable", &s.flags, imgui.ImGuiTableFlags_Reorderable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Hideable", &s.flags, imgui.ImGuiTableFlags_Hideable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoBordersInBody", &s.flags, imgui.ImGuiTableFlags_NoBordersInBody)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTableFlags_NoBordersInBodyUntilResize",
            &s.flags,
            imgui.ImGuiTableFlags_NoBordersInBodyUntilResize
        )
        imgui.same_line(g)
        help_marker(
            g,
            "Disable vertical borders in columns Body until hovered for resize (borders will always appear in Headers)"
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTableFlags_HighlightHoveredColumn",
            &s.flags,
            imgui.ImGuiTableFlags_HighlightHoveredColumn
        )
        pop_style_compact(g)

        if imgui.begin_table(g, "table1", 3, s.flags) {
            /*
             * Submit columns name with TableSetupColumn() and call TableHeadersRow() to create a row with a header in
             * each column. (Later we will show how TableSetupColumn() has other uses, optional flags, sizing weight
             * etc.)
             */
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "Two")
            imgui.table_setup_column(g, "Three")
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](6) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "Hello %,%", column, row)
                }
            }
            imgui.end_table(g)
        }

        /*
         * Use outer_size.x == 0.0f instead of default to make the table as tight as possible
         * (only valid when no scrolling and no stretch column)
         */
        if imgui.begin_table(g, "table2", 3, s.flags | imgui.ImGuiTableFlags_SizingFixedFit, f32.[0.0, 0.0]) {
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "Two")
            imgui.table_setup_column(g, "Three")
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](6) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "Fixed %,%", column, row)
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Padding") {
        imgui_demo_marker(g, 6444, "Tables/Padding")
        /*
         * First example: showcase use of padding flags and effect of BorderOuterV/BorderInnerV on X padding.
         * We don't expose BorderOuterH/BorderInnerH here because they have no effect on X padding.
         */
        help_marker(
            g,
            "We often want outer padding activated when any using features which makes the edges of a column visible:\n"
                + "e.g.:\n"
                + "- BorderOuterV\n"
                + "- any form of row selection\n"
                + "Because of this, activating BorderOuterV sets the default to PadOuterX. "
                + "Using PadOuterX or NoPadOuterX you can override the default.\n\n"
                + "Actual padding values are using style.CellPadding.\n\n"
                + "In this demo we don't show horizontal borders to emphasize how they don't affect default horizontal padding."
        )
        s :: &state.padding

        imgui.push_id(g, "flags1")
        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_PadOuterX", &s.flags1, imgui.ImGuiTableFlags_PadOuterX)
        imgui.same_line(g)
        help_marker(g, "Enable outer-most padding (default if ImGuiTableFlags_BordersOuterV is set)")
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoPadOuterX", &s.flags1, imgui.ImGuiTableFlags_NoPadOuterX)
        imgui.same_line(g)
        help_marker(g, "Disable outer-most padding (default if ImGuiTableFlags_BordersOuterV is not set)")
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoPadInnerX", &s.flags1, imgui.ImGuiTableFlags_NoPadInnerX)
        imgui.same_line(g)
        help_marker(
            g,
            "Disable inner padding between columns (double inner padding if BordersOuterV is on, single inner padding if BordersOuterV is off)"
        )
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersOuterV", &s.flags1, imgui.ImGuiTableFlags_BordersOuterV)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersInnerV", &s.flags1, imgui.ImGuiTableFlags_BordersInnerV)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersH", &s.flags1, imgui.ImGuiTableFlags_BordersH)
        _ = imgui.checkbox(g, "show_headers", &s.show_headers)
        pop_style_compact(g)
        imgui.pop_id(g)

        if imgui.begin_table(g, "table_padding", 3, s.flags1) {
            if s.show_headers {
                imgui.table_setup_column(g, "One")
                imgui.table_setup_column(g, "Two")
                imgui.table_setup_column(g, "Three")
                imgui.table_headers_row(g)
            }

            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_set_column_index(g, column)
                    if row == 0 {
                        imgui.text(g, "Avail %{.2}", imgui.get_content_region_avail(g).x)
                    }
                    else {
                        buf : u8[32]
                        label :: format_to_buffer(buf[..], "Hello %,%", column, row)
                        _ = imgui.button(g, label, f32.[-imgui.FLT_MIN, 0.0])
                    }
                    /*
                     * if (ImGui::TableGetColumnFlags() & ImGuiTableColumnFlags_IsHovered)
                     *     ImGui::TableSetBgColor(ImGuiTableBgTarget_CellBg, IM_COL32(0, 100, 0, 255));
                     */
                }
            }
            imgui.end_table(g)
        }

        /*
         * Second example: set style.CellPadding to (0.0) or a custom value.
         * FIXME-TABLE: Vertical border effectively not displayed the same way as horizontal one...
         */
        help_marker(g, "Setting style.CellPadding to (0,0) or a custom value.")

        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Borders", &s.flags2, imgui.ImGuiTableFlags_Borders)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersH", &s.flags2, imgui.ImGuiTableFlags_BordersH)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersV", &s.flags2, imgui.ImGuiTableFlags_BordersV)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersInner", &s.flags2, imgui.ImGuiTableFlags_BordersInner)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersOuter", &s.flags2, imgui.ImGuiTableFlags_BordersOuter)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_RowBg", &s.flags2, imgui.ImGuiTableFlags_RowBg)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags2, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox(g, "show_widget_frame_bg", &s.show_widget_frame_bg)
        _ = imgui.slider_float2(g, "CellPadding", &s.cell_padding, 0.0, 10.0, "%{.0}")
        pop_style_compact(g)

        imgui.push_style_var(g, imgui.ImGuiStyleVar.CellPadding, s.cell_padding)
        if imgui.begin_table(g, "table_padding_2", 3, s.flags2) {
            if s.show_widget_frame_bg {
                imgui.push_style_var_float(g, imgui.ImGuiStyleVar.FrameRounding, 0.0)
            }
            else {
                imgui.push_style_color_u32(g, imgui.ImGuiCol.FrameBg, 0)
            }
            for cell in 0..<cast[i32](3 * 5) {
                _ = imgui.table_next_column(g)
                if s.init {
                    _ = format_to_buffer(s.text_bufs[cell][..], "edit me")
                }
                imgui.set_next_item_width(g, -imgui.FLT_MIN)
                imgui.push_id_int(g, cell)
                _ = imgui.input_text(g, "##cell", s.text_bufs[cell][..])
                imgui.pop_id(g)
            }
            if s.show_widget_frame_bg {
                imgui.pop_style_var(g)
            }
            else {
                imgui.pop_style_color(g)
            }
            s.init = false
            imgui.end_table(g)
        }
        imgui.pop_style_var(g)

        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Sizing policies") {
        imgui_demo_marker(g, 6561, "Tables/Explicit widths")
        s :: &state.sizing_policies
        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags1, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoHostExtendX", &s.flags1, imgui.ImGuiTableFlags_NoHostExtendX)
        pop_style_compact(g)

        for table_n in 0..<4 {
            imgui.push_id_int(g, cast[i32](table_n))
            imgui.set_next_item_width(g, TEXT_BASE_WIDTH * 30)
            edit_table_sizing_flags(g, &s.sizing_policy_flags[table_n])

            /*
             * To make it easier to understand the different sizing policy,
             * For each policy: we display one table where the columns have equal contents width,
             * and one where the columns have different contents width.
             */
            if imgui.begin_table(g, "table1", 3, s.sizing_policy_flags[table_n] | s.flags1) {
                for row in 0..<cast[i32](3) {
                    imgui.table_next_row(g)
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "Oh dear")
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "Oh dear")
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "Oh dear")
                }
                imgui.end_table(g)
            }
            if imgui.begin_table(g, "table2", 3, s.sizing_policy_flags[table_n] | s.flags1) {
                for row in 0..<cast[i32](3) {
                    imgui.table_next_row(g)
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "AAAA")
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "BBBBBBBB")
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "CCCCCCCCCCCC")
                }
                imgui.end_table(g)
            }
            imgui.pop_id(g)
        }

        imgui.spacing(g)
        imgui.text_unformatted(g, "Advanced")
        imgui.same_line(g)
        help_marker(
            g,
            "This section allows you to interact and see the effect of various sizing policies "
                + "depending on whether Scroll is enabled and the contents of your columns."
        )

        push_style_compact(g)
        imgui.push_id(g, "Advanced")
        imgui.push_item_width(g, TEXT_BASE_WIDTH * 30)
        edit_table_sizing_flags(g, &s.flags)
        _ = imgui.combo(
            g,
            "Contents",
            &s.contents_type,
            "Show width\0Short Text\0Long Text\0Button\0Fill Button\0InputText\0"
        )
        if s.contents_type == cast[i32](TablesSizingContentsType.CT_FillButton) {
            imgui.same_line(g)
            help_marker(
                g,
                "Be mindful that using right-alignment (e.g. size.x = -FLT_MIN) creates a feedback loop "
                    + "where contents width can feed into auto-column width can feed into contents width."
            )
        }
        _ = imgui.drag_int(g, "Columns", &s.column_count, 0.1, 1, 64, "%", imgui.ImGuiSliderFlags_AlwaysClamp)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_PreciseWidths", &s.flags, imgui.ImGuiTableFlags_PreciseWidths)
        imgui.same_line(g)
        help_marker(
            g,
            "Disable distributing remainder width to stretched columns (width allocation on a 100-wide table with 3 columns: Without this flag: 33,33,34. With this flag: 33,33,33). With larger number of columns, resizing will appear to be less smooth."
        )
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollX", &s.flags, imgui.ImGuiTableFlags_ScrollX)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollY", &s.flags, imgui.ImGuiTableFlags_ScrollY)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoClip", &s.flags, imgui.ImGuiTableFlags_NoClip)
        imgui.pop_item_width(g)
        imgui.pop_id(g)
        pop_style_compact(g)

        if imgui.begin_table(g, "table2", s.column_count, s.flags, f32.[0.0, TEXT_BASE_HEIGHT * 7]) {
            for cell in 0..<10 * s.column_count {
                _ = imgui.table_next_column(g)
                column :: imgui.table_get_column_index(g)
                row :: imgui.table_get_row_index(g)

                imgui.push_id_int(g, cell)
                label_buf : u8[32]
                label :: format_to_buffer(label_buf[..], "Hello %,%", column, row)
                /*
                 * Hemera: `match cast[TablesSizingContentsType](s.contents_type) {` doesn't parse (E3009), so it's
                 * bound first
                 */
                contents_type :: cast[TablesSizingContentsType](s.contents_type)
                match contents_type {
                    case .CT_ShortText => imgui.text_unformatted(g, label)
                    case .CT_LongText => {
                        imgui.text(
                            g,
                            "Some % text %,%\nOver two lines..",
                            if column == 0 { "long" } else { "longeeer" },
                            column,
                            row
                        )
                    }
                    case .CT_ShowWidth => imgui.text(g, "W: %{.1}", imgui.get_content_region_avail(g).x)
                    case .CT_Button => _ = imgui.button(g, label)
                    case .CT_FillButton => _ = imgui.button(g, label, f32.[-imgui.FLT_MIN, 0.0])
                    case .CT_InputText => {
                        imgui.set_next_item_width(g, -imgui.FLT_MIN)
                        _ = imgui.input_text(g, "##", s.text_buf[..])
                    }
                }
                imgui.pop_id(g)
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Vertical scrolling, with clipping") {
        imgui_demo_marker(g, 6670, "Tables/Vertical scrolling, with clipping")
        help_marker(
            g,
            "Here we activate ScrollY, which will create a child window container to allow hosting scrollable contents.\n\n"
                + "We also demonstrate using ImGuiListClipper to virtualize the submission of many items."
        )
        s :: &state.vertical_scrolling

        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollY", &s.flags, imgui.ImGuiTableFlags_ScrollY)
        pop_style_compact(g)

        /*
         * When using ScrollX or ScrollY we need to specify a size for our table container!
         * Otherwise by default the table will fit all available space, like a BeginChild() call.
         */
        outer_size :: f32.[0.0, TEXT_BASE_HEIGHT * 8]
        if imgui.begin_table(g, "table_scrolly", 3, s.flags, outer_size) {
            // Make top row always visible
            imgui.table_setup_scroll_freeze(g, 0, 1)
            imgui.table_setup_column(g, "One", imgui.ImGuiTableColumnFlags_None)
            imgui.table_setup_column(g, "Two", imgui.ImGuiTableColumnFlags_None)
            imgui.table_setup_column(g, "Three", imgui.ImGuiTableColumnFlags_None)
            imgui.table_headers_row(g)

            // Demonstrate using clipper for large vertical lists
            clipper := imgui.ImGuiListClipper.{}
            imgui.list_clipper_begin(g, &clipper, 1000)
            loop {
                for row in clipper.display_start..<clipper.display_end {
                    imgui.table_next_row(g)
                    for column in 0..<cast[i32](3) {
                        _ = imgui.table_set_column_index(g, column)
                        imgui.text(g, "Hello %,%", column, row)
                    }
                }
            }
            while imgui.list_clipper_step(g, &clipper)
            imgui.free_list_clipper(g, &clipper)
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Horizontal scrolling") {
        imgui_demo_marker(g, 6715, "Tables/Horizontal scrolling")
        help_marker(
            g,
            "When ScrollX is enabled, the default sizing policy becomes ImGuiTableFlags_SizingFixedFit, "
                + "as automatically stretching columns doesn't make much sense with horizontal scrolling.\n\n"
                + "Also note that as of the current version, you will almost always want to enable ScrollY along with ScrollX, "
                + "because the container window won't automatically extend vertically to fix contents "
                + "(this may be improved in future versions)."
        )
        s :: &state.horizontal_scrolling

        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollX", &s.flags, imgui.ImGuiTableFlags_ScrollX)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollY", &s.flags, imgui.ImGuiTableFlags_ScrollY)
        imgui.set_next_item_width(g, imgui.get_frame_height(g))
        _ = imgui.drag_int(g, "freeze_cols", &s.freeze_cols, 0.2, 0, 9, "%", imgui.ImGuiSliderFlags_NoInput)
        imgui.set_next_item_width(g, imgui.get_frame_height(g))
        _ = imgui.drag_int(g, "freeze_rows", &s.freeze_rows, 0.2, 0, 9, "%", imgui.ImGuiSliderFlags_NoInput)
        pop_style_compact(g)

        /*
         * When using ScrollX or ScrollY we need to specify a size for our table container!
         * Otherwise by default the table will fit all available space, like a BeginChild() call.
         */
        outer_size :: f32.[0.0, TEXT_BASE_HEIGHT * 8]
        if imgui.begin_table(g, "table_scrollx", 7, s.flags, outer_size) {
            imgui.table_setup_scroll_freeze(g, s.freeze_cols, s.freeze_rows)
            // Make the first column not hideable to match our use of TableSetupScrollFreeze()
            imgui.table_setup_column(g, "Line #", imgui.ImGuiTableColumnFlags_NoHide)
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "Two")
            imgui.table_setup_column(g, "Three")
            imgui.table_setup_column(g, "Four")
            imgui.table_setup_column(g, "Five")
            imgui.table_setup_column(g, "Six")
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](20) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](7) {
                    /*
                     * Both TableNextColumn() and TableSetColumnIndex() return true when a column is visible or
                     * performing width measurement. Because here we know that:
                     * - A) all our columns are contributing the same to row height
                     * - B) column 0 is always visible,
                     * We only always submit this one column and can skip others.
                     * More advanced per-column clipping behaviors may benefit from polling the status flags via
                     * TableGetColumnFlags().
                     */
                    if !imgui.table_set_column_index(g, column) && column > 0 {
                        continue
                    }
                    if column == 0 {
                        imgui.text(g, "Line %", row)
                    }
                    else {
                        imgui.text(g, "Hello world %,%", column, row)
                    }
                }
            }
            imgui.end_table(g)
        }

        imgui.spacing(g)
        imgui.text_unformatted(g, "Stretch + ScrollX")
        imgui.same_line(g)
        help_marker(
            g,
            "Showcase using Stretch columns + ScrollX together: "
                + "this is rather unusual and only makes sense when specifying an 'inner_width' for the table!\n"
                + "Without an explicit value, inner_width is == outer_size.x and therefore using Stretch columns "
                + "along with ScrollX doesn't make sense."
        )
        push_style_compact(g)
        imgui.push_id(g, "flags3")
        imgui.push_item_width(g, TEXT_BASE_WIDTH * 30)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollX", &s.flags2, imgui.ImGuiTableFlags_ScrollX)
        _ = imgui.drag_float(g, "inner_width", &s.inner_width, 1.0, 0.0, imgui.FLT_MAX, "%{.1}")
        imgui.pop_item_width(g)
        imgui.pop_id(g)
        pop_style_compact(g)
        if imgui.begin_table(g, "table2", 7, s.flags2, outer_size, s.inner_width) {
            for cell in 0..<cast[i32](20 * 7) {
                _ = imgui.table_next_column(g)
                imgui.text(g, "Hello world %,%", imgui.table_get_column_index(g), imgui.table_get_row_index(g))
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Columns flags") {
        imgui_demo_marker(g, 6806, "Tables/Columns flags")
        // Create a first table just to show all the options/flags we want to make visible in our example!
        column_count :: 3
        column_names :: string.["One", "Two", "Three"]
        s :: &state.columns_flags

        if imgui.begin_table(g, "table_columns_flags_checkboxes", column_count, imgui.ImGuiTableFlags_None) {
            push_style_compact(g)
            for column in 0..<cast[i32](column_count) {
                _ = imgui.table_next_column(g)
                imgui.push_id_int(g, column)
                // FIXME-TABLE: Workaround for wrong text baseline propagation across columns
                imgui.align_text_to_frame_padding(g)
                imgui.text(g, "'%'", column_names[column])
                imgui.spacing(g)
                imgui.text(g, "Input flags:")
                edit_table_columns_flags(g, &s.column_flags[column])
                imgui.spacing(g)
                imgui.text(g, "Output flags:")
                imgui.begin_disabled(g)
                show_table_columns_status_flags(g, s.column_flags_out[column])
                imgui.end_disabled(g)
                imgui.pop_id(g)
            }
            pop_style_compact(g)
            imgui.end_table(g)
        }

        /*
         * Create the real table we care about for the example!
         * We use a scrolling table to be able to showcase the difference between the _IsEnabled and _IsVisible flags
         * above, otherwise in a non-scrolling table columns are always visible (unless using
         * ImGuiTableFlags_NoKeepColumnsVisible
         * + resizing the parent window down).
         */
        flags :: imgui.ImGuiTableFlags_SizingFixedFit
            | imgui.ImGuiTableFlags_ScrollX
            | imgui.ImGuiTableFlags_ScrollY
            | imgui.ImGuiTableFlags_RowBg
            | imgui.ImGuiTableFlags_BordersOuter
            | imgui.ImGuiTableFlags_BordersV
            | imgui.ImGuiTableFlags_Resizable
            | imgui.ImGuiTableFlags_Reorderable
            | imgui.ImGuiTableFlags_Hideable
            | imgui.ImGuiTableFlags_Sortable
        outer_size :: f32.[0.0, TEXT_BASE_HEIGHT * 9]
        if imgui.begin_table(g, "table_columns_flags", column_count, flags, outer_size) {
            has_angled_header := false
            for column in 0..<cast[i32](column_count) {
                has_angled_header |= (s.column_flags[column] & imgui.ImGuiTableColumnFlags_AngledHeader) != 0
                imgui.table_setup_column(g, column_names[column], s.column_flags[column])
            }
            if has_angled_header {
                imgui.table_angled_headers_row(g)
            }
            imgui.table_headers_row(g)
            for column in 0..<cast[i32](column_count) {
                s.column_flags_out[column] = imgui.table_get_column_flags(g, column)
            }
            indent_step :: cast[f32](cast[i32](TEXT_BASE_WIDTH) / 2)
            for row in 0..<cast[i32](8) {
                // Add some indentation to demonstrate usage of per-column IndentEnable/IndentDisable flags.
                imgui.indent(g, indent_step)
                imgui.table_next_row(g)
                for column in 0..<cast[i32](column_count) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(
                        g,
                        "% %",
                        if column == 0 { "Indented" } else { "Hello" },
                        imgui.table_get_column_name(g, column) or_else ""
                    )
                }
            }
            imgui.unindent(g, indent_step * 8.0)

            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Columns widths") {
        imgui_demo_marker(g, 6881, "Tables/Columns widths")
        help_marker(g, "Using TableSetupColumn() to setup default width.")
        s :: &state.columns_widths

        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags1, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTableFlags_NoBordersInBodyUntilResize",
            &s.flags1,
            imgui.ImGuiTableFlags_NoBordersInBodyUntilResize
        )
        pop_style_compact(g)
        if imgui.begin_table(g, "table1", 4, s.flags1) {
            /*
             * We could also set ImGuiTableFlags_SizingFixedFit on the table and all columns will default to
             * ImGuiTableColumnFlags_WidthFixed if not specified.
             */
            imgui.table_setup_column(g, "one", imgui.ImGuiTableColumnFlags_WidthFixed, 100.0) // Default to 100.0f
            imgui.table_setup_column(g, "two", imgui.ImGuiTableColumnFlags_WidthFixed, 200.0) // Default to 200.0f
            imgui.table_setup_column(g, "three", imgui.ImGuiTableColumnFlags_WidthFixed) // Default to auto
            imgui.table_setup_column(g, "four", imgui.ImGuiTableColumnFlags_WidthStretch) // Default to remaining width
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](4) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](4) {
                    _ = imgui.table_next_column(g)
                    if row == 0 {
                        imgui.text(g, "(w: %{5.1})", imgui.get_content_region_avail(g).x)
                    }
                    else {
                        imgui.text(g, "Hello %,%", column, row)
                    }
                }
            }
            imgui.end_table(g)
        }
        if imgui.begin_table(g, "table2", 2, s.flags1) {
            /*
             * We could also set ImGuiTableFlags_SizingFixedFit on the table and all columns will default to
             * ImGuiTableColumnFlags_WidthFixed.
             */
            imgui.table_setup_column(g, "one", imgui.ImGuiTableColumnFlags_WidthStretch, 1.0) // Default weight
            imgui.table_setup_column(g, "two", imgui.ImGuiTableColumnFlags_WidthStretch, 2.0) // Default weight
            imgui.table_headers_row(g)
            for column in 0..<cast[i32](2) {
                if imgui.table_next_column(g) {
                    imgui.text(g, "Default weight %1%%", if (column & 1) != 0 { 200 } else { 100 })
                }
            }
            imgui.end_table(g)
        }

        help_marker(
            g,
            "Using TableSetupColumn() to setup explicit width.\n\nUnless _NoKeepColumnsVisible is set, "
                + "fixed columns with set width may still be shrunk down if there's not enough space in the host."
        )

        push_style_compact(g)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTableFlags_NoKeepColumnsVisible",
            &s.flags3,
            imgui.ImGuiTableFlags_NoKeepColumnsVisible
        )
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersInnerV", &s.flags3, imgui.ImGuiTableFlags_BordersInnerV)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersOuterV", &s.flags3, imgui.ImGuiTableFlags_BordersOuterV)
        pop_style_compact(g)
        if imgui.begin_table(g, "table3", 4, s.flags3) {
            /*
             * We could also set ImGuiTableFlags_SizingFixedFit on the table and then all columns
             * will default to ImGuiTableColumnFlags_WidthFixed.
             */
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, 100.0)
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, TEXT_BASE_WIDTH * 15.0)
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, TEXT_BASE_WIDTH * 30.0)
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, TEXT_BASE_WIDTH * 15.0)
            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](4) {
                    _ = imgui.table_set_column_index(g, column)
                    if row == 0 {
                        imgui.text(g, "(w: %{5.1})", imgui.get_content_region_avail(g).x)
                    }
                    else {
                        imgui.text(g, "Hello %,%", column, row)
                    }
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Nested tables") {
        imgui_demo_marker(g, 6962, "Tables/Nested tables")
        help_marker(g, "This demonstrates embedding a table into another table cell.")

        if imgui.begin_table(
            g,
            "table_nested1",
            2,
            imgui.ImGuiTableFlags_Borders
                | imgui.ImGuiTableFlags_Resizable
                | imgui.ImGuiTableFlags_Reorderable
                | imgui.ImGuiTableFlags_Hideable
        ) {
            imgui.table_setup_column(g, "A0")
            imgui.table_setup_column(g, "A1")
            imgui.table_headers_row(g)

            _ = imgui.table_next_column(g)
            imgui.text(g, "A0 Row 0")
            {
                rows_height :: (TEXT_BASE_HEIGHT * 2.0) + (imgui.get_style(g).cell_padding.y * 2.0)
                if imgui.begin_table(
                    g,
                    "table_nested2",
                    2,
                    imgui.ImGuiTableFlags_Borders
                        | imgui.ImGuiTableFlags_Resizable
                        | imgui.ImGuiTableFlags_Reorderable
                        | imgui.ImGuiTableFlags_Hideable
                ) {
                    imgui.table_setup_column(g, "B0")
                    imgui.table_setup_column(g, "B1")
                    imgui.table_headers_row(g)

                    imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, rows_height)
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "B0 Row 0")
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "B1 Row 0")
                    imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, rows_height)
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "B0 Row 1")
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "B1 Row 1")

                    imgui.end_table(g)
                }
            }
            _ = imgui.table_next_column(g)
            imgui.text(g, "A1 Row 0")
            _ = imgui.table_next_column(g)
            imgui.text(g, "A0 Row 1")
            _ = imgui.table_next_column(g)
            imgui.text(g, "A1 Row 1")
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Row height") {
        imgui_demo_marker(g, 7007, "Tables/Row height")
        help_marker(
            g,
            "You can pass a 'min_row_height' to TableNextRow().\n\nRows are padded with 'style.CellPadding.y' on top and bottom, "
                + "so effectively the minimum row height will always be >= 'style.CellPadding.y * 2.0f'.\n\n"
                + "We cannot honor a _maximum_ row height as that would require a unique clipping rectangle per row."
        )
        if imgui.begin_table(g, "table_row_height", 1, imgui.ImGuiTableFlags_Borders) {
            for row in 0..<cast[i32](8) {
                min_row_height :: cast[f32](cast[i32](TEXT_BASE_HEIGHT * 0.30 * cast[f32](row)
                    + imgui.get_style(g).cell_padding.y * 2.0))
                imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, min_row_height)
                _ = imgui.table_next_column(g)
                imgui.text(g, "min_row_height = %{.2}", min_row_height)
            }
            imgui.end_table(g)
        }

        help_marker(
            g,
            "Showcase using SameLine(0,0) to share Current Line Height between cells.\n\n"
                + "Please note that Tables Row Height is not the same thing as Current Line Height, "
                + "as a table cell may contains multiple lines."
        )
        if imgui.begin_table(g, "table_share_lineheight", 2, imgui.ImGuiTableFlags_Borders) {
            imgui.table_next_row(g)
            _ = imgui.table_next_column(g)
            _ = imgui.color_button(g, "##1", f32.[0.13, 0.26, 0.40, 1.0], imgui.ImGuiColorEditFlags_None, f32.[40, 40])
            _ = imgui.table_next_column(g)
            imgui.text(g, "Line 1")
            imgui.text(g, "Line 2")

            imgui.table_next_row(g)
            _ = imgui.table_next_column(g)
            _ = imgui.color_button(g, "##2", f32.[0.13, 0.26, 0.40, 1.0], imgui.ImGuiColorEditFlags_None, f32.[40, 40])
            _ = imgui.table_next_column(g)
            // Reuse line height from previous column
            imgui.same_line(g, 0.0, 0.0)
            imgui.text(g, "Line 1, with SameLine(0,0)")
            imgui.text(g, "Line 2")

            imgui.end_table(g)
        }

        help_marker(
            g,
            "Showcase altering CellPadding.y between rows. Note that CellPadding.x is locked for the entire table."
        )
        if imgui.begin_table(g, "table_changing_cellpadding_y", 1, imgui.ImGuiTableFlags_Borders) {
            style :: imgui.get_style(g)
            for row in 0..<cast[i32](8) {
                if (row % 3) == 2 {
                    imgui.push_style_var_y(g, imgui.ImGuiStyleVar.CellPadding, 20.0)
                }
                imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None)
                _ = imgui.table_next_column(g)
                imgui.text(g, "CellPadding.y = %{.2}", style.cell_padding.y)
                if (row % 3) == 2 {
                    imgui.pop_style_var(g)
                }
            }
            imgui.end_table(g)
        }

        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Outer size") {
        imgui_demo_marker(g, 7072, "Tables/Outer size")

        /*
         * Showcasing use of ImGuiTableFlags_NoHostExtendX and ImGuiTableFlags_NoHostExtendY
         * Important to that note how the two flags have slightly different behaviors!
         */
        imgui.text(g, "Using NoHostExtendX and NoHostExtendY:")
        push_style_compact(g)
        s :: &state.outer_size
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoHostExtendX", &s.flags, imgui.ImGuiTableFlags_NoHostExtendX)
        imgui.same_line(g)
        help_marker(
            g,
            "Make outer width auto-fit to columns, overriding outer_size.x value.\n\nOnly available when ScrollX/ScrollY are disabled and Stretch columns are not used."
        )
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoHostExtendY", &s.flags, imgui.ImGuiTableFlags_NoHostExtendY)
        imgui.same_line(g)
        help_marker(
            g,
            "Make outer height stop exactly at outer_size.y (prevent auto-extending table past the limit).\n\nOnly available when ScrollX/ScrollY are disabled. Data below the limit will be clipped and not visible."
        )
        pop_style_compact(g)

        outer_size :: f32.[0.0, TEXT_BASE_HEIGHT * 5.5]
        if imgui.begin_table(g, "table1", 3, s.flags, outer_size) {
            for row in 0..<cast[i32](10) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "Cell %,%", column, row)
                }
            }
            imgui.end_table(g)
        }
        imgui.same_line(g)
        imgui.text(g, "Hello!")

        imgui.spacing(g)

        imgui.text(g, "Using explicit size:")
        if imgui.begin_table(
            g,
            "table2",
            3,
            imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_RowBg,
            f32.[TEXT_BASE_WIDTH * 30, 0.0]
        ) {
            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "Cell %,%", column, row)
                }
            }
            imgui.end_table(g)
        }
        imgui.same_line(g)
        if imgui.begin_table(
            g,
            "table3",
            3,
            imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_RowBg,
            f32.[TEXT_BASE_WIDTH * 30, 0.0]
        ) {
            rows_height :: TEXT_BASE_HEIGHT * 1.5 + imgui.get_style(g).cell_padding.y * 2.0
            for row in 0..<cast[i32](3) {
                imgui.table_next_row(g, 0, rows_height)
                for column in 0..<cast[i32](3) {
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "Cell %,%", column, row)
                }
            }
            imgui.end_table(g)
        }

        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Background color") {
        imgui_demo_marker(g, 7141, "Tables/Background color")
        s :: &state.background_color

        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Borders", &s.flags, imgui.ImGuiTableFlags_Borders)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_RowBg", &s.flags, imgui.ImGuiTableFlags_RowBg)
        imgui.same_line(g)
        help_marker(g, "ImGuiTableFlags_RowBg automatically sets RowBg0 to alternative colors pulled from the Style.")
        _ = imgui.combo(g, "row bg type", &s.row_bg_type, "None\0Red\0Gradient\0")
        _ = imgui.combo(g, "row bg target", &s.row_bg_target, "RowBg0\0RowBg1\0")
        imgui.same_line(g)
        help_marker(g, "Target RowBg0 to override the alternating odd/even colors,\nTarget RowBg1 to blend with them.")
        _ = imgui.combo(g, "cell bg type", &s.cell_bg_type, "None\0Blue\0")
        imgui.same_line(g)
        help_marker(g, "We are colorizing cells to B1->C2 here.")
        assert(s.row_bg_type >= 0 && s.row_bg_type <= 2, "row_bg_type out of range")
        assert(s.row_bg_target >= 0 && s.row_bg_target <= 1, "row_bg_target out of range")
        assert(s.cell_bg_type >= 0 && s.cell_bg_type <= 1, "cell_bg_type out of range")
        pop_style_compact(g)

        if imgui.begin_table(g, "table1", 5, s.flags) {
            for row in 0..<cast[i32](6) {
                imgui.table_next_row(g)

                /*
                 * Demonstrate setting a row background color with 'ImGui::TableSetBgColor(ImGuiTableBgTarget_RowBgX,
                 * ...)'
                 *
                 * We use a transparent color so we can see the one behind in case our target is RowBg1 and RowBg0 was
                 * already targeted by the ImGuiTableFlags_RowBg flag.
                 */
                if s.row_bg_type != 0 {
                    // Flat or Gradient?
                    row_bg_color :: imgui.get_color_u32_vec4(
                        g,
                        if s.row_bg_type == 1 {
                            f32.[0.7, 0.3, 0.3, 0.40]
                        }
                        else {
                            f32.[0.2 + cast[f32](row) * 0.1, 0.2, 0.2, 0.40]
                        }
                    )
                    imgui.table_set_bg_color(
                        g,
                        cast[imgui.ImGuiTableBgTarget](cast[i32](imgui.ImGuiTableBgTarget.RowBg0) + s.row_bg_target),
                        row_bg_color
                    )
                }

                // Fill cells
                for column in 0..<cast[i32](5) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "%1%2", cast[char](cast[i32]('A') + row), cast[char](cast[i32]('0') + column))

                    /*
                     * Change background of Cells B1->C2
                     * Demonstrate setting a cell background color with
                     * 'ImGui::TableSetBgColor(ImGuiTableBgTarget_CellBg, ...)'
                     * (the CellBg color will be blended over the RowBg and ColumnBg colors)
                     *
                     * We can also pass a column number as a third parameter to TableSetBgColor() and do this outside
                     * the column loop.
                     */
                    if row >= 1 && row <= 2 && column >= 1 && column <= 2 && s.cell_bg_type == 1 {
                        cell_bg_color :: imgui.get_color_u32_vec4(g, f32.[0.3, 0.3, 0.7, 0.65])
                        imgui.table_set_bg_color(g, imgui.ImGuiTableBgTarget.CellBg, cell_bg_color)
                    }
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Tree view") {
        imgui_demo_marker(g, 7199, "Tables/Tree view")
        s :: &state.tree_view

        _ = imgui.checkbox_flags(
            g,
            "ImGuiTreeNodeFlags_SpanFullWidth",
            &s.tree_node_flags_base,
            imgui.ImGuiTreeNodeFlags_SpanFullWidth
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTreeNodeFlags_SpanLabelWidth",
            &s.tree_node_flags_base,
            imgui.ImGuiTreeNodeFlags_SpanLabelWidth
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTreeNodeFlags_SpanAllColumns",
            &s.tree_node_flags_base,
            imgui.ImGuiTreeNodeFlags_SpanAllColumns
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTreeNodeFlags_LabelSpanAllColumns",
            &s.tree_node_flags_base,
            imgui.ImGuiTreeNodeFlags_LabelSpanAllColumns
        )
        imgui.same_line(g)
        help_marker(g, "Useful if you know that you aren't displaying contents in other columns")

        help_marker(g, "See \"Columns flags\" section to configure how indentation is applied to individual columns.")
        if imgui.begin_table(g, "3ways", 3, s.table_flags) {
            /*
             * The first column will use the default _WidthStretch when ScrollX is Off and _WidthFixed when ScrollX is
             * On
             */
            imgui.table_setup_column(g, "Name", imgui.ImGuiTableColumnFlags_NoHide)
            imgui.table_setup_column(g, "Size", imgui.ImGuiTableColumnFlags_WidthFixed, TEXT_BASE_WIDTH * 12.0)
            imgui.table_setup_column(g, "Type", imgui.ImGuiTableColumnFlags_WidthFixed, TEXT_BASE_WIDTH * 18.0)
            imgui.table_headers_row(g)

            // Simple storage to output a dummy file-system: MyTreeNode and TABLES_TREE_VIEW_NODES, above
            nodes :: TABLES_TREE_VIEW_NODES

            my_tree_node_display_node(g, 0, nodes[..], s.tree_node_flags_base)

            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Item width") {
        imgui_demo_marker(g, 7287, "Tables/Item width")
        help_marker(
            g,
            "Showcase using PushItemWidth() and how it is preserved on a per-column basis.\n\n"
                + "Note that on auto-resizing non-resizable fixed columns, querying the content width for "
                + "e.g. right-alignment doesn't make sense."
        )
        if imgui.begin_table(g, "table_item_width", 3, imgui.ImGuiTableFlags_Borders) {
            imgui.table_setup_column(g, "small")
            imgui.table_setup_column(g, "half")
            imgui.table_setup_column(g, "right-align")
            imgui.table_headers_row(g)

            for row in 0..<cast[i32](3) {
                imgui.table_next_row(g)
                if row == 0 {
                    /*
                     * Setup ItemWidth once (instead of setting up every time, which is also possible but less
                     * efficient)
                     */
                    _ = imgui.table_set_column_index(g, 0)
                    imgui.push_item_width(g, TEXT_BASE_WIDTH * 3.0) // Small
                    _ = imgui.table_set_column_index(g, 1)
                    imgui.push_item_width(g, -imgui.get_content_region_avail(g).x * 0.5)
                    _ = imgui.table_set_column_index(g, 2)
                    imgui.push_item_width(g, -imgui.FLT_MIN) // Right-aligned
                }

                // Draw our contents
                imgui.push_id_int(g, row)
                _ = imgui.table_set_column_index(g, 0)
                _ = imgui.slider_float(g, "float0", &state.item_width_dummy_f, 0.0, 1.0)
                _ = imgui.table_set_column_index(g, 1)
                _ = imgui.slider_float(g, "float1", &state.item_width_dummy_f, 0.0, 1.0)
                _ = imgui.table_set_column_index(g, 2)
                // No visible label since right-aligned
                _ = imgui.slider_float(g, "##float2", &state.item_width_dummy_f, 0.0, 1.0)
                imgui.pop_id(g)
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    // Demonstrate using TableHeader() calls instead of TableHeadersRow()
    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Custom headers") {
        imgui_demo_marker(g, 7334, "Tables/Custom headers")
        COLUMNS_COUNT :: 3
        if imgui.begin_table(
            g,
            "table_custom_headers",
            COLUMNS_COUNT,
            imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_Reorderable | imgui.ImGuiTableFlags_Hideable
        ) {
            imgui.table_setup_column(g, "Apricot")
            imgui.table_setup_column(g, "Banana")
            imgui.table_setup_column(g, "Cherry")

            /*
             * Dummy entire-column selection storage
             * FIXME: It would be nice to actually demonstrate full-featured selection using those checkbox.
             */
            column_selected :: &state.custom_headers_column_selected

            /*
             * Instead of calling TableHeadersRow() we'll submit custom headers ourselves.
             * (A different approach is also possible:
             *    - Specify ImGuiTableColumnFlags_NoHeaderLabel in some TableSetupColumn() call.
             *    - Call TableHeadersRow() normally. This will submit TableHeader() with no name.
             *    - Then call TableSetColumnIndex() to position yourself in the column and submit your stuff e.g.
             *      Checkbox().)
             */
            imgui.table_next_row(g, imgui.ImGuiTableRowFlags_Headers)
            for column in 0..<cast[i32](COLUMNS_COUNT) {
                _ = imgui.table_set_column_index(g, column)
                // Retrieve name passed to TableSetupColumn()
                column_name :: imgui.table_get_column_name(g, column) or_else ""
                imgui.push_id_int(g, column)
                imgui.push_style_var(g, imgui.ImGuiStyleVar.FramePadding, f32.[0, 0])
                _ = imgui.checkbox(g, "##checkall", &column_selected[column])
                imgui.pop_style_var(g)
                imgui.same_line(g, 0.0, imgui.get_style(g).item_inner_spacing.x)
                imgui.table_header(g, column_name)
                imgui.pop_id(g)
            }

            // Submit table contents
            for row in 0..<cast[i32](5) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](3) {
                    buf : u8[32]
                    label :: format_to_buffer(buf[..], "Cell %,%", column, row)
                    _ = imgui.table_set_column_index(g, column)
                    _ = imgui.selectable(g, label, column_selected[column])
                }
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    // Demonstrate using ImGuiTableColumnFlags_AngledHeader flag to create angled headers
    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Angled headers") {
        imgui_demo_marker(g, 7387, "Tables/Angled headers")
        column_names :: TABLES_ANGLED_HEADERS_COLUMN_NAMES
        columns_count :: cast[i32](column_names.count)
        rows_count :: TABLES_ANGLED_HEADERS_ROWS_COUNT
        s :: &state.angled_headers

        _ = imgui.checkbox_flags(g, "_ScrollX", &s.table_flags, imgui.ImGuiTableFlags_ScrollX)
        _ = imgui.checkbox_flags(g, "_ScrollY", &s.table_flags, imgui.ImGuiTableFlags_ScrollY)
        _ = imgui.checkbox_flags(g, "_Resizable", &s.table_flags, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(g, "_Sortable", &s.table_flags, imgui.ImGuiTableFlags_Sortable)
        _ = imgui.checkbox_flags(g, "_NoBordersInBody", &s.table_flags, imgui.ImGuiTableFlags_NoBordersInBody)
        _ = imgui.checkbox_flags(
            g,
            "_HighlightHoveredColumn",
            &s.table_flags,
            imgui.ImGuiTableFlags_HighlightHoveredColumn
        )
        imgui.set_next_item_width(g, imgui.get_font_size(g) * 8)
        _ = imgui.slider_int(g, "Frozen columns", &s.frozen_cols, 0, 2)
        imgui.set_next_item_width(g, imgui.get_font_size(g) * 8)
        _ = imgui.slider_int(g, "Frozen rows", &s.frozen_rows, 0, 2)
        _ = imgui.checkbox_flags(
            g,
            "Disable header contributing to column width",
            &s.column_flags,
            imgui.ImGuiTableColumnFlags_NoHeaderWidth
        )

        if imgui.tree_node(g, "Style settings") {
            imgui.same_line(g)
            help_marker(g, "Giving access to some ImGuiStyle value in this demo for convenience.")
            imgui.set_next_item_width(g, imgui.get_font_size(g) * 8)
            _ = imgui.slider_angle(
                g,
                "style.TableAngledHeadersAngle",
                &imgui.get_style(g).table_angled_headers_angle,
                -50.0,
                +50.0
            )
            imgui.set_next_item_width(g, imgui.get_font_size(g) * 8)
            _ = imgui.slider_float2(
                g,
                "style.TableAngledHeadersTextAlign",
                &imgui.get_style(g).table_angled_headers_text_align,
                0.0,
                1.0,
                "%{.2}"
            )
            imgui.tree_pop(g)
        }

        if imgui.begin_table(
            g,
            "table_angled_headers",
            columns_count,
            s.table_flags,
            f32.[0.0, TEXT_BASE_HEIGHT * 12]
        ) {
            imgui.table_setup_column(
                g,
                column_names[0],
                imgui.ImGuiTableColumnFlags_NoHide | imgui.ImGuiTableColumnFlags_NoReorder
            )
            for n in 1..<columns_count {
                imgui.table_setup_column(g, column_names[n], s.column_flags)
            }
            imgui.table_setup_scroll_freeze(g, s.frozen_cols, s.frozen_rows)

            // Draw angled headers for all columns with the ImGuiTableColumnFlags_AngledHeader flag.
            imgui.table_angled_headers_row(g)
            // Draw remaining headers and allow access to context-menu and other functions.
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](rows_count) {
                imgui.push_id_int(g, row)
                imgui.table_next_row(g)
                _ = imgui.table_set_column_index(g, 0)
                imgui.align_text_to_frame_padding(g)
                imgui.text(g, "Track %", row)
                for column in 1..<columns_count {
                    if imgui.table_set_column_index(g, column) {
                        imgui.push_id_int(g, column)
                        bool_n :: cast[usize](row * columns_count + column)
                        // Bounds: rows_count rows of columns_count, the size of bools
                        if bool_n < s.bools.count {
                            _ = imgui.checkbox(g, "", &s.bools[bool_n])
                        }
                        imgui.pop_id(g)
                    }
                }
                imgui.pop_id(g)
            }
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    /*
     * Demonstrate creating custom context menus inside columns,
     * while playing it nice with context menus provided by TableHeadersRow()/TableHeader()
     */
    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Context menus") {
        imgui_demo_marker(g, 7456, "Tables/Context menus")
        help_marker(
            g,
            "By default, right-clicking over a TableHeadersRow()/TableHeader() line will open the default context-menu.\n"
                + "Using ImGuiTableFlags_ContextMenuInBody we also allow right-clicking over columns body."
        )
        s :: &state.context_menus

        push_style_compact(g)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTableFlags_ContextMenuInBody",
            &s.flags1,
            imgui.ImGuiTableFlags_ContextMenuInBody
        )
        pop_style_compact(g)

        /*
         * Context Menus: first example
         * [1.1] Right-click on the TableHeadersRow() line to open the default table context menu.
         * [1.2] Right-click in columns also open the default table context menu (if ImGuiTableFlags_ContextMenuInBody
         * is set)
         */
        COLUMNS_COUNT :: 3
        if imgui.begin_table(g, "table_context_menu", COLUMNS_COUNT, s.flags1) {
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "Two")
            imgui.table_setup_column(g, "Three")

            // [1.1]] Right-click on the TableHeadersRow() line to open the default table context menu.
            imgui.table_headers_row(g)

            // Submit dummy contents
            for row in 0..<cast[i32](4) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](COLUMNS_COUNT) {
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "Cell %,%", column, row)
                }
            }
            imgui.end_table(g)
        }

        /*
         * Context Menus: second example
         * [2.1] Right-click on the TableHeadersRow() line to open the default table context menu.
         * [2.2] Right-click on the ".." to open a custom popup
         * [2.3] Right-click in columns to open another custom popup
         */
        help_marker(
            g,
            "Demonstrate mixing table context menu (over header), item context button (over button) "
                + "and custom per-column context menu (over column body)."
        )
        flags2 :: imgui.ImGuiTableFlags_Resizable
            | imgui.ImGuiTableFlags_SizingFixedFit
            | imgui.ImGuiTableFlags_Reorderable
            | imgui.ImGuiTableFlags_Hideable
            | imgui.ImGuiTableFlags_Borders
        if imgui.begin_table(g, "table_context_menu_2", COLUMNS_COUNT, flags2) {
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "Two")
            imgui.table_setup_column(g, "Three")

            // [2.1] Right-click on the TableHeadersRow() line to open the default table context menu.
            imgui.table_headers_row(g)
            for row in 0..<cast[i32](4) {
                imgui.table_next_row(g)
                for column in 0..<cast[i32](COLUMNS_COUNT) {
                    // Submit dummy contents
                    _ = imgui.table_set_column_index(g, column)
                    imgui.text(g, "Cell %,%", column, row)
                    imgui.same_line(g)

                    // [2.2] Right-click on the ".." to open a custom popup
                    imgui.push_id_int(g, row * COLUMNS_COUNT + column)
                    _ = imgui.small_button(g, "..")
                    if imgui.begin_popup_context_item(g) {
                        imgui.text(g, "This is the popup for Button(\"..\") in Cell %,%", column, row)
                        if imgui.button(g, "Close") {
                            imgui.close_current_popup(g)
                        }
                        imgui.end_popup(g)
                    }
                    imgui.pop_id(g)
                }
            }

            /*
             * [2.3] Right-click anywhere in columns to open another custom popup
             * (instead of testing for !IsAnyItemHovered() we could also call OpenPopup() with
             * ImGuiPopupFlags_NoOpenOverExistingPopup to manage popup priority as the popups triggers, here "are we
             * hovering a column" are overlapping)
             */
            hovered_column := -1
            for column in 0..<cast[i32](COLUMNS_COUNT + 1) {
                imgui.push_id_int(g, column)
                if (imgui.table_get_column_flags(g, column) & imgui.ImGuiTableColumnFlags_IsHovered) != 0 {
                    hovered_column = column
                }
                if hovered_column == column && !imgui.is_any_item_hovered(g) && imgui.is_mouse_released(g, .Right) {
                    imgui.open_popup(g, "MyPopup")
                }
                if imgui.begin_popup(g, "MyPopup") {
                    if column == COLUMNS_COUNT {
                        imgui.text(g, "This is a custom popup for unused space after the last column.")
                    }
                    else {
                        imgui.text(g, "This is a custom popup for Column %", column)
                    }
                    if imgui.button(g, "Close") {
                        imgui.close_current_popup(g)
                    }
                    imgui.end_popup(g)
                }
                imgui.pop_id(g)
            }

            imgui.end_table(g)
            imgui.text(g, "Hovered column: %", hovered_column)
        }
        imgui.tree_pop(g)
    }

    // Demonstrate creating multiple tables with the same ID
    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Synced instances") {
        imgui_demo_marker(g, 7567, "Tables/Synced instances")
        help_marker(
            g,
            "Multiple tables with the same identifier will share their settings, width, visibility, order etc."
        )
        s :: &state.synced_instances

        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags, imgui.ImGuiTableFlags_Resizable)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollY", &s.flags, imgui.ImGuiTableFlags_ScrollY)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_SizingFixedFit", &s.flags, imgui.ImGuiTableFlags_SizingFixedFit)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiTableFlags_HighlightHoveredColumn",
            &s.flags,
            imgui.ImGuiTableFlags_HighlightHoveredColumn
        )
        for n in 0..<cast[i32](3) {
            buf : u8[32]
            label :: format_to_buffer(buf[..], "Synced Table %", n)
            open :: imgui.collapsing_header(g, label, imgui.ImGuiTreeNodeFlags_DefaultOpen)
            if open
                && imgui.begin_table(
                    g,
                    "Table",
                    3,
                    s.flags,
                    f32.[0.0, imgui.get_text_line_height_with_spacing(g) * 5]
                ) {
                imgui.table_setup_column(g, "One")
                imgui.table_setup_column(g, "Two")
                imgui.table_setup_column(g, "Three")
                imgui.table_headers_row(g)
                /*
                 * Make second table have a scrollbar to verify that additional decoration is not affecting column
                 * positions.
                 */
                cell_count :: if n == 1 { 27 } else { 9 }
                for cell in 0..<cast[i32](cell_count) {
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "this cell %", cell)
                }
                imgui.end_table(g)
            }
        }
        imgui.tree_pop(g)
    }

    /*
     * Demonstrate using Sorting facilities
     * This is a simplified version of the "Advanced" example, where we mostly focus on the code necessary to handle
     * sorting. Note that the "Advanced" example also showcase manually triggering a sort (e.g. if item quantities have
     * been modified) (template_items_names is TABLES_TEMPLATE_ITEMS_NAMES, above.)
     */
    template_items_names :: TABLES_TEMPLATE_ITEMS_NAMES
    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Sorting") {
        imgui_demo_marker(g, 7610, "Tables/Sorting")
        s :: &state.sorting
        // Create item list
        items :: &s.items
        if items.count == 0 {
            array_resize(items, 50)
            for &item, n in items^ {
                template_n :: n % template_items_names.count
                item.id = cast[i32](n)
                item.name = template_items_names[template_n]
                // Assign default quantities
                item.quantity = cast[i32]((n * n - n) % 20)
            }
        }

        // Options
        push_style_compact(g)
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_SortMulti", &s.flags, imgui.ImGuiTableFlags_SortMulti)
        imgui.same_line(g)
        help_marker(
            g,
            "When sorting is enabled: hold shift when clicking headers to sort on multiple column. TableGetSortSpecs() may return specs where (SpecsCount > 1)."
        )
        _ = imgui.checkbox_flags(g, "ImGuiTableFlags_SortTristate", &s.flags, imgui.ImGuiTableFlags_SortTristate)
        imgui.same_line(g)
        help_marker(
            g,
            "When sorting is enabled: allow no sorting, disable default sorting. TableGetSortSpecs() may return specs where (SpecsCount == 0)."
        )
        pop_style_compact(g)

        if imgui.begin_table(g, "table_sorting", 4, s.flags, f32.[0.0, TEXT_BASE_HEIGHT * 15], 0.0) {
            /*
             * Declare columns
             * We use the "user_id" parameter of TableSetupColumn() to specify a user id that will be stored in the sort
             * specifications. This is so our sort function can identify a column given our own identifier. We could
             * also identify them based on their index! Demonstrate using a mixture of flags among available
             * sort-related flags:
             * - ImGuiTableColumnFlags_DefaultSort
             * - ImGuiTableColumnFlags_NoSort / ImGuiTableColumnFlags_NoSortAscending /
             *   ImGuiTableColumnFlags_NoSortDescending
             * - ImGuiTableColumnFlags_PreferSortAscending / ImGuiTableColumnFlags_PreferSortDescending
             */
            imgui.table_setup_column(
                g,
                "ID",
                imgui.ImGuiTableColumnFlags_DefaultSort | imgui.ImGuiTableColumnFlags_WidthFixed,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.ID)
            )
            imgui.table_setup_column(
                g,
                "Name",
                imgui.ImGuiTableColumnFlags_WidthFixed,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.Name)
            )
            imgui.table_setup_column(
                g,
                "Action",
                imgui.ImGuiTableColumnFlags_NoSort | imgui.ImGuiTableColumnFlags_WidthFixed,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.Action)
            )
            imgui.table_setup_column(
                g,
                "Quantity",
                imgui.ImGuiTableColumnFlags_PreferSortDescending | imgui.ImGuiTableColumnFlags_WidthStretch,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.Quantity)
            )
            // Make row always visible
            imgui.table_setup_scroll_freeze(g, 0, 1)
            imgui.table_headers_row(g)

            // Sort our data if sort specs have been changed!
            match imgui.table_get_sort_specs(g) {
                case Some(sort_specs) => {
                    if sort_specs.specs_dirty {
                        my_item_sort_with_sort_specs(sort_specs, items^[..])
                        sort_specs.specs_dirty = false
                    }
                }
                case None => {}
            }

            // Demonstrate using clipper for large vertical lists
            clipper := imgui.ImGuiListClipper.{}
            imgui.list_clipper_begin(g, &clipper, cast[i32](items.count))
            loop {
                for row_n in clipper.display_start..<clipper.display_end {
                    /*
                     * Display a data item
                     * Bounds: the clipper's rows are the items', which the checks can't see through its calls
                     */
                    if row_n < 0 || cast[usize](row_n) >= items.count {
                        continue
                    }
                    item :: &items^[cast[usize](row_n)]
                    imgui.push_id_int(g, item.id)
                    imgui.table_next_row(g)
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "%{04}", item.id)
                    _ = imgui.table_next_column(g)
                    imgui.text_unformatted(g, item.name)
                    _ = imgui.table_next_column(g)
                    _ = imgui.small_button(g, "None")
                    _ = imgui.table_next_column(g)
                    imgui.text(g, "%", item.quantity)
                    imgui.pop_id(g)
                }
            }
            while imgui.list_clipper_step(g, &clipper)
            imgui.free_list_clipper(g, &clipper)
            imgui.end_table(g)
        }
        imgui.tree_pop(g)
    }

    /*
     * In this example we'll expose most table flags and settings.
     * For specific flags and settings refer to the corresponding section for more detailed explanation.
     * This section is mostly useful to experiment with combining certain flags or settings with each other.
     */
    // ImGui::SetNextItemOpen(true, ImGuiCond_Once); // [DEBUG]
    if open_action != -1 {
        imgui.set_next_item_open(g, open_action != 0)
    }
    if imgui.tree_node(g, "Advanced") {
        imgui_demo_marker(g, 7695, "Tables/Advanced")
        s :: &state.advanced
        CT_Text :: cast[i32](TablesAdvancedContentsType.CT_Text)
        CT_Button :: cast[i32](TablesAdvancedContentsType.CT_Button)
        CT_SmallButton :: cast[i32](TablesAdvancedContentsType.CT_SmallButton)
        CT_FillButton :: cast[i32](TablesAdvancedContentsType.CT_FillButton)
        CT_Selectable :: cast[i32](TablesAdvancedContentsType.CT_Selectable)
        CT_SelectableSpanRow :: cast[i32](TablesAdvancedContentsType.CT_SelectableSpanRow)
        contents_type_names :: TABLES_ADVANCED_CONTENTS_TYPE_NAMES
        if !s.outer_size_value_init {
            s.outer_size_value = f32.[0.0, TEXT_BASE_HEIGHT * 12]
            s.outer_size_value_init = true
        }
        /*
         * static ImGuiTextFilter filter;
         * ImGui::SetNextItemOpen(true, ImGuiCond_Once); // FIXME-TABLE: Enabling this results in initial clipped first
         * pass on table which tend to affect column sizing
         */
        if imgui.tree_node(g, "Options") {
            // Make the UI compact because there are so many fields
            push_style_compact(g)
            imgui.push_item_width(g, TEXT_BASE_WIDTH * 28.0)

            if imgui.tree_node_ex(g, "Features:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &s.flags, imgui.ImGuiTableFlags_Resizable)
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Reorderable", &s.flags, imgui.ImGuiTableFlags_Reorderable)
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Hideable", &s.flags, imgui.ImGuiTableFlags_Hideable)
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Sortable", &s.flags, imgui.ImGuiTableFlags_Sortable)
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_NoSavedSettings",
                    &s.flags,
                    imgui.ImGuiTableFlags_NoSavedSettings
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_ContextMenuInBody",
                    &s.flags,
                    imgui.ImGuiTableFlags_ContextMenuInBody
                )
                imgui.tree_pop(g)
            }

            if imgui.tree_node_ex(g, "Decorations:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_RowBg", &s.flags, imgui.ImGuiTableFlags_RowBg)
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersV", &s.flags, imgui.ImGuiTableFlags_BordersV)
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_BordersOuterV",
                    &s.flags,
                    imgui.ImGuiTableFlags_BordersOuterV
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_BordersInnerV",
                    &s.flags,
                    imgui.ImGuiTableFlags_BordersInnerV
                )
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_BordersH", &s.flags, imgui.ImGuiTableFlags_BordersH)
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_BordersOuterH",
                    &s.flags,
                    imgui.ImGuiTableFlags_BordersOuterH
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_BordersInnerH",
                    &s.flags,
                    imgui.ImGuiTableFlags_BordersInnerH
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_NoBordersInBody",
                    &s.flags,
                    imgui.ImGuiTableFlags_NoBordersInBody
                )
                imgui.same_line(g)
                help_marker(g, "Disable vertical borders in columns Body (borders will always appear in Headers)")
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_NoBordersInBodyUntilResize",
                    &s.flags,
                    imgui.ImGuiTableFlags_NoBordersInBodyUntilResize
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "Disable vertical borders in columns Body until hovered for resize (borders will always appear in Headers)"
                )
                imgui.tree_pop(g)
            }

            if imgui.tree_node_ex(g, "Sizing:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                edit_table_sizing_flags(g, &s.flags)
                imgui.same_line(g)
                help_marker(
                    g,
                    "In the Advanced demo we override the policy of each column so those table-wide settings have less effect that typical."
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_NoHostExtendX",
                    &s.flags,
                    imgui.ImGuiTableFlags_NoHostExtendX
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "Make outer width auto-fit to columns, overriding outer_size.x value.\n\nOnly available when ScrollX/ScrollY are disabled and Stretch columns are not used."
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_NoHostExtendY",
                    &s.flags,
                    imgui.ImGuiTableFlags_NoHostExtendY
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "Make outer height stop exactly at outer_size.y (prevent auto-extending table past the limit).\n\nOnly available when ScrollX/ScrollY are disabled. Data below the limit will be clipped and not visible."
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_NoKeepColumnsVisible",
                    &s.flags,
                    imgui.ImGuiTableFlags_NoKeepColumnsVisible
                )
                imgui.same_line(g)
                help_marker(g, "Only available if ScrollX is disabled.")
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_PreciseWidths",
                    &s.flags,
                    imgui.ImGuiTableFlags_PreciseWidths
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "Disable distributing remainder width to stretched columns (width allocation on a 100-wide table with 3 columns: Without this flag: 33,33,34. With this flag: 33,33,33). With larger number of columns, resizing will appear to be less smooth."
                )
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoClip", &s.flags, imgui.ImGuiTableFlags_NoClip)
                imgui.same_line(g)
                help_marker(
                    g,
                    "Disable clipping rectangle for every individual columns (reduce draw command count, items will be able to overflow into other columns). Generally incompatible with ScrollFreeze options."
                )
                imgui.tree_pop(g)
            }

            if imgui.tree_node_ex(g, "Padding:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_PadOuterX", &s.flags, imgui.ImGuiTableFlags_PadOuterX)
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoPadOuterX", &s.flags, imgui.ImGuiTableFlags_NoPadOuterX)
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoPadInnerX", &s.flags, imgui.ImGuiTableFlags_NoPadInnerX)
                imgui.tree_pop(g)
            }

            if imgui.tree_node_ex(g, "Scrolling:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollX", &s.flags, imgui.ImGuiTableFlags_ScrollX)
                imgui.same_line(g)
                imgui.set_next_item_width(g, imgui.get_frame_height(g))
                _ = imgui.drag_int(g, "freeze_cols", &s.freeze_cols, 0.2, 0, 9, "%", imgui.ImGuiSliderFlags_NoInput)
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollY", &s.flags, imgui.ImGuiTableFlags_ScrollY)
                imgui.same_line(g)
                imgui.set_next_item_width(g, imgui.get_frame_height(g))
                _ = imgui.drag_int(g, "freeze_rows", &s.freeze_rows, 0.2, 0, 9, "%", imgui.ImGuiSliderFlags_NoInput)
                imgui.tree_pop(g)
            }

            if imgui.tree_node_ex(g, "Sorting:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                _ = imgui.checkbox_flags(g, "ImGuiTableFlags_SortMulti", &s.flags, imgui.ImGuiTableFlags_SortMulti)
                imgui.same_line(g)
                help_marker(
                    g,
                    "When sorting is enabled: hold shift when clicking headers to sort on multiple column. TableGetSortSpecs() may return specs where (SpecsCount > 1)."
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_SortTristate",
                    &s.flags,
                    imgui.ImGuiTableFlags_SortTristate
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "When sorting is enabled: allow no sorting, disable default sorting. TableGetSortSpecs() may return specs where (SpecsCount == 0)."
                )
                imgui.tree_pop(g)
            }

            if imgui.tree_node_ex(g, "Headers:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                _ = imgui.checkbox(g, "show_headers", &s.show_headers)
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableFlags_HighlightHoveredColumn",
                    &s.flags,
                    imgui.ImGuiTableFlags_HighlightHoveredColumn
                )
                _ = imgui.checkbox_flags(
                    g,
                    "ImGuiTableColumnFlags_AngledHeader",
                    &s.columns_base_flags,
                    imgui.ImGuiTableColumnFlags_AngledHeader
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "Enable AngledHeader on all columns. Best enabled on selected narrow columns (see \"Angled headers\" section of the demo)."
                )
                imgui.tree_pop(g)
            }

            if imgui.tree_node_ex(g, "Other:", imgui.ImGuiTreeNodeFlags_DefaultOpen) {
                _ = imgui.checkbox(g, "show_wrapped_text", &s.show_wrapped_text)

                _ = imgui.drag_float2(g, "##OuterSize", &s.outer_size_value)
                imgui.same_line(g, 0.0, imgui.get_style(g).item_inner_spacing.x)
                _ = imgui.checkbox(g, "outer_size", &s.outer_size_enabled)
                imgui.same_line(g)
                help_marker(
                    g,
                    "If scrolling is disabled (ScrollX and ScrollY not set):\n"
                        + "- The table is output directly in the parent window.\n"
                        + "- OuterSize.x < 0.0f will right-align the table.\n"
                        + "- OuterSize.x = 0.0f will narrow fit the table unless there are any Stretch columns.\n"
                        + "- OuterSize.y then becomes the minimum size for the table, which will extend vertically if there are more rows (unless NoHostExtendY is set)."
                )

                /*
                 * From a user point of view we will tend to use 'inner_width' differently depending on whether our
                 * table is embedding scrolling. To facilitate toying with this demo we will actually pass 0.0f to the
                 * BeginTable() when ScrollX is disabled.
                 */
                _ = imgui.drag_float(
                    g,
                    "inner_width (when ScrollX active)",
                    &s.inner_width_with_scroll,
                    1.0,
                    0.0,
                    imgui.FLT_MAX
                )

                _ = imgui.drag_float(g, "row_min_height", &s.row_min_height, 1.0, 0.0, imgui.FLT_MAX)
                imgui.same_line(g)
                help_marker(g, "Specify height of the Selectable item.")

                _ = imgui.drag_int(g, "items_count", &s.items_count, 0.1, 0, 9999)
                _ = imgui.combo_str_array(g, "items_type (first column)", &s.contents_type, contents_type_names[..])
                // filter.Draw("filter");
                imgui.tree_pop(g)
            }

            imgui.pop_item_width(g)
            pop_style_compact(g)
            imgui.spacing(g)
            imgui.tree_pop(g)
        }

        // Update item list if we changed the number of items
        items :: &s.items
        selection :: &s.selection
        if items.count != cast[usize](max(s.items_count, 0)) {
            array_resize(items, cast[usize](max(s.items_count, 0)))
            for &item, n in items^ {
                template_n :: n % template_items_names.count
                item.id = cast[i32](n)
                item.name = template_items_names[template_n]
                // Assign default quantities
                item.quantity = if template_n == 3 { 10 } else if template_n == 4 { 20 } else { 0 }
            }
        }

        parent_draw_list :: imgui.get_window_draw_list(g)
        parent_draw_list_draw_cmd_count :: cast[i32](parent_draw_list.cmd_buffer.count)
        // For debug display
        table_scroll_cur : imgui.ImVec2
        table_scroll_max : imgui.ImVec2
        // "
        table_draw_list : ptr[mut imgui.ImDrawList]? = null

        // Submit table
        inner_width_to_use :: if (s.flags & imgui.ImGuiTableFlags_ScrollX) != 0 {
            s.inner_width_with_scroll
        }
        else {
            0.0
        }
        if imgui.begin_table(
            g,
            "table_advanced",
            6,
            s.flags,
            if s.outer_size_enabled { s.outer_size_value } else { f32.[0, 0] },
            inner_width_to_use
        ) {
            /*
             * Declare columns
             * We use the "user_id" parameter of TableSetupColumn() to specify a user id that will be stored in the sort
             * specifications. This is so our sort function can identify a column given our own identifier. We could
             * also identify them based on their index!
             */
            imgui.table_setup_column(
                g,
                "ID",
                s.columns_base_flags
                    | imgui.ImGuiTableColumnFlags_DefaultSort
                    | imgui.ImGuiTableColumnFlags_WidthFixed
                    | imgui.ImGuiTableColumnFlags_NoHide,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.ID)
            )
            imgui.table_setup_column(
                g,
                "Name",
                s.columns_base_flags | imgui.ImGuiTableColumnFlags_WidthFixed,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.Name)
            )
            imgui.table_setup_column(
                g,
                "Action",
                s.columns_base_flags | imgui.ImGuiTableColumnFlags_NoSort | imgui.ImGuiTableColumnFlags_WidthFixed,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.Action)
            )
            imgui.table_setup_column(
                g,
                "Quantity",
                s.columns_base_flags | imgui.ImGuiTableColumnFlags_PreferSortDescending,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.Quantity)
            )
            description_width_flags :: if (s.flags & imgui.ImGuiTableFlags_NoHostExtendX) != 0 {
                imgui.ImGuiTableColumnFlags_None
            }
            else {
                imgui.ImGuiTableColumnFlags_WidthStretch
            }
            imgui.table_setup_column(
                g,
                "Description",
                s.columns_base_flags | description_width_flags,
                0.0,
                cast[imgui.ImGuiID](MyItemColumnID.Description)
            )
            imgui.table_setup_column(
                g,
                "Hidden",
                s.columns_base_flags | imgui.ImGuiTableColumnFlags_DefaultHide | imgui.ImGuiTableColumnFlags_NoSort
            )
            imgui.table_setup_scroll_freeze(g, s.freeze_cols, s.freeze_rows)

            // Sort our data if sort specs have been changed!
            match imgui.table_get_sort_specs(g) {
                case Some(sort_specs) => {
                    if sort_specs.specs_dirty {
                        s.items_need_sort = true
                    }
                    if s.items_need_sort && items.count > 1 {
                        my_item_sort_with_sort_specs(sort_specs, items^[..])
                        sort_specs.specs_dirty = false
                    }
                }
                case None => {}
            }
            s.items_need_sort = false

            /*
             * Take note of whether we are currently sorting based on the Quantity field,
             * we will use this to trigger sorting when we know the data of this column has been modified.
             */
            sorts_specs_using_quantity :: (imgui.table_get_column_flags(g, 3) & imgui.ImGuiTableColumnFlags_IsSorted)
                != 0

            // Show headers
            if s.show_headers && (s.columns_base_flags & imgui.ImGuiTableColumnFlags_AngledHeader) != 0 {
                imgui.table_angled_headers_row(g)
            }
            if s.show_headers {
                imgui.table_headers_row(g)
            }

            /*
             * Show data
             * FIXME-TABLE FIXME-NAV: How we can get decent up/down even though we have the buttons here?
             * (Upstream keeps a version without the clipper under #if 0.)
             */
            // Demonstrate using clipper for large vertical lists
            clipper := imgui.ImGuiListClipper.{}
            imgui.list_clipper_begin(g, &clipper, cast[i32](items.count))
            loop {
                for row_n in clipper.display_start..<clipper.display_end {
                    // Bounds: the clipper's rows are the items', which the checks can't see through its calls
                    if row_n < 0 || cast[usize](row_n) >= items.count {
                        continue
                    }
                    item :: &items^[cast[usize](row_n)]
                    /*
                     * if (!filter.PassFilter(item->Name))
                     *     continue;
                     */

                    item_is_selected :: array_find(selection^[..], item.id) != null
                    imgui.push_id_int(g, item.id)
                    imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, s.row_min_height)

                    // For the demo purpose we can select among different type of items submitted in the first column
                    _ = imgui.table_set_column_index(g, 0)
                    label_buf : u8[32]
                    label :: format_to_buffer(label_buf[..], "%{04}", item.id)
                    if s.contents_type == CT_Text {
                        imgui.text_unformatted(g, label)
                    }
                    else if s.contents_type == CT_Button {
                        _ = imgui.button(g, label)
                    }
                    else if s.contents_type == CT_SmallButton {
                        _ = imgui.small_button(g, label)
                    }
                    else if s.contents_type == CT_FillButton {
                        _ = imgui.button(g, label, f32.[-imgui.FLT_MIN, 0.0])
                    }
                    else if s.contents_type == CT_Selectable || s.contents_type == CT_SelectableSpanRow {
                        selectable_flags :: if s.contents_type == CT_SelectableSpanRow {
                            imgui.ImGuiSelectableFlags_SpanAllColumns | imgui.ImGuiSelectableFlags_AllowOverlap
                        }
                        else {
                            imgui.ImGuiSelectableFlags_None
                        }
                        if imgui.selectable(g, label, item_is_selected, selectable_flags, f32.[0, s.row_min_height]) {
                            if imgui.get_io(g).key_ctrl {
                                if item_is_selected {
                                    match array_find(selection^[..], item.id) {
                                        case Some(found) => array_remove_fast(selection, found)
                                        case None => {}
                                    }
                                }
                                else {
                                    array_add(selection, item.id)
                                }
                            }
                            else {
                                array_resize(selection, 0)
                                array_add(selection, item.id)
                            }
                        }
                    }

                    if imgui.table_set_column_index(g, 1) {
                        imgui.text_unformatted(g, item.name)
                    }

                    /*
                     * Here we demonstrate marking our data set as needing to be sorted again if we modified a quantity,
                     * and we are currently sorting on the column showing the Quantity.
                     * To avoid triggering a sort while holding the button, we only trigger it when the button has been
                     * released. You will probably need some extra logic if you want to automatically sort when a
                     * specific entry changes.
                     */
                    if imgui.table_set_column_index(g, 2) {
                        if imgui.small_button(g, "Chop") {
                            item.quantity += 1
                        }
                        if sorts_specs_using_quantity && imgui.is_item_deactivated(g) {
                            s.items_need_sort = true
                        }
                        imgui.same_line(g)
                        if imgui.small_button(g, "Eat") {
                            item.quantity -= 1
                        }
                        if sorts_specs_using_quantity && imgui.is_item_deactivated(g) {
                            s.items_need_sort = true
                        }
                    }

                    if imgui.table_set_column_index(g, 3) {
                        imgui.text(g, "%", item.quantity)
                    }

                    _ = imgui.table_set_column_index(g, 4)
                    if s.show_wrapped_text {
                        imgui.text_wrapped(g, "Lorem ipsum dolor sit amet")
                    }
                    else {
                        imgui.text(g, "Lorem ipsum dolor sit amet")
                    }

                    if imgui.table_set_column_index(g, 5) {
                        imgui.text(g, "1234")
                    }

                    imgui.pop_id(g)
                }
            }
            while imgui.list_clipper_step(g, &clipper)
            imgui.free_list_clipper(g, &clipper)

            // Store some info to display debug details below
            table_scroll_cur = f32.[imgui.get_scroll_x(g), imgui.get_scroll_y(g)]
            table_scroll_max = f32.[imgui.get_scroll_max_x(g), imgui.get_scroll_max_y(g)]
            table_draw_list = imgui.get_window_draw_list(g)
            imgui.end_table(g)
        }
        _ = imgui.checkbox(g, "Debug details", &s.show_debug_details)
        match table_draw_list {
            case Some(table_draw_list) => {
                if s.show_debug_details {
                    imgui.same_line(g, 0.0, 0.0)
                    table_draw_list_draw_cmd_count :: cast[i32](table_draw_list.cmd_buffer.count)
                    if table_draw_list == parent_draw_list {
                        imgui.text(
                            g,
                            ": DrawCmd: +% (in same window)",
                            table_draw_list_draw_cmd_count - parent_draw_list_draw_cmd_count
                        )
                    }
                    else {
                        imgui.text(
                            g,
                            ": DrawCmd: +% (in child window), Scroll: (%{.0}/%{.0}) (%{.0}/%{.0})",
                            table_draw_list_draw_cmd_count - 1,
                            table_scroll_cur.x,
                            table_scroll_max.x,
                            table_scroll_cur.y,
                            table_scroll_max.y
                        )
                    }
                }
            }
            case None => {}
        }
        imgui.tree_pop(g)
    }

    imgui.pop_id(g)

    demo_window_columns(g, &state.demo_window_columns)

    if state.disable_indent {
        imgui.pop_style_var(g)
    }
}
