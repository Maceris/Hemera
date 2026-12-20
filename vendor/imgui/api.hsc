package imgui

import runtime from "base:runtime"
import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui.h, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.h's types, enums, flags, macros and inline functions.
 */

/** ImVec2: a point or a size, in pixels; x and y. Its arithmetic and swizzles are Hemera's own. */
ImVec2 :: alias f32[2]

/** ImVec4: a clip rectangle (x1, y1, x2, y2), or a colour (r, g, b, a) from 0 to 1. */
ImVec4 :: alias f32[4]

/** IM_COL32. */
im_col32 :: fn(r : u32, g : u32, b : u32, a : u32) -> u32 {
    return (a << 24) | (b << 16) | (g << 8) | r
}

// [SECTION] Forward declarations and basic types

/** A unique ID used by widgets (typically the result of hashing a stack of string) */
ImGuiID :: alias u32

/** -> enum ImDrawFlags_          // Flags: for ImDrawList functions */
ImDrawFlags :: distinct alias u32

/** -> enum ImDrawTextFlags_      // Internal, do not use! */
ImDrawTextFlags :: distinct alias u32

/** -> enum ImFontFlags_          // Flags: for ImFont */
ImFontFlags :: distinct alias u32

/** -> enum ImFontAtlasFlags_     // Flags: for ImFontAtlas */
ImFontAtlasFlags :: distinct alias u32

/** -> enum ImGuiBackendFlags_    // Flags: for io.backend_flags */
ImGuiBackendFlags :: distinct alias u32

/** -> enum ImGuiButtonFlags_     // Flags: for invisible_button() */
ImGuiButtonFlags :: distinct alias u32

/** -> enum ImGuiChildFlags_      // Flags: for begin_child() */
ImGuiChildFlags :: distinct alias u32

/** -> enum ImGuiColorEditFlags_  // Flags: for color_edit4(), color_picker4(), io.config_color_edit_flags etc. */
ImGuiColorEditFlags :: distinct alias u32

/** -> enum ImGuiConfigFlags_     // Flags: for io.config_flags */
ImGuiConfigFlags :: distinct alias u32

/** -> enum ImGuiComboFlags_      // Flags: for begin_combo() */
ImGuiComboFlags :: distinct alias u32

/** -> enum ImGuiDockNodeFlags_   // Flags: for dock_space() */
ImGuiDockNodeFlags :: distinct alias u32

/** -> enum ImGuiDragDropFlags_   // Flags: for begin_drag_drop_source(), accept_drag_drop_payload() */
ImGuiDragDropFlags :: distinct alias u32

/** -> enum ImGuiFocusedFlags_    // Flags: for is_window_focused() */
ImGuiFocusedFlags :: distinct alias u32

/** -> enum ImGuiHoveredFlags_    // Flags: for is_item_hovered(), is_window_hovered() etc. */
ImGuiHoveredFlags :: distinct alias u32

/** -> enum ImGuiInputFlags_      // Flags: for shortcut(), set_next_item_shortcut() */
ImGuiInputFlags :: distinct alias u32

/** -> enum ImGuiInputTextFlags_  // Flags: for input_text(), input_text_multiline() */
ImGuiInputTextFlags :: distinct alias u32

/** -> enum ImGuiItemFlags_       // Flags: for push_item_flag(), shared by all items */
ImGuiItemFlags :: distinct alias u32

/**
 * -> ImGuiKey | ImGuiMod_XXX    // Flags: for is_key_chord_pressed(), shortcut() etc. a ImGuiKey optionally OR-ed with
 * one or more ImGuiMod_XXX values.
 */
ImGuiKeyChord :: distinct alias u32

/** -> enum ImGuiListClipperFlags_// Flags: for ImGuiListClipper */
ImGuiListClipperFlags :: distinct alias u32

/** -> enum ImGuiPopupFlags_      // Flags: for OpenPopup*(), BeginPopupContext*(), is_popup_open() */
ImGuiPopupFlags :: distinct alias u32

/** -> enum ImGuiMultiSelectFlags_// Flags: for begin_multi_select() */
ImGuiMultiSelectFlags :: distinct alias u32

/** -> enum ImGuiSelectableFlags_ // Flags: for selectable() */
ImGuiSelectableFlags :: distinct alias u32

/** -> enum ImGuiSliderFlags_     // Flags: for drag_float(), drag_int(), slider_float(), slider_int() etc. */
ImGuiSliderFlags :: distinct alias u32

/** -> enum ImGuiTabBarFlags_     // Flags: for begin_tab_bar() */
ImGuiTabBarFlags :: distinct alias u32

/** -> enum ImGuiTabItemFlags_    // Flags: for begin_tab_item() */
ImGuiTabItemFlags :: distinct alias u32

/** -> enum ImGuiTableFlags_      // Flags: For begin_table() */
ImGuiTableFlags :: distinct alias u32

/** -> enum ImGuiTableColumnFlags_// Flags: For table_setup_column() */
ImGuiTableColumnFlags :: distinct alias u32

/** -> enum ImGuiTableRowFlags_   // Flags: For table_next_row() */
ImGuiTableRowFlags :: distinct alias u32

/** -> enum ImGuiTreeNodeFlags_   // Flags: for tree_node(), tree_node_ex(), collapsing_header() */
ImGuiTreeNodeFlags :: distinct alias u32

/** -> enum ImGuiViewportFlags_   // Flags: for ImGuiViewport */
ImGuiViewportFlags :: distinct alias u32

/** -> enum ImGuiWindowFlags_     // Flags: for begin(), begin_child() */
ImGuiWindowFlags :: distinct alias u32

ImGuiSelectionUserData :: alias i64

/** Callback function for input_text() */
ImGuiInputTextCallback :: alias fn(data : ptr[mut ImGuiInputTextCallbackData]) -> i32

/** Callback function for set_next_window_size_constraints() */
ImGuiSizeCallback :: alias fn(data : ptr[mut ImGuiSizeCallbackData])

// [SECTION] Texture identifiers (ImTextureID, ImTextureRef)

/** Default: store up to 64-bits (any pointer or integer). A majority of backends are ok with that. */
ImTextureID :: alias u64

ImTextureID_Invalid :: cast[ImTextureID](0)

ImTextureRef :: struct {
    /**
     * A texture, generally owned by a ImFontAtlas. Will convert to ImTextureID during render loop, after texture has
     * been uploaded.
     */
    tex_data : ptr[mut ImTextureData]?,
    /**
     * _OR_ Low-level backend texture identifier, if already uploaded or created by user/app. Generally provided to e.g.
     * ImGui::Image() calls.
     */
    tex_id : ImTextureID = ImTextureID_Invalid,
}

// [SECTION] Dear ImGui end-user API functions

// [SECTION] Flags & Enumerations

/*
 * Flags for begin()
 * (Those are per-window flags. There are shared flags in ImGuiIO: io.config_windows_resize_from_edges and
 * io.config_windows_move_from_title_bar_only)
 */
ImGuiWindowFlags_None : ImGuiWindowFlags : 0
/** Disable title-bar */
ImGuiWindowFlags_NoTitleBar : ImGuiWindowFlags : 1 << 0
/** Disable user resizing with the lower-right grip */
ImGuiWindowFlags_NoResize : ImGuiWindowFlags : 1 << 1
/** Disable user moving the window */
ImGuiWindowFlags_NoMove : ImGuiWindowFlags : 1 << 2
/** Disable scrollbars (window can still scroll with mouse or programmatically) */
ImGuiWindowFlags_NoScrollbar : ImGuiWindowFlags : 1 << 3
/**
 * Disable user vertically scrolling with mouse wheel. On child window, mouse wheel will be forwarded to the parent
 * unless NoScrollbar is also set.
 */
ImGuiWindowFlags_NoScrollWithMouse : ImGuiWindowFlags : 1 << 4
/**
 * Disable user collapsing window by double-clicking on it. Also referred to as Window Menu Button (e.g. within a
 * docking node).
 */
ImGuiWindowFlags_NoCollapse : ImGuiWindowFlags : 1 << 5
/** Resize every window to its content every frame */
ImGuiWindowFlags_AlwaysAutoResize : ImGuiWindowFlags : 1 << 6
/**
 * Disable drawing background color (WindowBg, etc.) and outside border. Similar as using
 * set_next_window_bg_alpha(0.0f).
 */
ImGuiWindowFlags_NoBackground : ImGuiWindowFlags : 1 << 7
/** Never load/save settings in .ini file */
ImGuiWindowFlags_NoSavedSettings : ImGuiWindowFlags : 1 << 8
/** Disable catching mouse, hovering test with pass through. */
ImGuiWindowFlags_NoMouseInputs : ImGuiWindowFlags : 1 << 9
/** Has a menu-bar */
ImGuiWindowFlags_MenuBar : ImGuiWindowFlags : 1 << 10
/**
 * Allow horizontal scrollbar to appear (off by default). You may use set_next_window_content_size(ImVec2(width,0.0f));
 * prior to calling begin() to specify width. Read code in imgui_demo in the "Horizontal Scrolling" section.
 */
ImGuiWindowFlags_HorizontalScrollbar : ImGuiWindowFlags : 1 << 11
/** Disable taking focus when transitioning from hidden to visible state */
ImGuiWindowFlags_NoFocusOnAppearing : ImGuiWindowFlags : 1 << 12
/** Disable bringing window to front when taking focus (e.g. clicking on it or programmatically giving it focus) */
ImGuiWindowFlags_NoBringToFrontOnFocus : ImGuiWindowFlags : 1 << 13
/** Always show vertical scrollbar (even if ContentSize.y < Size.y) */
ImGuiWindowFlags_AlwaysVerticalScrollbar : ImGuiWindowFlags : 1 << 14
/** Always show horizontal scrollbar (even if ContentSize.x < Size.x) */
ImGuiWindowFlags_AlwaysHorizontalScrollbar : ImGuiWindowFlags : 1 << 15
/** No keyboard/gamepad navigation within the window */
ImGuiWindowFlags_NoNavInputs : ImGuiWindowFlags : 1 << 16
/** No focusing toward this window with keyboard/gamepad navigation (e.g. skipped by Ctrl+Tab) */
ImGuiWindowFlags_NoNavFocus : ImGuiWindowFlags : 1 << 17
/**
 * Display a dot next to the title. When used in a tab/docking context, tab is selected when clicking the X + closure is
 * not assumed (will wait for user to stop submitting the tab). Otherwise closure is assumed when pressing the X, so if
 * you keep submitting the tab may reappear at end of tab bar.
 */
ImGuiWindowFlags_UnsavedDocument : ImGuiWindowFlags : 1 << 18
/** Disable docking of this window */
ImGuiWindowFlags_NoDocking    : ImGuiWindowFlags : 1 << 19
ImGuiWindowFlags_NoNav        : ImGuiWindowFlags : ImGuiWindowFlags_NoNavInputs | ImGuiWindowFlags_NoNavFocus
ImGuiWindowFlags_NoDecoration : ImGuiWindowFlags : ImGuiWindowFlags_NoTitleBar
    | ImGuiWindowFlags_NoResize
    | ImGuiWindowFlags_NoScrollbar
    | ImGuiWindowFlags_NoCollapse
ImGuiWindowFlags_NoInputs     : ImGuiWindowFlags : ImGuiWindowFlags_NoMouseInputs
    | ImGuiWindowFlags_NoNavInputs
    | ImGuiWindowFlags_NoNavFocus
/** Don't use! For internal use by begin()/new_frame() */
ImGuiWindowFlags_DockNodeHost : ImGuiWindowFlags : 1 << 23
/** Don't use! For internal use by begin_child() */
ImGuiWindowFlags_ChildWindow : ImGuiWindowFlags : 1 << 24
/** Don't use! For internal use by begin_tooltip() */
ImGuiWindowFlags_Tooltip : ImGuiWindowFlags : 1 << 25
/** Don't use! For internal use by begin_popup() */
ImGuiWindowFlags_Popup : ImGuiWindowFlags : 1 << 26
/** Don't use! For internal use by begin_popup_modal() */
ImGuiWindowFlags_Modal : ImGuiWindowFlags : 1 << 27
/** Don't use! For internal use by begin_menu() */
ImGuiWindowFlags_ChildMenu : ImGuiWindowFlags : 1 << 28

/*
 * Flags for begin_child()
 * (Legacy: bit 0 must always correspond to ImGuiChildFlags_Borders to be backward compatible with old API using 'bool
 * border = false'.) About using AutoResizeX/AutoResizeY flags:
 * - May be combined with set_next_window_size_constraints() to set a min/max size for each axis (see
 *   "Demo->Child->Auto-resize with Constraints").
 * - Size measurement for a given axis is only performed when the child window is within visible boundaries, or is just
 *   appearing.
 * - This allows begin_child() to return false when not within boundaries (e.g. when scrolling), which is more optimal.
 *   BUT it won't update its auto-size while clipped.
 * While not perfect, it is a better default behavior as the always-on performance gain is more valuable than the
 * occasional "resizing after becoming visible again" glitch.
 * - You may also use ImGuiChildFlags_AlwaysAutoResize to force an update even when child window is not in view.
 * HOWEVER PLEASE UNDERSTAND THAT DOING SO WILL PREVENT begin_child() FROM EVER RETURNING FALSE, disabling benefits of
 * coarse clipping.
 */
ImGuiChildFlags_None : ImGuiChildFlags : 0
/** Show an outer border and enable WindowPadding. (IMPORTANT: this is always == 1 == true for legacy reason) */
ImGuiChildFlags_Borders : ImGuiChildFlags : 1 << 0
/**
 * Pad with style.window_padding even if no border are drawn (no padding by default for non-bordered child windows
 * because it makes more sense)
 */
ImGuiChildFlags_AlwaysUseWindowPadding : ImGuiChildFlags : 1 << 1
/**
 * Allow resize from right border (layout direction). Enable .ini saving (unless ImGuiWindowFlags_NoSavedSettings passed
 * to window flags)
 */
ImGuiChildFlags_ResizeX : ImGuiChildFlags : 1 << 2
/** Allow resize from bottom border (layout direction). " */
ImGuiChildFlags_ResizeY : ImGuiChildFlags : 1 << 3
/** Enable auto-resizing width. Read "IMPORTANT: Size measurement" details above. */
ImGuiChildFlags_AutoResizeX : ImGuiChildFlags : 1 << 4
/** Enable auto-resizing height. Read "IMPORTANT: Size measurement" details above. */
ImGuiChildFlags_AutoResizeY : ImGuiChildFlags : 1 << 5
/**
 * Combined with AutoResizeX/AutoResizeY. Always measure size even when child is hidden, always return true, always
 * disable clipping optimization! NOT RECOMMENDED.
 */
ImGuiChildFlags_AlwaysAutoResize : ImGuiChildFlags : 1 << 6
/**
 * Style the child window like a framed item: use FrameBg, FrameRounding, FrameBorderSize, FramePadding instead of
 * ChildBg, ChildRounding, ChildBorderSize, WindowPadding.
 */
ImGuiChildFlags_FrameStyle : ImGuiChildFlags : 1 << 7
/**
 * [BETA] Share focus scope, allow keyboard/gamepad navigation to cross over parent border to this child or between
 * sibling child windows.
 */
ImGuiChildFlags_NavFlattened : ImGuiChildFlags : 1 << 8

/*
 * Flags for push_item_flag()
 * (Those are shared by all submitted items)
 */
/** Default: */
ImGuiItemFlags_None : ImGuiItemFlags : 0
/** false    // Disable keyboard tabbing. This is a "lighter" version of ImGuiItemFlags_NoNav. */
ImGuiItemFlags_NoTabStop : ImGuiItemFlags : 1 << 0
/**
 * false    // Disable any form of focusing: keyboard/gamepad directional navigation and set_keyboard_focus_here()
 * calls.
 */
ImGuiItemFlags_NoNav : ImGuiItemFlags : 1 << 1
/** false    // Disable item being a candidate for default focus (e.g. used by title bar items). */
ImGuiItemFlags_NoNavDefaultFocus : ImGuiItemFlags : 1 << 2
/**
 * false    // Any button-like behavior will have repeat mode enabled (based on io.key_repeat_delay and
 * io.key_repeat_rate values). Note that you can also call is_item_active() after any button to tell if it is being
 * held.
 */
ImGuiItemFlags_ButtonRepeat : ImGuiItemFlags : 1 << 3
/** true     // menu_item()/selectable() automatically close their parent popup window. */
ImGuiItemFlags_AutoClosePopups : ImGuiItemFlags : 1 << 4
/**
 * false    // Allow submitting an item with the same identifier as an item already submitted this frame without
 * triggering a warning tooltip if io.config_debug_highlight_id_conflicts is set.
 */
ImGuiItemFlags_AllowDuplicateId : ImGuiItemFlags : 1 << 5
/**
 * false    // [Internal] Disable interactions. DOES NOT affect visuals. This is used by begin_disabled()/end_disabled()
 * and only provided here so you can read back via get_item_flags().
 */
ImGuiItemFlags_Disabled : ImGuiItemFlags : 1 << 6
/**
 * true     // InputText: apply keyboard edits to backing value while typing. Otherwise, edits are applied when
 * validating, tabbing out or losing focus.
 */
ImGuiItemFlags_LiveEditOnInputText : ImGuiItemFlags : 1 << 7
/**
 * false    // DragXXX, SliderXXX, InputScalar: apply keyboard edits to backing value while typing. Otherwise, edits are
 * applied when validating, tabbing out or losing focus.
 */
ImGuiItemFlags_LiveEditOnInputScalar : ImGuiItemFlags : 1 << 8
ImGuiItemFlags_LiveEditOnInput : ImGuiItemFlags : ImGuiItemFlags_LiveEditOnInputText
    | ImGuiItemFlags_LiveEditOnInputScalar
/**
 * false    // [BETA] Represent a mixed/indeterminate value. Replace value label with "-" and apply edits on validation.
 */
ImGuiItemFlags_MixedValue : ImGuiItemFlags : 1 << 9

/*
 * Flags for input_text()
 * (Those are per-item flags. There are shared flags in ImGuiIO: io.config_input_text_cursor_blink and
 * io.config_input_text_enter_keep_active)
 */
ImGuiInputTextFlags_None : ImGuiInputTextFlags : 0
/** Allow 0123456789.+-* / */
ImGuiInputTextFlags_CharsDecimal : ImGuiInputTextFlags : 1 << 0
/** Allow 0123456789ABCDEFabcdef */
ImGuiInputTextFlags_CharsHexadecimal : ImGuiInputTextFlags : 1 << 1
/** Allow 0123456789.+-* /eE (Scientific notation input) */
ImGuiInputTextFlags_CharsScientific : ImGuiInputTextFlags : 1 << 2
/** Turn a..z into A..Z */
ImGuiInputTextFlags_CharsUppercase : ImGuiInputTextFlags : 1 << 3
/** Filter out spaces, tabs */
ImGuiInputTextFlags_CharsNoBlank : ImGuiInputTextFlags : 1 << 4
/** Pressing TAB input a '\t' character into the text field */
ImGuiInputTextFlags_AllowTabInput : ImGuiInputTextFlags : 1 << 5
/**
 * Return 'true' when Enter is pressed (as opposed to every time the value was modified). Consider disabling LiveEdit!
 * or using is_item_deactivated_after_edit() instead!
 */
ImGuiInputTextFlags_EnterReturnsTrue : ImGuiInputTextFlags : 1 << 6
/**
 * Escape key clears content if not empty, and deactivate otherwise (contrast to default behavior of Escape to revert)
 */
ImGuiInputTextFlags_EscapeClearsAll : ImGuiInputTextFlags : 1 << 7
/**
 * In multi-line mode: validate with Enter, add new line with Ctrl+Enter (default is opposite: validate with Ctrl+Enter,
 * add line with Enter). Note that Shift+Enter always enter a new line either way.
 */
ImGuiInputTextFlags_CtrlEnterForNewLine : ImGuiInputTextFlags : 1 << 8
/** Read-only mode */
ImGuiInputTextFlags_ReadOnly : ImGuiInputTextFlags : 1 << 9
/** Password mode, display all characters as '*', disable copy */
ImGuiInputTextFlags_Password : ImGuiInputTextFlags : 1 << 10
/** Overwrite mode */
ImGuiInputTextFlags_AlwaysOverwrite : ImGuiInputTextFlags : 1 << 11
/** Select entire text when first taking mouse focus */
ImGuiInputTextFlags_AutoSelectAll : ImGuiInputTextFlags : 1 << 12
/** input_float(), input_int(), input_scalar() etc. only: parse empty string as zero value. */
ImGuiInputTextFlags_ParseEmptyRefVal : ImGuiInputTextFlags : 1 << 13
/**
 * input_float(), input_int(), input_scalar() etc. only: when value is zero, do not display it. Generally used with
 * ImGuiInputTextFlags_ParseEmptyRefVal.
 */
ImGuiInputTextFlags_DisplayEmptyRefVal : ImGuiInputTextFlags : 1 << 14
/** Disable following the cursor horizontally */
ImGuiInputTextFlags_NoHorizontalScroll : ImGuiInputTextFlags : 1 << 15
/**
 * Disable undo/redo. Note that input text owns the text data while active, if you want to provide your own undo/redo
 * stack you need e.g. to call clear_active_id().
 */
ImGuiInputTextFlags_NoUndoRedo : ImGuiInputTextFlags : 1 << 16
/**
 * When text doesn't fit, elide left side to ensure right side stays visible. Useful for path/filenames. Single-line
 * only!
 */
ImGuiInputTextFlags_ElideLeft : ImGuiInputTextFlags : 1 << 17
/** Callback on pressing TAB (for completion handling) */
ImGuiInputTextFlags_CallbackCompletion : ImGuiInputTextFlags : 1 << 18
/** Callback on pressing Up/Down arrows (for history handling) */
ImGuiInputTextFlags_CallbackHistory : ImGuiInputTextFlags : 1 << 19
/** Callback on each iteration. User code may query cursor position, modify text buffer. */
ImGuiInputTextFlags_CallbackAlways : ImGuiInputTextFlags : 1 << 20
/**
 * Callback on character inputs to replace or discard them. Modify 'EventChar' to replace or discard, or return 1 in
 * callback to discard.
 */
ImGuiInputTextFlags_CallbackCharFilter : ImGuiInputTextFlags : 1 << 21
/**
 * Callback on buffer capacity changes request (beyond 'buf_size' parameter value), allowing the string to grow. Notify
 * when the string wants to be resized (for string types which hold a cache of their Size). You will be provided a new
 * BufSize in the callback and NEED to honor it. (see misc/cpp/imgui_stdlib.h for an example of using this)
 */
ImGuiInputTextFlags_CallbackResize : ImGuiInputTextFlags : 1 << 22
/**
 * Callback on any edit. Note that input_text() already returns true on edit + you can always use is_item_edited(). The
 * callback is useful to manipulate the underlying buffer while focus is active.
 */
ImGuiInputTextFlags_CallbackEdit : ImGuiInputTextFlags : 1 << 23
/** input_text_multiline(): word-wrap lines that are too long. */
ImGuiInputTextFlags_WordWrap : ImGuiInputTextFlags : 1 << 24

// Flags for tree_node_ex(), collapsing_header*()
ImGuiTreeNodeFlags_None : ImGuiTreeNodeFlags : 0
/** Draw as selected */
ImGuiTreeNodeFlags_Selected : ImGuiTreeNodeFlags : 1 << 0
/** Draw frame with background (e.g. for CollapsingHeader) */
ImGuiTreeNodeFlags_Framed : ImGuiTreeNodeFlags : 1 << 1
/**
 * Hit testing will allow subsequent widgets to overlap this one. Require previous frame HoveredId to match before being
 * usable. Shortcut to calling set_next_item_allow_overlap().
 */
ImGuiTreeNodeFlags_AllowOverlap : ImGuiTreeNodeFlags : 1 << 2
/** Don't do a tree_push() when open (e.g. for CollapsingHeader) = no extra indent nor pushing on ID stack */
ImGuiTreeNodeFlags_NoTreePushOnOpen : ImGuiTreeNodeFlags : 1 << 3
/**
 * Don't automatically and temporarily open node when Logging is active (by default logging will automatically open tree
 * nodes)
 */
ImGuiTreeNodeFlags_NoAutoOpenOnLog : ImGuiTreeNodeFlags : 1 << 4
/** Default node to be open */
ImGuiTreeNodeFlags_DefaultOpen : ImGuiTreeNodeFlags : 1 << 5
/**
 * Open on double-click instead of simple click (default for multi-select unless any _OpenOnXXX behavior is set
 * explicitly). Both behaviors may be combined.
 */
ImGuiTreeNodeFlags_OpenOnDoubleClick : ImGuiTreeNodeFlags : 1 << 6
/**
 * Open when clicking on the arrow part (default for multi-select unless any _OpenOnXXX behavior is set explicitly).
 * Both behaviors may be combined.
 */
ImGuiTreeNodeFlags_OpenOnArrow : ImGuiTreeNodeFlags : 1 << 7
/**
 * No collapsing, no arrow (use as a convenience for leaf nodes). Note: will always open a tree/id scope and return
 * true. If you never use that scope, add ImGuiTreeNodeFlags_NoTreePushOnOpen.
 */
ImGuiTreeNodeFlags_Leaf : ImGuiTreeNodeFlags : 1 << 8
/**
 * Display a bullet instead of arrow. IMPORTANT: node can still be marked open/close if you don't set the _Leaf flag!
 */
ImGuiTreeNodeFlags_Bullet : ImGuiTreeNodeFlags : 1 << 9
/**
 * Use FramePadding (even for an unframed text node) to vertically align text baseline to regular widget height.
 * Equivalent to calling align_text_to_frame_padding() before the node.
 */
ImGuiTreeNodeFlags_FramePadding : ImGuiTreeNodeFlags : 1 << 10
/**
 * Extend hit box to the right-most edge, even if not framed. This is not the default in order to allow adding other
 * items on the same line without using AllowOverlap mode.
 */
ImGuiTreeNodeFlags_SpanAvailWidth : ImGuiTreeNodeFlags : 1 << 11
/** Extend hit box to the left-most and right-most edges (cover the indent area). */
ImGuiTreeNodeFlags_SpanFullWidth : ImGuiTreeNodeFlags : 1 << 12
/** Narrow hit box + narrow hovering highlight, will only cover the label text. */
ImGuiTreeNodeFlags_SpanLabelWidth : ImGuiTreeNodeFlags : 1 << 13
/** Frame will span all columns of its container table (label will still fit in current column) */
ImGuiTreeNodeFlags_SpanAllColumns : ImGuiTreeNodeFlags : 1 << 14
/** Label will span all columns of its container table */
ImGuiTreeNodeFlags_LabelSpanAllColumns : ImGuiTreeNodeFlags : 1 << 15
/**
 * Nav: left arrow moves back to parent. This is processed in tree_pop() when there's an unfulfilled Left nav request
 * remaining.
 */
ImGuiTreeNodeFlags_NavLeftJumpsToParent : ImGuiTreeNodeFlags : 1 << 17
ImGuiTreeNodeFlags_CollapsingHeader : ImGuiTreeNodeFlags : ImGuiTreeNodeFlags_Framed
    | ImGuiTreeNodeFlags_NoTreePushOnOpen
    | ImGuiTreeNodeFlags_NoAutoOpenOnLog
/** No lines drawn */
ImGuiTreeNodeFlags_DrawLinesNone : ImGuiTreeNodeFlags : 1 << 18
/**
 * Horizontal lines to child nodes. Vertical line drawn down to tree_pop() position: cover full contents. Faster (for
 * large trees).
 */
ImGuiTreeNodeFlags_DrawLinesFull : ImGuiTreeNodeFlags : 1 << 19
/** Horizontal lines to child nodes. Vertical line drawn down to bottom-most child node. Slower (for large trees). */
ImGuiTreeNodeFlags_DrawLinesToNodes : ImGuiTreeNodeFlags : 1 << 20

/*
 * Flags for OpenPopup*(), BeginPopupContext*(), is_popup_open() functions.
 * - IMPORTANT: If you ever used the left mouse button with BeginPopupContextXXX() helpers before 1.92.6: Read "API
 *   BREAKING CHANGES" 2026/01/07 (1.92.6) entry in imgui.cpp or GitHub topic #9157.
 * - Multiple buttons currently cannot be combined/or-ed in those functions (we could allow it later).
 */
ImGuiPopupFlags_None : ImGuiPopupFlags : 0
/** For BeginPopupContext*(): open on Left Mouse release. Only one button allowed! */
ImGuiPopupFlags_MouseButtonLeft : ImGuiPopupFlags : 1 << 2
/** For BeginPopupContext*(): open on Right Mouse release. Only one button allowed! (default) */
ImGuiPopupFlags_MouseButtonRight : ImGuiPopupFlags : 2 << 2
/** For BeginPopupContext*(): open on Middle Mouse release. Only one button allowed! */
ImGuiPopupFlags_MouseButtonMiddle : ImGuiPopupFlags : 3 << 2
/**
 * For OpenPopup*(), BeginPopupContext*(): don't reopen same popup if already open (won't reposition, won't reinitialize
 * navigation)
 */
ImGuiPopupFlags_NoReopen : ImGuiPopupFlags : 1 << 5
/**
 * For OpenPopup*(), BeginPopupContext*(): don't open if there's already a popup at the same level of the popup stack
 */
ImGuiPopupFlags_NoOpenOverExistingPopup : ImGuiPopupFlags : 1 << 7
/** For begin_popup_context_window(): don't return true when hovering items, only when hovering empty space */
ImGuiPopupFlags_NoOpenOverItems : ImGuiPopupFlags : 1 << 8
/** For is_popup_open(): ignore the ImGuiID parameter and test for any popup. */
ImGuiPopupFlags_AnyPopupId : ImGuiPopupFlags : 1 << 10
/** For is_popup_open(): search/test at any level of the popup stack (default test in the current level) */
ImGuiPopupFlags_AnyPopupLevel : ImGuiPopupFlags : 1 << 11
ImGuiPopupFlags_AnyPopup : ImGuiPopupFlags : ImGuiPopupFlags_AnyPopupId | ImGuiPopupFlags_AnyPopupLevel
/** [Internal] */
ImGuiPopupFlags_MouseButtonShift_ : ImGuiPopupFlags : 2
/** [Internal] */
ImGuiPopupFlags_MouseButtonMask_ : ImGuiPopupFlags : 0x0C
/** [Internal] Reserve legacy bits 0-1 to detect incorrectly passing 1 or 2 to the function. */
ImGuiPopupFlags_InvalidMask_ : ImGuiPopupFlags : 0x03

// Flags for selectable()
ImGuiSelectableFlags_None : ImGuiSelectableFlags : 0
/** Clicking this doesn't close parent popup window (overrides ImGuiItemFlags_AutoClosePopups) */
ImGuiSelectableFlags_NoAutoClosePopups : ImGuiSelectableFlags : 1 << 0
/** Frame will span all columns of its container table (text will still fit in current column) */
ImGuiSelectableFlags_SpanAllColumns : ImGuiSelectableFlags : 1 << 1
/** Generate press events on double clicks too */
ImGuiSelectableFlags_AllowDoubleClick : ImGuiSelectableFlags : 1 << 2
/** Cannot be selected, display grayed out text */
ImGuiSelectableFlags_Disabled : ImGuiSelectableFlags : 1 << 3
/**
 * Hit testing will allow subsequent widgets to overlap this one. Require previous frame HoveredId to match before being
 * usable. Shortcut to calling set_next_item_allow_overlap().
 */
ImGuiSelectableFlags_AllowOverlap : ImGuiSelectableFlags : 1 << 4
/** Make the item be displayed as if it is hovered */
ImGuiSelectableFlags_Highlight : ImGuiSelectableFlags : 1 << 5
/** Auto-select when moved into, unless Ctrl is held. Automatic when in a begin_multi_select() block. */
ImGuiSelectableFlags_SelectOnNav : ImGuiSelectableFlags : 1 << 6

// Flags for begin_combo()
ImGuiComboFlags_None : ImGuiComboFlags : 0
/** Align the popup toward the left by default */
ImGuiComboFlags_PopupAlignLeft : ImGuiComboFlags : 1 << 0
/**
 * Max ~4 items visible. Tip: If you want your combo popup to be a specific size you can use
 * set_next_window_size_constraints() prior to calling begin_combo()
 */
ImGuiComboFlags_HeightSmall : ImGuiComboFlags : 1 << 1
/** Max ~8 items visible (default) */
ImGuiComboFlags_HeightRegular : ImGuiComboFlags : 1 << 2
/** Max ~20 items visible */
ImGuiComboFlags_HeightLarge : ImGuiComboFlags : 1 << 3
/** As many fitting items as possible */
ImGuiComboFlags_HeightLargest : ImGuiComboFlags : 1 << 4
/** Display on the preview box without the square arrow button */
ImGuiComboFlags_NoArrowButton : ImGuiComboFlags : 1 << 5
/** Display only a square arrow button */
ImGuiComboFlags_NoPreview : ImGuiComboFlags : 1 << 6
/** Width dynamically calculated from preview contents */
ImGuiComboFlags_WidthFitPreview : ImGuiComboFlags : 1 << 7
ImGuiComboFlags_HeightMask_ : ImGuiComboFlags : ImGuiComboFlags_HeightSmall
    | ImGuiComboFlags_HeightRegular
    | ImGuiComboFlags_HeightLarge
    | ImGuiComboFlags_HeightLargest

// Flags for begin_tab_bar()
ImGuiTabBarFlags_None : ImGuiTabBarFlags : 0
/** Allow manually dragging tabs to re-order them + New tabs are appended at the end of list */
ImGuiTabBarFlags_Reorderable : ImGuiTabBarFlags : 1 << 0
/** Automatically select new tabs when they appear */
ImGuiTabBarFlags_AutoSelectNewTabs : ImGuiTabBarFlags : 1 << 1
/** Disable buttons to open the tab list popup */
ImGuiTabBarFlags_TabListPopupButton : ImGuiTabBarFlags : 1 << 2
/**
 * Disable behavior of closing tabs (that are submitted with p_open != NULL) with middle mouse button. You may handle
 * this behavior manually on user's side with if (is_item_hovered() && is_mouse_clicked(2)) *p_open = false.
 */
ImGuiTabBarFlags_NoCloseWithMiddleMouseButton : ImGuiTabBarFlags : 1 << 3
/** Disable scrolling buttons (apply when fitting policy is ImGuiTabBarFlags_FittingPolicyScroll) */
ImGuiTabBarFlags_NoTabListScrollingButtons : ImGuiTabBarFlags : 1 << 4
/** Disable tooltips when hovering a tab */
ImGuiTabBarFlags_NoTooltip : ImGuiTabBarFlags : 1 << 5
/** Draw selected overline markers over selected tab */
ImGuiTabBarFlags_DrawSelectedOverline : ImGuiTabBarFlags : 1 << 6
/**
 * Shrink down tabs when they don't fit, until width is style.tab_min_width_shrink, then enable scrolling. Setting
 * TabMinWidthShrink to FLT_MAX makes this behave like ImGuiTabBarFlags_FittingPolicyScroll.
 */
ImGuiTabBarFlags_FittingPolicyMixed : ImGuiTabBarFlags : 1 << 7
/** Shrink down tabs when they don't fit */
ImGuiTabBarFlags_FittingPolicyShrink : ImGuiTabBarFlags : 1 << 8
/** Enable scrolling buttons when tabs don't fit */
ImGuiTabBarFlags_FittingPolicyScroll : ImGuiTabBarFlags : 1 << 9
ImGuiTabBarFlags_FittingPolicyMask_ : ImGuiTabBarFlags : ImGuiTabBarFlags_FittingPolicyMixed
    | ImGuiTabBarFlags_FittingPolicyShrink
    | ImGuiTabBarFlags_FittingPolicyScroll
ImGuiTabBarFlags_FittingPolicyDefault_ : ImGuiTabBarFlags : ImGuiTabBarFlags_FittingPolicyMixed

// Flags for begin_tab_item()
ImGuiTabItemFlags_None : ImGuiTabItemFlags : 0
/** Display a dot next to the title + set ImGuiTabItemFlags_NoAssumedClosure. */
ImGuiTabItemFlags_UnsavedDocument : ImGuiTabItemFlags : 1 << 0
/** Trigger flag to programmatically make the tab selected when calling begin_tab_item() */
ImGuiTabItemFlags_SetSelected : ImGuiTabItemFlags : 1 << 1
/**
 * Disable behavior of closing tabs (that are submitted with p_open != NULL) with middle mouse button. You may handle
 * this behavior manually on user's side with if (is_item_hovered() && is_mouse_clicked(2)) *p_open = false.
 */
ImGuiTabItemFlags_NoCloseWithMiddleMouseButton : ImGuiTabItemFlags : 1 << 2
/** Don't call push_id()/pop_id() on begin_tab_item()/end_tab_item() */
ImGuiTabItemFlags_NoPushId : ImGuiTabItemFlags : 1 << 3
/** Disable tooltip for the given tab */
ImGuiTabItemFlags_NoTooltip : ImGuiTabItemFlags : 1 << 4
/** Disable reordering this tab or having another tab cross over this tab */
ImGuiTabItemFlags_NoReorder : ImGuiTabItemFlags : 1 << 5
/** Enforce the tab position to the left of the tab bar (after the tab list popup button) */
ImGuiTabItemFlags_Leading : ImGuiTabItemFlags : 1 << 6
/** Enforce the tab position to the right of the tab bar (before the scrolling buttons) */
ImGuiTabItemFlags_Trailing : ImGuiTabItemFlags : 1 << 7
/**
 * Tab is selected when trying to close + closure is not immediately assumed (will wait for user to stop submitting the
 * tab). Otherwise closure is assumed when pressing the X, so if you keep submitting the tab may reappear at end of tab
 * bar.
 */
ImGuiTabItemFlags_NoAssumedClosure : ImGuiTabItemFlags : 1 << 8

// Flags for is_window_focused()
ImGuiFocusedFlags_None : ImGuiFocusedFlags : 0
/** Return true if any children of the window is focused */
ImGuiFocusedFlags_ChildWindows : ImGuiFocusedFlags : 1 << 0
/** Test from root window (top most parent of the current hierarchy) */
ImGuiFocusedFlags_RootWindow : ImGuiFocusedFlags : 1 << 1
/**
 * Return true if any window is focused. Important: If you are trying to tell how to dispatch your low-level inputs, do
 * NOT use this. Use 'io.want_capture_mouse' instead! Please read the FAQ!
 */
ImGuiFocusedFlags_AnyWindow : ImGuiFocusedFlags : 1 << 2
/**
 * Do not consider popup hierarchy (do not treat popup emitter as parent of popup) (when used with _ChildWindows or
 * _RootWindow)
 */
ImGuiFocusedFlags_NoPopupHierarchy : ImGuiFocusedFlags : 1 << 3
/**
 * Consider docking hierarchy (treat dockspace host as parent of docked window) (when used with _ChildWindows or
 * _RootWindow)
 */
ImGuiFocusedFlags_DockHierarchy : ImGuiFocusedFlags : 1 << 4
ImGuiFocusedFlags_RootAndChildWindows : ImGuiFocusedFlags : ImGuiFocusedFlags_RootWindow
    | ImGuiFocusedFlags_ChildWindows

/*
 * Flags for is_item_hovered(), is_window_hovered()
 * Note: if you are trying to check whether your mouse should be dispatched to Dear ImGui or to your app, you should use
 * 'io.want_capture_mouse' instead! Please read the FAQ! Note: windows with the ImGuiWindowFlags_NoInputs flag are
 * ignored by is_window_hovered() calls.
 */
/**
 * Return true if directly over the item/window, not obstructed by another window, not obstructed by an active popup or
 * modal blocking inputs under them.
 */
ImGuiHoveredFlags_None : ImGuiHoveredFlags : 0
/** is_window_hovered() only: Return true if any children of the window is hovered */
ImGuiHoveredFlags_ChildWindows : ImGuiHoveredFlags : 1 << 0
/** is_window_hovered() only: Test from root window (top most parent of the current hierarchy) */
ImGuiHoveredFlags_RootWindow : ImGuiHoveredFlags : 1 << 1
/** is_window_hovered() only: Return true if any window is hovered */
ImGuiHoveredFlags_AnyWindow : ImGuiHoveredFlags : 1 << 2
/**
 * is_window_hovered() only: Do not consider popup hierarchy (do not treat popup emitter as parent of popup) (when used
 * with _ChildWindows or _RootWindow)
 */
ImGuiHoveredFlags_NoPopupHierarchy : ImGuiHoveredFlags : 1 << 3
/**
 * is_window_hovered() only: Consider docking hierarchy (treat dockspace host as parent of docked window) (when used
 * with _ChildWindows or _RootWindow)
 */
ImGuiHoveredFlags_DockHierarchy : ImGuiHoveredFlags : 1 << 4
/** Return true even if a popup window is normally blocking access to this item/window */
ImGuiHoveredFlags_AllowWhenBlockedByPopup : ImGuiHoveredFlags : 1 << 5
/** Return true even if an active item is blocking access to this item/window. Useful for Drag and Drop patterns. */
ImGuiHoveredFlags_AllowWhenBlockedByActiveItem : ImGuiHoveredFlags : 1 << 7
/**
 * is_item_hovered() only: Return true even if the item uses AllowOverlap mode and is overlapped by another hoverable
 * item.
 */
ImGuiHoveredFlags_AllowWhenOverlappedByItem : ImGuiHoveredFlags : 1 << 8
/** is_item_hovered() only: Return true even if the position is obstructed or overlapped by another window. */
ImGuiHoveredFlags_AllowWhenOverlappedByWindow : ImGuiHoveredFlags : 1 << 9
/** is_item_hovered() only: Return true even if the item is disabled */
ImGuiHoveredFlags_AllowWhenDisabled : ImGuiHoveredFlags : 1 << 10
/** is_item_hovered() only: Disable using keyboard/gamepad navigation state when active, always query mouse */
ImGuiHoveredFlags_NoNavOverride       : ImGuiHoveredFlags : 1 << 11
ImGuiHoveredFlags_AllowWhenOverlapped : ImGuiHoveredFlags : ImGuiHoveredFlags_AllowWhenOverlappedByItem
    | ImGuiHoveredFlags_AllowWhenOverlappedByWindow
ImGuiHoveredFlags_RectOnly            : ImGuiHoveredFlags : ImGuiHoveredFlags_AllowWhenBlockedByPopup
    | ImGuiHoveredFlags_AllowWhenBlockedByActiveItem
    | ImGuiHoveredFlags_AllowWhenOverlapped
ImGuiHoveredFlags_RootAndChildWindows : ImGuiHoveredFlags : ImGuiHoveredFlags_RootWindow
    | ImGuiHoveredFlags_ChildWindows
/** Shortcut for standard flags when using is_item_hovered() + set_tooltip() sequence. */
ImGuiHoveredFlags_ForTooltip : ImGuiHoveredFlags : 1 << 12
/**
 * Require mouse to be stationary for style.hover_stationary_delay (~0.15 sec) _at least one time_. After this, can move
 * on same item/window. Using the stationary test tends to reduces the need for a long delay.
 */
ImGuiHoveredFlags_Stationary : ImGuiHoveredFlags : 1 << 13
/** is_item_hovered() only: Return true immediately (default). As this is the default you generally ignore this. */
ImGuiHoveredFlags_DelayNone : ImGuiHoveredFlags : 1 << 14
/**
 * is_item_hovered() only: Return true after style.hover_delay_short elapsed (~0.15 sec) (shared between items) +
 * requires mouse to be stationary for style.hover_stationary_delay (once per item).
 */
ImGuiHoveredFlags_DelayShort : ImGuiHoveredFlags : 1 << 15
/**
 * is_item_hovered() only: Return true after style.hover_delay_normal elapsed (~0.40 sec) (shared between items) +
 * requires mouse to be stationary for style.hover_stationary_delay (once per item).
 */
ImGuiHoveredFlags_DelayNormal : ImGuiHoveredFlags : 1 << 16
/**
 * is_item_hovered() only: Disable shared delay system where moving from one item to the next keeps the previous timer
 * for a short time (standard for tooltips with long delays)
 */
ImGuiHoveredFlags_NoSharedDelay : ImGuiHoveredFlags : 1 << 17

/*
 * Flags for dock_space(), shared/inherited by child nodes.
 * (Some flags can be applied to individual nodes directly)
 * FIXME-DOCK: Also see ImGuiDockNodeFlagsPrivate_ which may involve using the WIP and internal DockBuilder api.
 */
ImGuiDockNodeFlags_None : ImGuiDockNodeFlags : 0
/** Don't display the dockspace node but keep it alive. Windows docked into this dockspace node won't be undocked. */
ImGuiDockNodeFlags_KeepAliveOnly : ImGuiDockNodeFlags : 1 << 0
/** Disable docking over the Central Node, which will be always kept empty. */
ImGuiDockNodeFlags_NoDockingOverCentralNode : ImGuiDockNodeFlags : 1 << 2
/**
 * Enable passthru dockspace: 1) dock_space() will render a ImGuiCol_WindowBg background covering everything except
 * the Central Node when empty. Meaning the host window should probably use set_next_window_bg_alpha(0.0f) prior to
 * begin() when using this. 2) When Central Node is empty: let inputs pass-through + won't display a DockingEmptyBg
 * background. See demo for details.
 */
ImGuiDockNodeFlags_PassthruCentralNode : ImGuiDockNodeFlags : 1 << 3
/** Disable other windows/nodes from splitting this node. */
ImGuiDockNodeFlags_NoDockingSplit : ImGuiDockNodeFlags : 1 << 4
/** Saved // Disable resizing node using the splitter/separators. Useful with programmatically set up dockspaces. */
ImGuiDockNodeFlags_NoResize : ImGuiDockNodeFlags : 1 << 5
/** Tab bar will automatically hide when there is a single window in the dock node. */
ImGuiDockNodeFlags_AutoHideTabBar : ImGuiDockNodeFlags : 1 << 6
/** Disable undocking this node. */
ImGuiDockNodeFlags_NoUndocking : ImGuiDockNodeFlags : 1 << 7

// Flags for begin_drag_drop_source(), accept_drag_drop_payload()
ImGuiDragDropFlags_None : ImGuiDragDropFlags : 0
/**
 * Disable preview tooltip. By default, a successful call to BeginDragDropSource opens a tooltip so you can display a
 * preview or description of the source contents. This flag disables this behavior.
 */
ImGuiDragDropFlags_SourceNoPreviewTooltip : ImGuiDragDropFlags : 1 << 0
/**
 * By default, when dragging we clear data so that is_item_hovered() will return false, to avoid subsequent user code
 * submitting tooltips. This flag disables this behavior so you can still call is_item_hovered() on the source item.
 */
ImGuiDragDropFlags_SourceNoDisableHover : ImGuiDragDropFlags : 1 << 1
/**
 * Disable the behavior that allows to open tree nodes and collapsing header by holding over them while dragging a
 * source item.
 */
ImGuiDragDropFlags_SourceNoHoldToOpenOthers : ImGuiDragDropFlags : 1 << 2
/**
 * Allow items such as text(), Image() that have no unique identifier to be used as drag source, by manufacturing a
 * temporary identifier based on their window-relative position. This is extremely unusual within the dear imgui
 * ecosystem and so we made it explicit.
 */
ImGuiDragDropFlags_SourceAllowNullID : ImGuiDragDropFlags : 1 << 3
/**
 * External source (from outside of dear imgui), won't attempt to read current item/window info. Will always return
 * true. Only one Extern source can be active simultaneously.
 */
ImGuiDragDropFlags_SourceExtern : ImGuiDragDropFlags : 1 << 4
/**
 * Automatically expire the payload if the source cease to be submitted (otherwise payloads are persisting while being
 * dragged)
 */
ImGuiDragDropFlags_PayloadAutoExpire : ImGuiDragDropFlags : 1 << 5
/** Hint to specify that the payload may not be copied outside current dear imgui context. */
ImGuiDragDropFlags_PayloadNoCrossContext : ImGuiDragDropFlags : 1 << 6
/** Hint to specify that the payload may not be copied outside current process. */
ImGuiDragDropFlags_PayloadNoCrossProcess : ImGuiDragDropFlags : 1 << 7
/**
 * accept_drag_drop_payload() will returns true even before the mouse button is released. You can then call IsDelivery()
 * to test if the payload needs to be delivered.
 */
ImGuiDragDropFlags_AcceptBeforeDelivery : ImGuiDragDropFlags : 1 << 10
/** Do not draw the default highlight rectangle when hovering over target. */
ImGuiDragDropFlags_AcceptNoDrawDefaultRect : ImGuiDragDropFlags : 1 << 11
/** Request hiding the BeginDragDropSource tooltip from the BeginDragDropTarget site. */
ImGuiDragDropFlags_AcceptNoPreviewTooltip : ImGuiDragDropFlags : 1 << 12
/** Accepting item will render as if hovered. Useful for e.g. a button() used as a drop target. */
ImGuiDragDropFlags_AcceptDrawAsHovered : ImGuiDragDropFlags : 1 << 13
/** For peeking ahead and inspecting the payload before delivery. */
ImGuiDragDropFlags_AcceptPeekOnly : ImGuiDragDropFlags : ImGuiDragDropFlags_AcceptBeforeDelivery
    | ImGuiDragDropFlags_AcceptNoDrawDefaultRect

/*
 * Standard Drag and Drop payload types. You can define you own payload types using short strings. Types starting with
 * '_' are defined by Dear ImGui.
 */
/** f32[3]: Standard type for colors, without alpha. User code may use this type. */
IMGUI_PAYLOAD_TYPE_COLOR_3F :: "_COL3F"
/** f32[4]: Standard type for colors. User code may use this type. */
IMGUI_PAYLOAD_TYPE_COLOR_4F :: "_COL4F"

// A primary data type
ImGuiDataType :: enum #backed_by(u32) {
    /** signed char / char (with sensible compilers) */
    S8,
    /** unsigned char */
    U8,
    /** short */
    S16,
    /** unsigned short */
    U16,
    /** int */
    S32,
    /** unsigned int */
    U32,
    /** long long / __int64 */
    S64,
    /** unsigned long long / unsigned __int64 */
    U64,
    /** float */
    Float,
    /** double */
    Double,
    /** bool (provided for user convenience, not supported by scalar widgets) */
    Bool,
    /** char* (provided for user convenience, not supported by scalar widgets) */
    String,
    Pointer,
    ID,
}
ImGuiDataType_COUNT :: 12

// A cardinal direction
ImGuiDir :: enum #backed_by(u32) {
    Left,
    Right,
    Up,
    Down,
    /** Upstream: -1; Hemera's enums are unsigned, so it's after the rest. */
    None,
}
/** [Internal] */
ImGuiDir_COUNT :: 4

// A sorting direction
ImGuiSortDirection :: enum #backed_by(u32) {
    None,
    /** Ascending = 0->9, A->Z etc. */
    Ascending,
    /** Descending = 9->0, Z->A etc. */
    Descending,
}

/*
 * A key identifier (ImGuiKey_XXX or ImGuiMod_XXX value): can represent Keyboard, Mouse and Gamepad values.
 * All our named keys are >= 512. Keys value 0 to 511 are left unused and were legacy native/opaque key values (< 1.87).
 * Support for legacy keys was completely removed in 1.91.5.
 * Read details about the 1.87+ transition : https://github.com/ocornut/imgui/issues/4921
 * Note that "Keys" related to physical keys and are not the same concept as input "Characters", the latter are
 * submitted via io.AddInputCharacter(). The keyboard key enum values are named after the keys on a standard US
 * keyboard, and on other keyboard types the keys reported may not match the keycaps.
 */
ImGuiKey :: enum #backed_by(u32) {
    None,
    /** == ImGuiKey_NamedKey_BEGIN */
    Tab = 512,
    LeftArrow,
    RightArrow,
    UpArrow,
    DownArrow,
    PageUp,
    PageDown,
    Home,
    End,
    Insert,
    Delete,
    Backspace,
    Space,
    Enter,
    Escape,
    /** Also see ImGuiMod_Ctrl, ImGuiMod_Shift, ImGuiMod_Alt, ImGuiMod_Super below! */
    LeftCtrl,
    /** Also see ImGuiMod_Ctrl, ImGuiMod_Shift, ImGuiMod_Alt, ImGuiMod_Super below! */
    LeftShift,
    /** Also see ImGuiMod_Ctrl, ImGuiMod_Shift, ImGuiMod_Alt, ImGuiMod_Super below! */
    LeftAlt,
    /** Also see ImGuiMod_Ctrl, ImGuiMod_Shift, ImGuiMod_Alt, ImGuiMod_Super below! */
    LeftSuper,
    RightCtrl,
    RightShift,
    RightAlt,
    RightSuper,
    Menu,
    Key0,
    Key1,
    Key2,
    Key3,
    Key4,
    Key5,
    Key6,
    Key7,
    Key8,
    Key9,
    A,
    B,
    C,
    D,
    E,
    F,
    G,
    H,
    I,
    J,
    K,
    L,
    M,
    N,
    O,
    P,
    Q,
    R,
    S,
    T,
    U,
    V,
    W,
    X,
    Y,
    Z,
    F1,
    F2,
    F3,
    F4,
    F5,
    F6,
    F7,
    F8,
    F9,
    F10,
    F11,
    F12,
    F13,
    F14,
    F15,
    F16,
    F17,
    F18,
    F19,
    F20,
    F21,
    F22,
    F23,
    F24,
    /** ' */
    Apostrophe,
    /** , */
    Comma,
    /** - */
    Minus,
    /** . */
    Period,
    /** / */
    Slash,
    /** ; */
    Semicolon,
    /** = */
    Equal,
    /** [ */
    LeftBracket,
    /** \ (this text inhibit multiline comment caused by backslash) */
    Backslash,
    /** ] */
    RightBracket,
    /** ` */
    GraveAccent,
    CapsLock,
    ScrollLock,
    NumLock,
    PrintScreen,
    Pause,
    Keypad0,
    Keypad1,
    Keypad2,
    Keypad3,
    Keypad4,
    Keypad5,
    Keypad6,
    Keypad7,
    Keypad8,
    Keypad9,
    KeypadDecimal,
    KeypadDivide,
    KeypadMultiply,
    KeypadSubtract,
    KeypadAdd,
    KeypadEnter,
    KeypadEqual,
    /** Available on some keyboard/mouses. Often referred as "Browser Back" */
    AppBack,
    AppForward,
    /** Non-US backslash. */
    Oem102,
    /** Menu        | +       | Options  | */
    GamepadStart,
    /** View        | -       | Share    | */
    GamepadBack,
    /** X           | Y       | Square   | Toggle Menu. Hold for Windowing mode (Focus/Move/Resize windows) */
    GamepadFaceLeft,
    /** B           | A       | Circle   | Cancel / Close / Exit */
    GamepadFaceRight,
    /** Y           | X       | Triangle | Open Context Menu */
    GamepadFaceUp,
    /**
     * A           | B       | Cross    | Activate / Open / Toggle. Hold for 0.60f to Activate in Text Input mode (e.g.
     * wired to an on-screen keyboard).
     */
    GamepadFaceDown,
    /** D-pad Left  | "       | "        | Move / Tweak / Resize Window (in Windowing mode) */
    GamepadDpadLeft,
    /** D-pad Right | "       | "        | Move / Tweak / Resize Window (in Windowing mode) */
    GamepadDpadRight,
    /** D-pad Up    | "       | "        | Move / Tweak / Resize Window (in Windowing mode) */
    GamepadDpadUp,
    /** D-pad Down  | "       | "        | Move / Tweak / Resize Window (in Windowing mode) */
    GamepadDpadDown,
    /** L Bumper    | L       | L1       | Tweak Slower / Focus Previous (in Windowing mode) */
    GamepadL1,
    /** R Bumper    | R       | R1       | Tweak Faster / Focus Next (in Windowing mode) */
    GamepadR1,
    /** L Trigger   | ZL      | L2       | [Analog] */
    GamepadL2,
    /** R Trigger   | ZR      | R2       | [Analog] */
    GamepadR2,
    /** L Stick     | L3      | L3       | */
    GamepadL3,
    /** R Stick     | R3      | R3       | */
    GamepadR3,
    /** |         |          | [Analog] Move Window (in Windowing mode) */
    GamepadLStickLeft,
    /** |         |          | [Analog] Move Window (in Windowing mode) */
    GamepadLStickRight,
    /** |         |          | [Analog] Move Window (in Windowing mode) */
    GamepadLStickUp,
    /** |         |          | [Analog] Move Window (in Windowing mode) */
    GamepadLStickDown,
    /** |         |          | [Analog] */
    GamepadRStickLeft,
    /** |         |          | [Analog] */
    GamepadRStickRight,
    /** |         |          | [Analog] */
    GamepadRStickUp,
    /** |         |          | [Analog] */
    GamepadRStickDown,
    MouseLeft,
    MouseRight,
    MouseMiddle,
    MouseX1,
    MouseX2,
    MouseWheelX,
    MouseWheelY,
    ReservedForModCtrl,
    ReservedForModShift,
    ReservedForModAlt,
    ReservedForModSuper,
}
/** First valid key value (other than 0) */
ImGuiKey_NamedKey_BEGIN :: 512
ImGuiKey_NamedKey_END :: 667
ImGuiKey_NamedKey_COUNT :: 155
ImGuiMod_None : ImGuiKeyChord : 0
/** Ctrl (non-macOS), Cmd (macOS) */
ImGuiMod_Ctrl : ImGuiKeyChord : 1 << 12
/** Shift */
ImGuiMod_Shift : ImGuiKeyChord : 1 << 13
/** Option/Menu */
ImGuiMod_Alt : ImGuiKeyChord : 1 << 14
/** Windows/Super (non-macOS), Ctrl (macOS) */
ImGuiMod_Super : ImGuiKeyChord : 1 << 15
/** 4-bits */
ImGuiMod_Mask_ : ImGuiKeyChord : 0xF000

/*
 * Flags for shortcut(), set_next_item_shortcut(),
 * (and for upcoming extended versions of is_key_pressed(), is_mouse_clicked(), shortcut(), set_key_owner(),
 * set_item_key_owner() that are still in imgui_internal.h) Don't mistake with ImGuiInputTextFlags! (which is for
 * input_text() function)
 */
ImGuiInputFlags_None : ImGuiInputFlags : 0
/**
 * Enable repeat. Return true on successive repeats. Default for legacy is_key_pressed(). NOT Default for legacy
 * is_mouse_clicked(). MUST BE == 1.
 */
ImGuiInputFlags_Repeat : ImGuiInputFlags : 1 << 0
/** Route to active item only. */
ImGuiInputFlags_RouteActive : ImGuiInputFlags : 1 << 10
/**
 * Route to windows in the focus stack (DEFAULT). Deep-most focused window takes inputs. Active item takes inputs over
 * deep-most focused window.
 */
ImGuiInputFlags_RouteFocused : ImGuiInputFlags : 1 << 11
/** Global route (unless a focused window or active item registered the route). */
ImGuiInputFlags_RouteGlobal : ImGuiInputFlags : 1 << 12
/** Do not register route, poll keys directly. */
ImGuiInputFlags_RouteAlways : ImGuiInputFlags : 1 << 13
/** Option: global route: higher priority than focused route (unless active item in focused route). */
ImGuiInputFlags_RouteOverFocused : ImGuiInputFlags : 1 << 14
/**
 * Option: global route: higher priority than active item. Unlikely you need to use that: will interfere with every
 * active items, e.g. Ctrl+A registered by InputText will be overridden by this. May not be fully honored as
 * user/internal code is likely to always assume they can access keys when active.
 */
ImGuiInputFlags_RouteOverActive : ImGuiInputFlags : 1 << 15
/**
 * Option: global route: will not be applied if underlying background/void is focused (== no Dear ImGui windows are
 * focused). Useful for overlay applications.
 */
ImGuiInputFlags_RouteUnlessBgFocused : ImGuiInputFlags : 1 << 16
/** Option: route evaluated from the point of view of root window rather than current window. */
ImGuiInputFlags_RouteFromRootWindow : ImGuiInputFlags : 1 << 17
/** Automatically display a tooltip when hovering item [BETA] Unsure of right api (opt-in/opt-out) */
ImGuiInputFlags_Tooltip : ImGuiInputFlags : 1 << 18

/*
 * Configuration flags stored in io.config_flags. Set by user/application.
 * Note that nowadays most of our configuration options are in other ImGuiIO fields, e.g.
 * io.config_windows_move_from_title_bar_only.
 */
ImGuiConfigFlags_None : ImGuiConfigFlags : 0
/**
 * Master keyboard navigation enable flag. Enable full Tabbing + directional arrows + Space/Enter to activate. Note:
 * some features such as basic Tabbing and CtrL+Tab are enabled by regardless of this flag (and may be disabled via
 * other means, see #4828, #9218).
 */
ImGuiConfigFlags_NavEnableKeyboard : ImGuiConfigFlags : 1 << 0
/** Master gamepad navigation enable flag. Backend also needs to set ImGuiBackendFlags_HasGamepad. */
ImGuiConfigFlags_NavEnableGamepad : ImGuiConfigFlags : 1 << 1
/** Instruct dear imgui to disable mouse inputs and interactions. */
ImGuiConfigFlags_NoMouse : ImGuiConfigFlags : 1 << 4
/**
 * Instruct backend to not alter mouse cursor shape and visibility. Use if the backend cursor changes are interfering
 * with yours and you don't want to use set_mouse_cursor() to change mouse cursor. You may want to honor requests from
 * imgui by reading get_mouse_cursor() yourself instead.
 */
ImGuiConfigFlags_NoMouseCursorChange : ImGuiConfigFlags : 1 << 5
/**
 * Instruct dear imgui to disable keyboard inputs and interactions. This is done by ignoring keyboard events and
 * clearing existing states.
 */
ImGuiConfigFlags_NoKeyboard : ImGuiConfigFlags : 1 << 6
/** Docking enable flags. */
ImGuiConfigFlags_DockingEnable : ImGuiConfigFlags : 1 << 7
/**
 * Viewport enable flags (require both ImGuiBackendFlags_PlatformHasViewports + ImGuiBackendFlags_RendererHasViewports
 * set by the respective backends)
 */
ImGuiConfigFlags_ViewportsEnable : ImGuiConfigFlags : 1 << 10
/** Application is SRGB-aware. */
ImGuiConfigFlags_IsSRGB : ImGuiConfigFlags : 1 << 20
/** Application is using a touch screen instead of a mouse. */
ImGuiConfigFlags_IsTouchScreen : ImGuiConfigFlags : 1 << 21

// Backend capabilities flags stored in io.backend_flags. Set by imgui_impl_xxx or custom backend.
ImGuiBackendFlags_None : ImGuiBackendFlags : 0
/** Backend Platform supports gamepad and currently has one connected. */
ImGuiBackendFlags_HasGamepad : ImGuiBackendFlags : 1 << 0
/** Backend Platform supports honoring get_mouse_cursor() value to change the OS cursor shape. */
ImGuiBackendFlags_HasMouseCursors : ImGuiBackendFlags : 1 << 1
/**
 * Backend Platform supports io.want_set_mouse_pos requests to reposition the OS mouse position (only used if
 * io.config_nav_move_set_mouse_pos is set).
 */
ImGuiBackendFlags_HasSetMousePos : ImGuiBackendFlags : 1 << 2
/**
 * Backend Renderer supports ImDrawCmd.vtx_offset. This enables output of large meshes (64K+ vertices) while still using
 * 16-bit indices.
 */
ImGuiBackendFlags_RendererHasVtxOffset : ImGuiBackendFlags : 1 << 3
/**
 * Backend Renderer supports ImTextureData requests to create/update/destroy textures. This enables incremental texture updates and texture reloads. See https://github.com/ocornut/imgui/blob/master/docs/BACKENDS.md for instructions on how to upgrade your custom backend.
 */
ImGuiBackendFlags_RendererHasTextures : ImGuiBackendFlags : 1 << 4
/** Backend Renderer supports multiple viewports. */
ImGuiBackendFlags_RendererHasViewports : ImGuiBackendFlags : 1 << 10
/** Backend Platform supports multiple viewports. */
ImGuiBackendFlags_PlatformHasViewports : ImGuiBackendFlags : 1 << 11
/**
 * Backend Platform supports calling io.AddMouseViewportEvent() with the viewport under the mouse. IF POSSIBLE, ignore
 * viewports with the ImGuiViewportFlags_NoInputs flag (Win32 backend, GLFW 3.30+ backend can do this, SDL backend
 * cannot). If this cannot be done, Dear ImGui needs to use a flawed heuristic to find the viewport under.
 */
ImGuiBackendFlags_HasMouseHoveredViewport : ImGuiBackendFlags : 1 << 12
/**
 * Backend Platform supports honoring viewport.parent_viewport/ParentViewportId value, by applying the corresponding
 * parent/child relationship at the Platform level. Child windows always appear in front of their parent window.
 */
ImGuiBackendFlags_HasParentViewport : ImGuiBackendFlags : 1 << 13

// Enumeration for push_style_color() / pop_style_color()
ImGuiCol :: enum #backed_by(u32) {
    Text,
    TextDisabled,
    /** Background of normal windows */
    WindowBg,
    /** Background of child windows */
    ChildBg,
    /** Background of popups, menus, tooltips windows */
    PopupBg,
    Border,
    BorderShadow,
    /** Background of checkbox, radio button, plot, slider, text input */
    FrameBg,
    FrameBgHovered,
    FrameBgActive,
    /** Title bar */
    TitleBg,
    /** Title bar when focused */
    TitleBgActive,
    /** Title bar when collapsed */
    TitleBgCollapsed,
    MenuBarBg,
    ScrollbarBg,
    ScrollbarGrab,
    ScrollbarGrabHovered,
    ScrollbarGrabActive,
    /** Checkbox tick and RadioButton circle */
    CheckMark,
    /** Checkbox background when Selected, otherwise use FrameBg */
    CheckboxSelectedBg,
    SliderGrab,
    SliderGrabActive,
    Button,
    ButtonHovered,
    ButtonActive,
    /** Header* colors are used for CollapsingHeader, TreeNode, Selectable, MenuItem */
    Header,
    HeaderHovered,
    HeaderActive,
    Separator,
    SeparatorHovered,
    SeparatorActive,
    /** Resize grip in lower-right and lower-left corners of windows. */
    ResizeGrip,
    ResizeGripHovered,
    ResizeGripActive,
    /** InputText cursor/caret */
    InputTextCursor,
    /** Tab background, when hovered */
    TabHovered,
    /** Tab background, when tab-bar is focused & tab is unselected */
    Tab,
    /** Tab background, when tab-bar is focused & tab is selected */
    TabSelected,
    /** Tab horizontal overline, when tab-bar is focused & tab is selected */
    TabSelectedOverline,
    /** Tab background, when tab-bar is unfocused & tab is unselected */
    TabDimmed,
    /** Tab background, when tab-bar is unfocused & tab is selected */
    TabDimmedSelected,
    /** ..horizontal overline, when tab-bar is unfocused & tab is selected */
    TabDimmedSelectedOverline,
    /** Preview overlay color when about to dock something */
    DockingPreview,
    /** Background color for empty node (e.g. CentralNode with no window docked into it) */
    DockingEmptyBg,
    PlotLines,
    PlotLinesHovered,
    PlotHistogram,
    PlotHistogramHovered,
    /** Table header background */
    TableHeaderBg,
    /** Table outer and header borders (prefer using Alpha=1.0 here) */
    TableBorderStrong,
    /** Table inner borders (prefer using Alpha=1.0 here) */
    TableBorderLight,
    /** Table row background (even rows) */
    TableRowBg,
    /** Table row background (odd rows) */
    TableRowBgAlt,
    /** Hyperlink color */
    TextLink,
    /** Selected text inside an InputText */
    TextSelectedBg,
    /** Tree node hierarchy outlines when using ImGuiTreeNodeFlags_DrawLines */
    TreeLines,
    /** Rectangle border highlighting a drop target */
    DragDropTarget,
    /** Rectangle background highlighting a drop target */
    DragDropTargetBg,
    /** Unsaved Document marker (in window title and tabs) */
    UnsavedMarker,
    /** Color of keyboard/gamepad navigation cursor/rectangle, when visible */
    NavCursor,
    /** Highlight window when using Ctrl+Tab */
    NavWindowingHighlight,
    /** Darken/colorize entire screen behind the Ctrl+Tab window list, when active */
    NavWindowingDimBg,
    /** Darken/colorize entire screen behind a modal window, when one is active */
    ModalWindowDimBg,
}
ImGuiCol_COUNT :: 63

/*
 * Enumeration for push_style_var() / pop_style_var() to temporarily modify the ImGuiStyle structure.
 * - The enum only refers to fields of ImGuiStyle which make sense to be pushed/popped inside UI code.
 * During initialization or between frames, feel free to just poke into ImGuiStyle directly.
 * - Tip: Use your programming IDE navigation facilities on the names in the _second column_ below to find the actual
 *   members and their description.
 * - In Visual Studio: Ctrl+Comma ("Edit.GoToAll") can follow symbols inside comments, whereas Ctrl+F12
 *   ("Edit.GoToImplementation") cannot.
 * - In Visual Studio w/ Visual Assist installed: Alt+G ("VAssistX.GoToImplementation") can also follow symbols inside
 *   comments.
 * - In VS Code, CLion, etc.: Ctrl+Click can follow symbols inside comments.
 * - When changing this enum, you need to update the associated internal table GStyleVarInfo[] accordingly. This is
 *   where we link enum values to members offset/type.
 */
ImGuiStyleVar :: enum #backed_by(u32) {
    /** float     Alpha */
    Alpha,
    /** float     DisabledAlpha */
    DisabledAlpha,
    /** ImVec2    WindowPadding */
    WindowPadding,
    /** float     WindowRounding */
    WindowRounding,
    /** float     WindowBorderSize */
    WindowBorderSize,
    /** ImVec2    WindowMinSize */
    WindowMinSize,
    /** ImVec2    WindowTitleAlign */
    WindowTitleAlign,
    /** float     ChildRounding */
    ChildRounding,
    /** float     ChildBorderSize */
    ChildBorderSize,
    /** float     PopupRounding */
    PopupRounding,
    /** float     PopupBorderSize */
    PopupBorderSize,
    /** ImVec2    FramePadding */
    FramePadding,
    /** float     FrameRounding */
    FrameRounding,
    /** float     FrameBorderSize */
    FrameBorderSize,
    /** ImVec2    ItemSpacing */
    ItemSpacing,
    /** ImVec2    ItemInnerSpacing */
    ItemInnerSpacing,
    /** float     IndentSpacing */
    IndentSpacing,
    /** ImVec2    CellPadding */
    CellPadding,
    /** float     ScrollbarSize */
    ScrollbarSize,
    /** float     ScrollbarRounding */
    ScrollbarRounding,
    /** float     ScrollbarPadding */
    ScrollbarPadding,
    /** float     GrabMinSize */
    GrabMinSize,
    /** float     GrabRounding */
    GrabRounding,
    /** float     ImageRounding */
    ImageRounding,
    /** float     ImageBorderSize */
    ImageBorderSize,
    /** float     TabRounding */
    TabRounding,
    /** float     TabBorderSize */
    TabBorderSize,
    /** float     TabMinWidthBase */
    TabMinWidthBase,
    /** float     TabMinWidthShrink */
    TabMinWidthShrink,
    /** float     TabBarBorderSize */
    TabBarBorderSize,
    /** float     TabBarOverlineSize */
    TabBarOverlineSize,
    /** float     TableAngledHeadersAngle */
    TableAngledHeadersAngle,
    /** ImVec2  TableAngledHeadersTextAlign */
    TableAngledHeadersTextAlign,
    /** float     TreeLinesSize */
    TreeLinesSize,
    /** float     TreeLinesRounding */
    TreeLinesRounding,
    /** float     MenuItemRounding */
    MenuItemRounding,
    /** float     SelectableRounding */
    SelectableRounding,
    /** float     DragDropTargetRounding */
    DragDropTargetRounding,
    /** ImVec2    ButtonTextAlign */
    ButtonTextAlign,
    /** ImVec2    SelectableTextAlign */
    SelectableTextAlign,
    /** float     SeparatorSize */
    SeparatorSize,
    /** float     SeparatorTextBorderSize */
    SeparatorTextBorderSize,
    /** ImVec2    SeparatorTextAlign */
    SeparatorTextAlign,
    /** ImVec2    SeparatorTextPadding */
    SeparatorTextPadding,
    /** float     DockingSeparatorSize */
    DockingSeparatorSize,
}
ImGuiStyleVar_COUNT :: 45

// Flags for invisible_button() [extended in imgui_internal.h]
ImGuiButtonFlags_None : ImGuiButtonFlags : 0
/** React on left mouse button (default) */
ImGuiButtonFlags_MouseButtonLeft : ImGuiButtonFlags : 1 << 0
/** React on right mouse button */
ImGuiButtonFlags_MouseButtonRight : ImGuiButtonFlags : 1 << 1
/** React on center mouse button */
ImGuiButtonFlags_MouseButtonMiddle : ImGuiButtonFlags : 1 << 2
/** [Internal] */
ImGuiButtonFlags_MouseButtonMask_ : ImGuiButtonFlags : ImGuiButtonFlags_MouseButtonLeft
    | ImGuiButtonFlags_MouseButtonRight
    | ImGuiButtonFlags_MouseButtonMiddle
/** invisible_button(): do not disable navigation/tabbing. Otherwise disabled by default. */
ImGuiButtonFlags_EnableNav : ImGuiButtonFlags : 1 << 3
/**
 * Hit testing will allow subsequent widgets to overlap this one. Require previous frame HoveredId to match before being
 * usable. Shortcut to calling set_next_item_allow_overlap().
 */
ImGuiButtonFlags_AllowOverlap : ImGuiButtonFlags : 1 << 12

// Flags for color_edit3() / color_edit4() / color_picker3() / color_picker4() / color_button()
ImGuiColorEditFlags_None : ImGuiColorEditFlags : 0
/**
 * ColorEdit, ColorPicker, ColorButton: ignore Alpha component (will only read 3 components from the input pointer).
 */
ImGuiColorEditFlags_NoAlpha : ImGuiColorEditFlags : 1 << 1
/** ColorEdit: disable picker when clicking on color square. */
ImGuiColorEditFlags_NoPicker : ImGuiColorEditFlags : 1 << 2
/** ColorEdit: disable toggling options menu when right-clicking on inputs/small preview. */
ImGuiColorEditFlags_NoOptions : ImGuiColorEditFlags : 1 << 3
/** ColorEdit, ColorPicker: disable color square preview next to the inputs. (e.g. to show only the inputs) */
ImGuiColorEditFlags_NoSmallPreview : ImGuiColorEditFlags : 1 << 4
/**
 * ColorEdit, ColorPicker: disable inputs sliders/text widgets (e.g. to show only the small preview color square).
 */
ImGuiColorEditFlags_NoInputs : ImGuiColorEditFlags : 1 << 5
/** ColorEdit, ColorPicker, ColorButton: disable tooltip when hovering the preview. */
ImGuiColorEditFlags_NoTooltip : ImGuiColorEditFlags : 1 << 6
/**
 * ColorEdit, ColorPicker: disable display of inline text label (the label is still forwarded to the tooltip and
 * picker).
 */
ImGuiColorEditFlags_NoLabel : ImGuiColorEditFlags : 1 << 7
/** ColorPicker: disable bigger color preview on right side of the picker, use small color square preview instead. */
ImGuiColorEditFlags_NoSidePreview : ImGuiColorEditFlags : 1 << 8
/** ColorEdit: disable drag and drop target/source. ColorButton: disable drag and drop source. */
ImGuiColorEditFlags_NoDragDrop : ImGuiColorEditFlags : 1 << 9
/** ColorButton: disable border (which is enforced by default) */
ImGuiColorEditFlags_NoBorder : ImGuiColorEditFlags : 1 << 10
/**
 * ColorEdit: disable rendering R/G/B/A color marker. May also be disabled globally by setting style.color_marker_size
 * = 0.
 */
ImGuiColorEditFlags_NoColorMarkers : ImGuiColorEditFlags : 1 << 11
/**
 * ColorEdit, ColorPicker, ColorButton: disable alpha in the preview,. Contrary to _NoAlpha it may still be edited
 * when calling color_edit4()/color_picker4(). For color_button() this does the same as _NoAlpha.
 */
ImGuiColorEditFlags_AlphaOpaque : ImGuiColorEditFlags : 1 << 12
/** ColorEdit, ColorPicker, ColorButton: disable rendering a checkerboard background behind transparent color. */
ImGuiColorEditFlags_AlphaNoBg : ImGuiColorEditFlags : 1 << 13
/** ColorEdit, ColorPicker, ColorButton: display half opaque / half transparent preview. */
ImGuiColorEditFlags_AlphaPreviewHalf : ImGuiColorEditFlags : 1 << 14
/** ColorEdit, ColorPicker: show vertical alpha bar/gradient in picker. */
ImGuiColorEditFlags_AlphaBar : ImGuiColorEditFlags : 1 << 18
/**
 * (WIP) ColorEdit: Currently only disable 0.0f..1.0f limits in RGBA edition (note: you probably want to use
 * ImGuiColorEditFlags_Float flag as well).
 */
ImGuiColorEditFlags_HDR : ImGuiColorEditFlags : 1 << 19
/**
 * [Display]    // ColorEdit: override _display_ type among RGB/HSV/Hex. ColorPicker: select any combination using one
 * or more of RGB/HSV/Hex.
 */
ImGuiColorEditFlags_DisplayRGB : ImGuiColorEditFlags : 1 << 20
/** [Display]    // " */
ImGuiColorEditFlags_DisplayHSV : ImGuiColorEditFlags : 1 << 21
/** [Display]    // " */
ImGuiColorEditFlags_DisplayHex : ImGuiColorEditFlags : 1 << 22
/** [DataType]   // ColorEdit, ColorPicker, ColorButton: _display_ values formatted as 0..255. */
ImGuiColorEditFlags_Uint8 : ImGuiColorEditFlags : 1 << 23
/**
 * [DataType]   // ColorEdit, ColorPicker, ColorButton: _display_ values formatted as 0.0f..1.0f floats instead of
 * 0..255 integers. No round-trip of value via integers.
 */
ImGuiColorEditFlags_Float : ImGuiColorEditFlags : 1 << 24
/** [Picker]     // ColorPicker: bar for Hue, rectangle for Sat/Value. */
ImGuiColorEditFlags_PickerHueBar : ImGuiColorEditFlags : 1 << 25
/** [Picker]     // ColorPicker: wheel for Hue, triangle for Sat/Value. */
ImGuiColorEditFlags_PickerHueWheel : ImGuiColorEditFlags : 1 << 26
/** [Picker]     // ColorPicker: disable rotating Sat/Value triangle. Best set in io.config_color_edit_flags once. */
ImGuiColorEditFlags_PickerNoRotate : ImGuiColorEditFlags : 1 << 27
/** [Input]      // ColorEdit, ColorPicker: input and output data in RGB format. */
ImGuiColorEditFlags_InputRGB : ImGuiColorEditFlags : 1 << 28
/** [Input]      // ColorEdit, ColorPicker: input and output data in HSV format. */
ImGuiColorEditFlags_InputHSV        : ImGuiColorEditFlags : 1 << 29
ImGuiColorEditFlags_DefaultOptions_ : ImGuiColorEditFlags : ImGuiColorEditFlags_Uint8
    | ImGuiColorEditFlags_DisplayRGB
    | ImGuiColorEditFlags_InputRGB
    | ImGuiColorEditFlags_PickerHueBar
ImGuiColorEditFlags_AlphaMask_      : ImGuiColorEditFlags : ImGuiColorEditFlags_NoAlpha
    | ImGuiColorEditFlags_AlphaOpaque
    | ImGuiColorEditFlags_AlphaNoBg
    | ImGuiColorEditFlags_AlphaPreviewHalf
ImGuiColorEditFlags_DisplayMask_    : ImGuiColorEditFlags : ImGuiColorEditFlags_DisplayRGB
    | ImGuiColorEditFlags_DisplayHSV
    | ImGuiColorEditFlags_DisplayHex
ImGuiColorEditFlags_DataTypeMask_   : ImGuiColorEditFlags : ImGuiColorEditFlags_Uint8 | ImGuiColorEditFlags_Float
ImGuiColorEditFlags_PickerMask_     : ImGuiColorEditFlags : ImGuiColorEditFlags_PickerHueWheel
    | ImGuiColorEditFlags_PickerHueBar
ImGuiColorEditFlags_InputMask_      : ImGuiColorEditFlags : ImGuiColorEditFlags_InputRGB | ImGuiColorEditFlags_InputHSV

/*
 * Flags for drag_float(), drag_int(), slider_float(), slider_int() etc.
 * We use the same sets of flags for DragXXX() and SliderXXX() functions as the features are the same and it makes it
 * easier to swap them. (Those are per-item flags. There is shared behavior flag too: ImGuiIO:
 * io.config_drag_click_to_input_text)
 */
ImGuiSliderFlags_None : ImGuiSliderFlags : 0
/**
 * Make the widget logarithmic (linear otherwise). Consider using ImGuiSliderFlags_NoRoundToFormat with this if using a
 * format-string with small amount of digits.
 */
ImGuiSliderFlags_Logarithmic : ImGuiSliderFlags : 1 << 5
/**
 * Disable rounding underlying value to match precision of the display format string (e.g. %.3f values are rounded to
 * those 3 digits).
 */
ImGuiSliderFlags_NoRoundToFormat : ImGuiSliderFlags : 1 << 6
/** Disable Ctrl+Click or Enter key allowing to input text directly into the widget. */
ImGuiSliderFlags_NoInput : ImGuiSliderFlags : 1 << 7
/** Enable wrapping around from max to min and from min to max. Only supported by DragXXX() functions for now. */
ImGuiSliderFlags_WrapAround : ImGuiSliderFlags : 1 << 8
/**
 * Clamp value to min/max bounds when input manually with Ctrl+Click. By default Ctrl+Click allows going out of bounds.
 */
ImGuiSliderFlags_ClampOnInput : ImGuiSliderFlags : 1 << 9
/**
 * Clamp even if min==max==0.0f. Otherwise due to legacy reason DragXXX functions don't clamp with those values. When
 * your clamping limits are dynamic you almost always want to use it.
 */
ImGuiSliderFlags_ClampZeroRange : ImGuiSliderFlags : 1 << 10
/**
 * Disable keyboard modifiers altering tweak speed. Useful if you want to alter tweak speed yourself based on your own
 * logic.
 */
ImGuiSliderFlags_NoSpeedTweaks : ImGuiSliderFlags : 1 << 11
/** drag_scalar_n(), slider_scalar_n(): Draw R/G/B/A color markers on each component. */
ImGuiSliderFlags_ColorMarkers : ImGuiSliderFlags : 1 << 12
ImGuiSliderFlags_AlwaysClamp : ImGuiSliderFlags : ImGuiSliderFlags_ClampOnInput | ImGuiSliderFlags_ClampZeroRange
/**
 * [Internal] We treat using those bits as being potentially a 'float power' argument from legacy API (obsoleted
 * 2020-08) that has got miscast to this enum, and will trigger an assert if needed.
 */
ImGuiSliderFlags_InvalidMask_ : ImGuiSliderFlags : 0x7000000F

/*
 * Identify a mouse button.
 * Those values are guaranteed to be stable and we frequently use 0/1 directly. Named enums provided for convenience.
 */
ImGuiMouseButton :: enum #backed_by(u32) {
    Left,
    Right,
    Middle,
}
ImGuiMouseButton_COUNT :: 5

/*
 * Enumeration for get_mouse_cursor()
 * User code may request backend to display given cursor by calling set_mouse_cursor(), which is why we have some
 * cursors that are marked unused here
 */
ImGuiMouseCursor :: enum #backed_by(u32) {
    Arrow,
    /** When hovering over InputText, etc. */
    TextInput,
    /** (Unused by Dear ImGui functions) */
    ResizeAll,
    /** When hovering over a horizontal border */
    ResizeNS,
    /** When hovering over a vertical border or a column */
    ResizeEW,
    /** When hovering over the bottom-left corner of a window */
    ResizeNESW,
    /** When hovering over the bottom-right corner of a window */
    ResizeNWSE,
    /** (Unused by Dear ImGui functions. Use for e.g. hyperlinks) */
    Hand,
    /** When waiting for something to process/load. */
    Wait,
    /** When waiting for something to process/load, but application is still interactive. */
    Progress,
    /** When hovering something with disallowed interaction. Usually a crossed circle. */
    NotAllowed,
    /** Upstream: -1; Hemera's enums are unsigned, so it's after the rest. */
    None,
}
ImGuiMouseCursor_COUNT :: 11

/*
 * Enumeration for AddMouseSourceEvent() actual source of Mouse Input data.
 * Historically we use "Mouse" terminology everywhere to indicate pointer data, e.g. MousePos, IsMousePressed(),
 * io.AddMousePosEvent() But that "Mouse" data can come from different source which occasionally may be useful for
 * application to know about. You can submit a change of pointer type using io.AddMouseSourceEvent().
 */
ImGuiMouseSource :: enum #backed_by(u32) {
    /** Input is coming from an actual mouse. */
    Mouse,
    /**
     * Input is coming from a touch screen (no hovering prior to initial press, less precise initial press aiming,
     * dual-axis wheeling possible).
     */
    TouchScreen,
    /** Input is coming from a pressure/magnetic pen (often used in conjunction with high-sampling rates). */
    Pen,
}
ImGuiMouseSource_COUNT :: 3

/*
 * Enumeration for ImGui::SetNextWindow***(), SetWindow***(), SetNextItem***() functions
 * Represent a condition.
 * Important: Treat as a regular enum! Do NOT combine multiple values using binary operators! All the functions above
 * treat 0 as a shortcut to ImGuiCond_Always.
 */
ImGuiCond :: enum #backed_by(u32) {
    /** No condition (always set the variable), same as _Always */
    None,
    /** No condition (always set the variable), same as _None */
    Always,
    /** Set the variable once per runtime session (only the first call will succeed) */
    Once,
    /** Set the variable if the object/window has no persistently saved data (no entry in .ini file) */
    FirstUseEver = 4,
    /** Set the variable if the object/window is appearing after being hidden/inactive (or the first time) */
    Appearing = 8,
}

/*
 * [SECTION] Tables API flags and structures (ImGuiTableFlags, ImGuiTableColumnFlags, ImGuiTableRowFlags,
 * ImGuiTableBgTarget, ImGuiTableSortSpecs, ImGuiTableColumnSortSpecs)
 */

/*
 * Flags for begin_table()
 * - Important! Sizing policies have complex and subtle side effects, much more so than you would expect.
 * Read comments/demos carefully + experiment with live demos to get acquainted with them.
 * - The DEFAULT sizing policies are:
 * - Default to ImGuiTableFlags_SizingFixedFit    if ScrollX is on, or if host window has
 *   ImGuiWindowFlags_AlwaysAutoResize.
 * - Default to ImGuiTableFlags_SizingStretchSame if ScrollX is off.
 * - When ScrollX is off:
 * - Table defaults to ImGuiTableFlags_SizingStretchSame -> all Columns default to ImGuiTableColumnFlags_WidthStretch
 *   with same weight.
 * - Columns sizing policy allowed: Stretch (default), Fixed/Auto.
 * - Fixed Columns (if any) will generally obtain their requested width (unless the table cannot fit them all).
 * - Stretch Columns will share the remaining width according to their respective weight.
 * - Mixing Fixed/Stretch columns is possible but has various side-effects on resizing behaviors.
 * The typical use of mixing sizing policies is: any number of LEADING Fixed columns, followed by one or two TRAILING
 * Stretch columns. (this is because the visible order of columns has subtle but necessary effects on how they react to
 * manual resizing).
 * - When ScrollX is on:
 * - Table defaults to ImGuiTableFlags_SizingFixedFit -> all Columns default to ImGuiTableColumnFlags_WidthFixed
 * - Columns sizing policy allowed: Fixed/Auto mostly.
 * - Fixed Columns can be enlarged as needed. Table will show a horizontal scrollbar if needed.
 * - When using auto-resizing (non-resizable) fixed columns, querying the content width to use item right-alignment e.g.
 *   set_next_item_width(-FLT_MIN) doesn't make sense, would create a feedback loop.
 * - Using Stretch columns OFTEN DOES NOT MAKE SENSE if ScrollX is on, UNLESS you have specified a value for
 *   'inner_width' in begin_table().
 * If you specify a value for 'inner_width' then effectively the scrolling space is known and Stretch or mixed
 * Fixed/Stretch columns become meaningful again.
 * - Read the documentation at the top of imgui_tables.cpp for details.
 */
ImGuiTableFlags_None : ImGuiTableFlags : 0
/** Enable resizing columns. */
ImGuiTableFlags_Resizable : ImGuiTableFlags : 1 << 0
/**
 * Enable reordering columns in header row. (Need calling table_setup_column() + table_headers_row() to display headers,
 * or using ImGuiTableFlags_ContextMenuInBody to access context-menu without headers).
 */
ImGuiTableFlags_Reorderable : ImGuiTableFlags : 1 << 1
/** Enable hiding/disabling columns in context menu. */
ImGuiTableFlags_Hideable : ImGuiTableFlags : 1 << 2
/**
 * Enable sorting. Call table_get_sort_specs() to obtain sort specs. Also see ImGuiTableFlags_SortMulti and
 * ImGuiTableFlags_SortTristate.
 */
ImGuiTableFlags_Sortable : ImGuiTableFlags : 1 << 3
/** Disable persisting columns order, width, visibility and sort settings in the .ini file. */
ImGuiTableFlags_NoSavedSettings : ImGuiTableFlags : 1 << 4
/**
 * Right-click on columns body/contents will also display table context menu. By default it is available in
 * table_headers_row().
 */
ImGuiTableFlags_ContextMenuInBody : ImGuiTableFlags : 1 << 5
/**
 * Set each RowBg color with ImGuiCol_TableRowBg or ImGuiCol_TableRowBgAlt (equivalent of calling TableSetBgColor with
 * ImGuiTableBgFlags_RowBg0 on each row manually)
 */
ImGuiTableFlags_RowBg : ImGuiTableFlags : 1 << 6
/** Draw horizontal borders between rows. */
ImGuiTableFlags_BordersInnerH : ImGuiTableFlags : 1 << 7
/** Draw horizontal borders at the top and bottom. */
ImGuiTableFlags_BordersOuterH : ImGuiTableFlags : 1 << 8
/** Draw vertical borders between columns. */
ImGuiTableFlags_BordersInnerV : ImGuiTableFlags : 1 << 9
/** Draw vertical borders on the left and right sides. */
ImGuiTableFlags_BordersOuterV : ImGuiTableFlags : 1 << 10
/** Draw horizontal borders. */
ImGuiTableFlags_BordersH : ImGuiTableFlags : ImGuiTableFlags_BordersInnerH | ImGuiTableFlags_BordersOuterH
/** Draw vertical borders. */
ImGuiTableFlags_BordersV : ImGuiTableFlags : ImGuiTableFlags_BordersInnerV | ImGuiTableFlags_BordersOuterV
/** Draw inner borders. */
ImGuiTableFlags_BordersInner : ImGuiTableFlags : ImGuiTableFlags_BordersInnerV | ImGuiTableFlags_BordersInnerH
/** Draw outer borders. */
ImGuiTableFlags_BordersOuter : ImGuiTableFlags : ImGuiTableFlags_BordersOuterV | ImGuiTableFlags_BordersOuterH
/** Draw all borders. */
ImGuiTableFlags_Borders : ImGuiTableFlags : ImGuiTableFlags_BordersInner | ImGuiTableFlags_BordersOuter
/** [ALPHA] Disable vertical borders in columns Body (borders will always appear in Headers). -> May move to style */
ImGuiTableFlags_NoBordersInBody : ImGuiTableFlags : 1 << 11
/**
 * [ALPHA] Disable vertical borders in columns Body until hovered for resize (borders will always appear in Headers). ->
 * May move to style
 */
ImGuiTableFlags_NoBordersInBodyUntilResize : ImGuiTableFlags : 1 << 12
/** Columns default to _WidthFixed or _WidthAuto (if resizable or not resizable), matching contents width. */
ImGuiTableFlags_SizingFixedFit : ImGuiTableFlags : 1 << 13
/**
 * Columns default to _WidthFixed or _WidthAuto (if resizable or not resizable), matching the maximum contents width of
 * all columns. Implicitly enable ImGuiTableFlags_NoKeepColumnsVisible.
 */
ImGuiTableFlags_SizingFixedSame : ImGuiTableFlags : 2 << 13
/** Columns default to _WidthStretch with default weights proportional to each columns contents widths. */
ImGuiTableFlags_SizingStretchProp : ImGuiTableFlags : 3 << 13
/** Columns default to _WidthStretch with default weights all equal, unless overridden by table_setup_column(). */
ImGuiTableFlags_SizingStretchSame : ImGuiTableFlags : 4 << 13
/**
 * Make outer width auto-fit to columns, overriding outer_size.x value. Only available when ScrollX/ScrollY are disabled
 * and Stretch columns are not used.
 */
ImGuiTableFlags_NoHostExtendX : ImGuiTableFlags : 1 << 16
/**
 * Make outer height stop exactly at outer_size.y (prevent auto-extending table past the limit). Only available when
 * ScrollX/ScrollY are disabled. Data below the limit will be clipped and not visible.
 */
ImGuiTableFlags_NoHostExtendY : ImGuiTableFlags : 1 << 17
/**
 * Disable keeping column always minimally visible when ScrollX is off and table gets too small. Not recommended if
 * columns are resizable.
 */
ImGuiTableFlags_NoKeepColumnsVisible : ImGuiTableFlags : 1 << 18
/**
 * Disable distributing remainder width to stretched columns (width allocation on a 100-wide table with 3 columns:
 * Without this flag: 33,33,34. With this flag: 33,33,33). With larger number of columns, resizing will appear to be
 * less smooth.
 */
ImGuiTableFlags_PreciseWidths : ImGuiTableFlags : 1 << 19
/**
 * Disable clipping rectangle for every individual columns (reduce draw command count, items will be able to overflow
 * into other columns). Generally incompatible with table_setup_scroll_freeze().
 */
ImGuiTableFlags_NoClip : ImGuiTableFlags : 1 << 20
/** Default if BordersOuterV is on. Enable outermost padding. Generally desirable if you have headers. */
ImGuiTableFlags_PadOuterX : ImGuiTableFlags : 1 << 21
/** Default if BordersOuterV is off. Disable outermost padding. */
ImGuiTableFlags_NoPadOuterX : ImGuiTableFlags : 1 << 22
/**
 * Disable inner padding between columns (double inner padding if BordersOuterV is on, single inner padding if
 * BordersOuterV is off).
 */
ImGuiTableFlags_NoPadInnerX : ImGuiTableFlags : 1 << 23
/**
 * Enable horizontal scrolling. Require 'outer_size' parameter of begin_table() to specify the container size. Changes
 * default sizing policy. Because this creates a child window, ScrollY is currently generally recommended when using
 * ScrollX.
 */
ImGuiTableFlags_ScrollX : ImGuiTableFlags : 1 << 24
/** Enable vertical scrolling. Require 'outer_size' parameter of begin_table() to specify the container size. */
ImGuiTableFlags_ScrollY : ImGuiTableFlags : 1 << 25
/**
 * Hold shift when clicking headers to sort on multiple column. table_get_sort_specs() may return specs where
 * (SpecsCount > 1).
 */
ImGuiTableFlags_SortMulti : ImGuiTableFlags : 1 << 26
/** Allow no sorting, disable default sorting. table_get_sort_specs() may return specs where (SpecsCount == 0). */
ImGuiTableFlags_SortTristate : ImGuiTableFlags : 1 << 27
/** Highlight column headers when hovered (may evolve into a fuller highlight) */
ImGuiTableFlags_HighlightHoveredColumn : ImGuiTableFlags : 1 << 28
ImGuiTableFlags_SizingMask_ : ImGuiTableFlags : ImGuiTableFlags_SizingFixedFit
    | ImGuiTableFlags_SizingFixedSame
    | ImGuiTableFlags_SizingStretchProp
    | ImGuiTableFlags_SizingStretchSame

// Flags for table_setup_column()
ImGuiTableColumnFlags_None : ImGuiTableColumnFlags : 0
/**
 * Overriding/master disable flag: hide column, won't show in context menu (unlike calling table_set_column_enabled()
 * which manipulates the user accessible state)
 */
ImGuiTableColumnFlags_Disabled : ImGuiTableColumnFlags : 1 << 0
/** Default as a hidden/disabled column. */
ImGuiTableColumnFlags_DefaultHide : ImGuiTableColumnFlags : 1 << 1
/** Default as a sorting column. */
ImGuiTableColumnFlags_DefaultSort : ImGuiTableColumnFlags : 1 << 2
/**
 * Column will stretch. Preferable with horizontal scrolling disabled (default if table sizing policy is
 * _SizingStretchSame or _SizingStretchProp).
 */
ImGuiTableColumnFlags_WidthStretch : ImGuiTableColumnFlags : 1 << 3
/**
 * Column will not stretch. Preferable with horizontal scrolling enabled (default if table sizing policy is
 * _SizingFixedFit and table is resizable).
 */
ImGuiTableColumnFlags_WidthFixed : ImGuiTableColumnFlags : 1 << 4
/** Disable manual resizing. */
ImGuiTableColumnFlags_NoResize : ImGuiTableColumnFlags : 1 << 5
/** Disable manual reordering this column, this will also prevent other columns from crossing over this column. */
ImGuiTableColumnFlags_NoReorder : ImGuiTableColumnFlags : 1 << 6
/** Disable ability to hide/disable this column. */
ImGuiTableColumnFlags_NoHide : ImGuiTableColumnFlags : 1 << 7
/** Disable clipping for this column (all NoClip columns will render in a same draw command). */
ImGuiTableColumnFlags_NoClip : ImGuiTableColumnFlags : 1 << 8
/** Disable ability to sort on this field (even if ImGuiTableFlags_Sortable is set on the table). */
ImGuiTableColumnFlags_NoSort : ImGuiTableColumnFlags : 1 << 9
/** Disable ability to sort in the ascending direction. */
ImGuiTableColumnFlags_NoSortAscending : ImGuiTableColumnFlags : 1 << 10
/** Disable ability to sort in the descending direction. */
ImGuiTableColumnFlags_NoSortDescending : ImGuiTableColumnFlags : 1 << 11
/**
 * table_headers_row() will submit an empty label for this column. Convenient for some small columns. Name will still
 * appear in context menu or in angled headers. You may append into this cell by calling table_set_column_index() right
 * after the table_headers_row() call.
 */
ImGuiTableColumnFlags_NoHeaderLabel : ImGuiTableColumnFlags : 1 << 12
/** Disable header text width contribution to automatic column width. */
ImGuiTableColumnFlags_NoHeaderWidth : ImGuiTableColumnFlags : 1 << 13
/** Make the initial sort direction Ascending when first sorting on this column (default). */
ImGuiTableColumnFlags_PreferSortAscending : ImGuiTableColumnFlags : 1 << 14
/** Make the initial sort direction Descending when first sorting on this column. */
ImGuiTableColumnFlags_PreferSortDescending : ImGuiTableColumnFlags : 1 << 15
/** Use current Indent value when entering cell (default for column 0). */
ImGuiTableColumnFlags_IndentEnable : ImGuiTableColumnFlags : 1 << 16
/**
 * Ignore current Indent value when entering cell (default for columns > 0). Indentation changes _within_ the cell will
 * still be honored.
 */
ImGuiTableColumnFlags_IndentDisable : ImGuiTableColumnFlags : 1 << 17
/** table_headers_row() will submit an angled header row for this column. Note this will add an extra row. */
ImGuiTableColumnFlags_AngledHeader : ImGuiTableColumnFlags : 1 << 18
/** Status: is enabled == not hidden by user/api (referred to as "Hide" in _DefaultHide and _NoHide) flags. */
ImGuiTableColumnFlags_IsEnabled : ImGuiTableColumnFlags : 1 << 24
/** Status: is visible == is enabled AND not clipped by scrolling. */
ImGuiTableColumnFlags_IsVisible : ImGuiTableColumnFlags : 1 << 25
/** Status: is currently part of the sort specs */
ImGuiTableColumnFlags_IsSorted : ImGuiTableColumnFlags : 1 << 26
/** Status: is hovered by mouse */
ImGuiTableColumnFlags_IsHovered   : ImGuiTableColumnFlags : 1 << 27
ImGuiTableColumnFlags_WidthMask_  : ImGuiTableColumnFlags : ImGuiTableColumnFlags_WidthStretch
    | ImGuiTableColumnFlags_WidthFixed
ImGuiTableColumnFlags_IndentMask_ : ImGuiTableColumnFlags : ImGuiTableColumnFlags_IndentEnable
    | ImGuiTableColumnFlags_IndentDisable
ImGuiTableColumnFlags_StatusMask_ : ImGuiTableColumnFlags : ImGuiTableColumnFlags_IsEnabled
    | ImGuiTableColumnFlags_IsVisible
    | ImGuiTableColumnFlags_IsSorted
    | ImGuiTableColumnFlags_IsHovered
/** [Internal] Disable user resizing this column directly (it may however we resized indirectly from its left edge) */
ImGuiTableColumnFlags_NoDirectResize_ : ImGuiTableColumnFlags : 1 << 30

// Flags for table_next_row()
ImGuiTableRowFlags_None : ImGuiTableRowFlags : 0
/**
 * Identify header row (set default background color + width of its contents accounted differently for auto column
 * width)
 */
ImGuiTableRowFlags_Headers : ImGuiTableRowFlags : 1 << 0

/*
 * Enum for table_set_bg_color()
 * Background colors are rendering in 3 layers:
 * - Layer 0: draw with RowBg0 color if set, otherwise draw with ColumnBg0 if set.
 * - Layer 1: draw with RowBg1 color if set, otherwise draw with ColumnBg1 if set.
 * - Layer 2: draw with CellBg color if set.
 * The purpose of the two row/columns layers is to let you decide if a background color change should override or blend
 * with the existing color. When using ImGuiTableFlags_RowBg on the table, each row has the RowBg0 color automatically
 * set for odd/even rows. If you set the color of RowBg0 target, your color will override the existing RowBg0 color.
 * If you set the color of RowBg1 or ColumnBg1 target, your color will blend over the RowBg0 color.
 */
ImGuiTableBgTarget :: enum #backed_by(u32) {
    None,
    /**
     * Set row background color 0 (generally used for background, automatically set when ImGuiTableFlags_RowBg is used)
     */
    RowBg0,
    /** Set row background color 1 (generally used for selection marking) */
    RowBg1,
    /** Set cell background color (top-most color) */
    CellBg,
}

/*
 * Sorting specifications for a table (often handling sort specs for a single column, occasionally more)
 * Obtained by calling table_get_sort_specs().
 * When 'SpecsDirty == true' you can sort your data. It will be true with sorting specs have changed since last call, or
 * the first time. Make sure to set 'SpecsDirty = false' after sorting, else you may wastefully sort your data every
 * frame!
 */
ImGuiTableSortSpecs :: struct {
    /** Pointer to sort spec array. */
    specs : ptr[ImGuiTableColumnSortSpecs]?,
    /**
     * Sort spec count. Most often 1. May be > 1 when ImGuiTableFlags_SortMulti is enabled. May be == 0 when
     * ImGuiTableFlags_SortTristate is enabled.
     */
    specs_count : i32,
    /** Set to true when specs have changed since last time! Use this to sort again, then clear the flag. */
    specs_dirty : bool,
}

// Sorting specification for one column of a table (sizeof == 12 bytes)
ImGuiTableColumnSortSpecs :: struct {
    /**
     * User data for the column (if specified by a table_setup_column() call in the 'ImGuiID user_data' field). FIXME:
     * Should be called 'UserData'..
     */
    column_user_id : ImGuiID,
    /** Index of the column */
    column_index : i16,
    /**
     * Index within parent ImGuiTableSortSpecs (always stored in order starting from 0, tables sorted on a single
     * criteria will always have a 0 here)
     */
    sort_order : i16,
    /** ImGuiSortDirection_Ascending or ImGuiSortDirection_Descending */
    sort_direction : ImGuiSortDirection,
}

// [SECTION] Helpers: Debug log, memory allocations macros, ImVector<>

/**
 * IM_DELETE: free one T from new. Hemera's types have no destructors, so what p holds is freed by the caller first.
 *
 * @param p The T, from new with the context's allocator; nothing happens for null, as upstream's.
 */
im_delete :: fn[T](g : ptr[mut ImGuiContext], p : ptr[mut T]?) {
    match p {
        case Some(item) => free(item)
        case None => {}
    }
}

// [SECTION] ImGuiStyle

ImGuiStyle :: struct {
    /**
     * Current base font size before external global factors are applied. Use push_font(NULL, size) to modify. Use
     * get_font_size() to obtain scaled value.
     */
    font_size_base : f32,
    /** Main global scale factor. May be set by application once, or exposed to end-user. */
    font_scale_main : f32 = 1.0,
    /**
     * Additional global scale factor from viewport/monitor contents scale. In docking branch: when
     * io.config_dpi_scale_fonts is enabled, this is automatically overwritten when changing monitor DPI.
     */
    font_scale_dpi : f32 = 1.0,
    /** Global alpha applies to everything in Dear ImGui. */
    alpha : f32 = 1.0,
    /** Additional alpha multiplier applied by begin_disabled(). Multiply over current value of Alpha. */
    disabled_alpha : f32 = 0.60,
    /** Padding within a window. */
    window_padding : ImVec2 = f32.[8, 8],
    /**
     * Radius of window corners rounding. Set to 0.0f to have rectangular windows. Large values tend to lead to variety
     * of artifacts and are not recommended.
     */
    window_rounding : f32,
    /**
     * Thickness of border around windows. Generally set to 0.0f or 1.0f. (Other values are not well tested and more
     * CPU/GPU costly).
     */
    window_border_size : f32 = 1.0,
    /**
     * Hit-testing extent outside/inside resizing border. Also extend determination of hovered window. Generally
     * meaningfully larger than window_border_size to make it easy to reach borders.
     */
    window_border_hover_padding : f32 = 4.0,
    /**
     * Minimum window size. This is a global setting. If you want to constrain individual windows, use
     * set_next_window_size_constraints().
     */
    window_min_size : ImVec2 = f32.[32, 32],
    /** Alignment for title bar text. Defaults to (0.0f,0.5f) for left-aligned,vertically centered. */
    window_title_align : ImVec2 = f32.[0.0, 0.5],
    /** Side of the collapsing/docking button in the title bar (None/Left/Right). Defaults to ImGuiDir_Left. */
    window_menu_button_position : ImGuiDir = .Left,
    /** Radius of child window corners rounding. Set to 0.0f to have rectangular windows. */
    child_rounding : f32,
    /**
     * Thickness of border around child windows. Generally set to 0.0f or 1.0f. (Other values are not well tested and
     * more CPU/GPU costly).
     */
    child_border_size : f32 = 1.0,
    /** Radius of popup window corners rounding. (Note that tooltip windows use window_rounding) */
    popup_rounding : f32,
    /**
     * Thickness of border around popup/tooltip windows. Generally set to 0.0f or 1.0f. (Other values are not well
     * tested and more CPU/GPU costly).
     */
    popup_border_size : f32 = 1.0,
    /** Padding within a framed rectangle (used by most widgets). */
    frame_padding : ImVec2 = f32.[4, 3],
    /** Radius of frame corners rounding. Set to 0.0f to have rectangular frame (used by most widgets). */
    frame_rounding : f32,
    /**
     * Thickness of border around frames. Generally set to 0.0f or 1.0f. (Other values are not well tested and more
     * CPU/GPU costly).
     */
    frame_border_size : f32,
    /** Horizontal and vertical spacing between widgets/lines. */
    item_spacing : ImVec2 = f32.[8, 4],
    /** Horizontal and vertical spacing between within elements of a composed widget (e.g. a slider and its label). */
    item_inner_spacing : ImVec2 = f32.[4, 4],
    /**
     * Padding within a table cell. Cellpadding.x is locked for entire table. cell_padding.y may be altered between
     * different rows.
     */
    cell_padding : ImVec2 = f32.[4, 2],
    /**
     * Expand reactive bounding box for touch-based system where touch position is not accurate enough. Unfortunately we
     * don't sort widgets so priority on overlap will always be given to the first widget. So don't grow this too much!
     */
    touch_extra_padding : ImVec2,
    /** Horizontal indentation when e.g. entering a tree node. Generally == (FontSize + frame_padding.x*2). */
    indent_spacing : f32 = 21.0,
    /** Minimum horizontal spacing between two columns. Preferably > (frame_padding.x + 1). */
    columns_min_spacing : f32 = 6.0,
    /** Width of the vertical scrollbar, Height of the horizontal scrollbar. */
    scrollbar_size : f32 = 14.0,
    /** Radius of grab corners for scrollbar. */
    scrollbar_rounding : f32 = 9.0,
    /** Padding of scrollbar grab within its frame (same for both axes). */
    scrollbar_padding : f32 = 2.0,
    /** Minimum width/height of a grab box for slider/scrollbar. */
    grab_min_size : f32 = 12.0,
    /** Radius of grabs corners rounding. Set to 0.0f to have rectangular slider grabs. */
    grab_rounding : f32,
    /** The size in pixels of the dead-zone around zero on logarithmic sliders that cross zero. */
    log_slider_deadzone : f32 = 4.0,
    /** Rounding of Image() calls. */
    image_rounding : f32,
    /** Thickness of border around Image() calls. */
    image_border_size : f32,
    /** Radius of upper corners of a tab. Set to 0.0f to have rectangular tabs. */
    tab_rounding : f32 = 5.0,
    /** Thickness of border around tabs. */
    tab_border_size : f32,
    /** Minimum tab width, to make tabs larger than their contents. TabBar buttons are not affected. */
    tab_min_width_base : f32 = 1.0,
    /** Minimum tab width after shrinking, when using ImGuiTabBarFlags_FittingPolicyMixed policy. */
    tab_min_width_shrink : f32 = 80.0,
    /**
     * -1: always visible. 0.0f: visible when hovered. >0.0f: visible when hovered if minimum width. FLT_MAX: never
     * shrink, will behave like ImGuiTabBarFlags_FittingPolicyScroll.
     */
    tab_close_button_min_width_selected : f32 = -1.0,
    /**
     * -1: always visible. 0.0f: visible when hovered. >0.0f: visible when hovered if minimum width. FLT_MAX: never show
     * close button when unselected.
     */
    tab_close_button_min_width_unselected : f32,
    /** Thickness of tab-bar separator, which takes on the tab active color to denote focus. */
    tab_bar_border_size : f32 = 1.0,
    /** Thickness of tab-bar overline, which highlights the selected tab-bar. */
    tab_bar_overline_size : f32 = 1.0,
    /** Angle of angled headers (supported values range from -50.0f degrees to +50.0f degrees). */
    table_angled_headers_angle : f32 = 35.0 * (IM_PI / 180.0),
    /** Alignment of angled headers within the cell */
    table_angled_headers_text_align : ImVec2 = f32.[0.5, 0.0],
    /**
     * Default way to draw lines connecting TreeNode hierarchy. ImGuiTreeNodeFlags_DrawLinesNone or
     * ImGuiTreeNodeFlags_DrawLinesFull or ImGuiTreeNodeFlags_DrawLinesToNodes.
     */
    tree_lines_flags : ImGuiTreeNodeFlags = ImGuiTreeNodeFlags_DrawLinesNone,
    /** Thickness of outlines when using ImGuiTreeNodeFlags_DrawLines. */
    tree_lines_size : f32 = 1.0,
    /** Radius of lines connecting child nodes to the vertical line. */
    tree_lines_rounding : f32,
    /** Radius of MenuItem, BeginMenu rounding. */
    menu_item_rounding : f32,
    /**
     * Radius of Selectable rounding. MODIFYING THIS IS DISCOURAGED. CONTIGUOUS SELECTIONS WILL NOT LOOK RIGHT. (#7589)
     */
    selectable_rounding : f32,
    /** Radius of the drag and drop target frame. When <0.0f: use frame_rounding. */
    drag_drop_target_rounding : f32,
    /** Thickness of the drag and drop target border. */
    drag_drop_target_border_size : f32 = 2.0,
    /** Size to expand the drag and drop target from actual target item size. */
    drag_drop_target_padding : f32 = 3.0,
    /**
     * Size of R/G/B/A color markers for color_edit4() and for Drags/Sliders when using ImGuiSliderFlags_ColorMarkers.
     */
    color_marker_size : f32 = 3.0,
    /** Side of the color button in the ColorEdit4 widget (left/right). Defaults to ImGuiDir_Right. */
    color_button_position : ImGuiDir = .Right,
    /** Alignment of button text when button is larger than text. Defaults to (0.5f, 0.5f) (centered). */
    button_text_align : ImVec2 = f32.[0.5, 0.5],
    /**
     * Alignment of selectable text. Defaults to (0.0f, 0.0f) (top-left aligned). It's generally important to keep this
     * left-aligned if you want to lay multiple items on a same line.
     */
    selectable_text_align : ImVec2,
    /** Thickness of cursor/caret in input_text(). */
    input_text_cursor_size : f32 = 1.0,
    /** Thickness of border in separator(). Must be >= 1.0f. */
    separator_size : f32 = 1.0,
    /** Thickness of border in separator_text() */
    separator_text_border_size : f32 = 3.0,
    /** Alignment of text within the separator. Defaults to (0.0f, 0.5f) (left aligned, center). */
    separator_text_align : ImVec2 = f32.[0.0, 0.5],
    /**
     * Horizontal offset of text from each edge of the separator + spacing on other axis. Generally small values. .y is
     * recommended to be == frame_padding.y.
     */
    separator_text_padding : ImVec2 = f32.[20.0, 3.0],
    /** Apply to regular windows: amount which we enforce to keep visible when moving near edges of your screen. */
    display_window_padding : ImVec2 = f32.[19, 19],
    /**
     * Apply to every windows, menus, popups, tooltips: amount where we avoid displaying contents. Adjust if you cannot
     * see the edges of your screen (e.g. on a TV where scaling has not been configured).
     */
    display_safe_area_padding : ImVec2 = f32.[3, 3],
    /** Docking nodes have their own close_button() to close all docked windows. */
    docking_node_has_close_button : bool = true,
    /** Thickness of resizing border between docked windows */
    docking_separator_size : f32 = 2.0,
    /**
     * Scale software rendered mouse cursor (when io.mouse_draw_cursor is enabled). We apply per-monitor DPI scaling
     * over this scale. May be removed later.
     */
    mouse_cursor_scale : f32 = 1.0,
    /** Width/height factor of arrows (0.0f..1.0f). */
    symbol_arrow_size_factor : ImVec2 = f32.[0.72, 0.40],
    /** Thickness factor of arrows (0.0f..0.5f). 0.0f=Fill. >0.0f=Stroke. */
    symbol_arrow_thickness_factor : f32 = 0.30,
    /**
     * Enable anti-aliased lines/borders. Used at the beginning of the frame to set ImDrawFlags_AALines in all
     * draw-lists.
     */
    anti_aliased_lines : bool = true,
    /**
     * Enable anti-aliased lines/borders ends. Nicer for thick lines but more expensive. Used at the beginning of the
     * frame to set ImDrawFlags_AALineEnds in all draw-lists.
     */
    anti_aliased_line_ends : bool,
    /**
     * Enable anti-aliased edges around filled shapes (rounded rectangles, circles, etc.). Used at the beginning of the
     * frame to set ImDrawFlags_AAFill in all draw-lists.
     */
    anti_aliased_fill : bool = true,
    /**
     * Maximum error (in pixels) when using PathBezierCurveTo() without a specific number of segments. Decrease for
     * highly tessellated curves (higher quality, more polygons), increase to reduce quality.
     */
    curve_tessellation_max_error : f32 = 1.12,
    /**
     * Maximum error (in pixels) allowed when using AddCircle()/AddCircleFilled() or drawing rounded corner rectangles
     * with no explicit segment count specified. Decrease for higher quality but more geometry.
     */
    circle_tessellation_max_error : f32 = 0.30,
    colors : ImVec4[ImGuiCol_COUNT],
    /** Delay for is_item_hovered(ImGuiHoveredFlags_Stationary). Time required to consider mouse stationary. */
    hover_stationary_delay : f32 = 0.15,
    /** Delay for is_item_hovered(ImGuiHoveredFlags_DelayShort). Usually used along with hover_stationary_delay. */
    hover_delay_short : f32 = 0.15,
    /** Delay for is_item_hovered(ImGuiHoveredFlags_DelayNormal). " */
    hover_delay_normal : f32 = 0.40,
    /**
     * Default flags when using is_item_hovered(ImGuiHoveredFlags_ForTooltip) or begin_item_tooltip()/set_item_tooltip()
     * while using mouse.
     */
    hover_flags_for_tooltip_mouse : ImGuiHoveredFlags = ImGuiHoveredFlags_Stationary
        | ImGuiHoveredFlags_DelayShort
        | ImGuiHoveredFlags_AllowWhenDisabled,
    /**
     * Default flags when using is_item_hovered(ImGuiHoveredFlags_ForTooltip) or begin_item_tooltip()/set_item_tooltip()
     * while using keyboard/gamepad.
     */
    hover_flags_for_tooltip_nav : ImGuiHoveredFlags = ImGuiHoveredFlags_NoSharedDelay
        | ImGuiHoveredFlags_DelayNormal
        | ImGuiHoveredFlags_AllowWhenDisabled,
    /** FIXME-WIP: Reference scale, as applied by ScaleAllSizes(). PLEASE DO NOT USE THIS FOR NOW. */
    main_scale : f32 = 1.0,
    /** FIXME: Temporary hack until we finish remaining work. */
    next_frame_font_size_base : f32,
}

// Upstream's ImGuiStyle() does more than set fields: make_style.
/** ImGuiStyle(): upstream's sizes, its fields' defaults, and the dark colours. */
make_style :: fn() -> ImGuiStyle {
    style := ImGuiStyle.{}
    style_colors_dark(&style)
    return style
}

// [SECTION] ImGuiIO

/*
 * [Internal] Storage used by is_key_down(), is_key_pressed() etc functions.
 * If prior to 1.87 you used io.KeysDownDuration[] (which was marked as internal), you should use
 * get_key_data(key).down_duration and *NOT* io.keys_data[key]->DownDuration.
 */
ImGuiKeyData :: struct {
    /** True for if key is down */
    down : bool,
    /*
     * Upstream's ImGuiKeyData sets nothing, and ImGuiIO() sets these to -1 for each key of KeysData, the only
     * ImGuiKeyData there is: they're defaults here so io.keys_data gets them.
     */
    /** Duration the key has been down (<0.0f: not pressed, 0.0f: just pressed, >0.0f: time held) */
    down_duration : f32 = -1.0,
    /** Last frame duration the key has been down */
    down_duration_prev : f32 = -1.0,
    /** 0.0f..1.0f for gamepad values */
    analog_value : f32,
}

ImGuiIO :: struct {
    /**
     * = 0              // See ImGuiConfigFlags_ enum. Set by user/application. Keyboard/Gamepad navigation options,
     * etc.
     */
    config_flags : ImGuiConfigFlags = ImGuiConfigFlags_None,
    /**
     * = 0              // See ImGuiBackendFlags_ enum. Set by backend (imgui_impl_xxx files or custom backend) to
     * communicate features supported by the backend.
     */
    backend_flags : ImGuiBackendFlags = ImGuiBackendFlags_None,
    /** <unset>          // Main display size, in pixels (== get_main_viewport().size). May change every frame. */
    display_size : ImVec2 = f32.[-1.0, -1.0],
    /**
     * = (1, 1)         // Main display density. For retina display where window coordinates are different from
     * framebuffer coordinates. This will affect font density + will end up in ImDrawData.framebuffer_scale.
     */
    display_framebuffer_scale : ImVec2 = f32.[1.0, 1.0],
    /** = 1.0f/60.0f     // Time elapsed since last frame, in seconds. May change every frame. */
    delta_time : f32 = 1.0 / 60.0,
    /** = 5.0f           // Minimum time between saving positions/sizes to .ini file, in seconds. */
    ini_saving_rate : f32 = 5.0,
    /**
     * = "imgui.ini"    // Path to .ini file (important: default "imgui.ini" is relative to current working dir!). Set
     * NULL to disable automatic .ini loading/saving or if you want to manually call LoadIniSettingsXXX() /
     * SaveIniSettingsXXX() functions.
     */
    ini_filename : string = "imgui.ini",
    /** = "imgui_log.txt"// Path to .log file (default parameter to log_to_file when no file is specified). */
    log_filename : string = "imgui_log.txt",
    /** = NULL           // Store your own data. */
    user_data : rawptr,
    /** <auto>           // Font atlas: load, rasterize and pack one or more fonts into a single texture. */
    fonts : ptr[mut ImFontAtlas]?,
    /** = NULL           // Font to use on new_frame(). Use NULL to uses Fonts->Fonts[0]. */
    font_default : ptr[mut ImFont]?,
    /** = false          // Allow user scaling text of individual window with Ctrl+Wheel. */
    font_allow_user_scaling : bool,
    /**
     * = false          // Swap Activate<>Cancel (A<>B) buttons, matching typical "Nintendo/Japanese style" gamepad
     * layout.
     */
    config_nav_swap_gamepad_buttons : bool,
    /**
     * = false          // Directional/tabbing navigation teleports the mouse cursor. May be useful on TV/console
     * systems where moving a virtual mouse is difficult. Will update io.mouse_pos and set io.want_set_mouse_pos=true.
     */
    config_nav_move_set_mouse_pos : bool,
    /** = true           // Sets io.want_capture_keyboard when io.nav_active is set. */
    config_nav_capture_keyboard : bool = true,
    /**
     * = true           // Pressing Escape can clear focused item + navigation id/highlight. Set to false if you want to
     * always keep highlight on.
     */
    config_nav_escape_clear_focus_item : bool = true,
    /**
     * = false          // Pressing Escape can clear focused window as well (super set of
     * io.config_nav_escape_clear_focus_item).
     */
    config_nav_escape_clear_focus_window : bool,
    /** = true           // Using directional navigation key makes the cursor visible. Mouse click hides the cursor. */
    config_nav_cursor_visible_auto : bool = true,
    /** = false          // Navigation cursor is always visible. */
    config_nav_cursor_visible_always : bool,
    /**
     * = false          // Simplified docking mode: disable window splitting, so docking is limited to merging multiple
     * windows together into tab-bars.
     */
    config_docking_no_split : bool,
    /**
     * = false          // Simplified docking mode: disable window merging into the same tab-bar, so docking is limited
     * to splitting windows.
     */
    config_docking_no_docking_over : bool,
    /**
     * = false          // Enable docking with holding Shift key (reduce visual noise, allows dropping in wider space)
     */
    config_docking_with_shift : bool,
    /**
     * = false          // [BETA] [FIXME: This currently creates regression with auto-sizing and general overhead] Make
     * every single floating window display within a docking node.
     */
    config_docking_always_tab_bar : bool,
    /**
     * = false          // [BETA] Make window or viewport transparent when docking and only display docking boxes on the
     * target viewport. Useful if rendering of multiple viewports cannot be synced. Best used with
     * config_viewports_no_auto_merge.
     */
    config_docking_transparent_payload : bool,
    /**
     * = false;         // Set to make all floating imgui windows always create their own viewport. Otherwise, they are
     * merged into the main host viewports when overlapping it. May also set ImGuiViewportFlags_NoAutoMerge on
     * individual viewport.
     */
    config_viewports_no_auto_merge : bool,
    /**
     * = false          // Disable default OS task bar icon flag for secondary viewports. When a viewport doesn't want a
     * task bar icon, ImGuiViewportFlags_NoTaskBarIcon will be set on it.
     */
    config_viewports_no_task_bar_icon : bool,
    /**
     * = true           // Disable default OS window decoration flag for secondary viewports. When a viewport doesn't
     * want window decorations, ImGuiViewportFlags_NoDecoration will be set on it. Enabling decoration can create
     * subsequent issues at OS levels (e.g. minimum window size).
     */
    config_viewports_no_decoration : bool = true,
    /**
     * = true           // Disable setting OS window parent to main viewport by default. The platform backend is
     * expected to honor `viewport.parent_viewport_id` to set up a parent/child relationship between the OS windows
     * (supported if ImGuiBackendFlags_HasParentViewport is set). When parented: child windows always appear in front of
     * their parent. Set to false if you want viewports to automatically be parented to the main viewport, otherwise all
     * viewports will be top-level OS windows. Parent/child relationship may be set on a per-window basis using
     * ImGuiWindowClass.
     */
    config_viewports_no_default_parent : bool = true,
    /**
     * = true // When a platform window is focused (e.g. using Alt+Tab, clicking Platform Title Bar), apply
     * corresponding focus on imgui windows (may clear focus/active id from imgui windows located in other platform
     * windows). In principle this is better enabled but we provide an opt-out, because some Linux window managers tend
     * to eagerly focus windows (e.g. on mouse hover, or even a simple window pos/size change).
     */
    config_viewports_platform_focus_sets_im_gui_focus : bool = true,
    /**
     * = false          // [EXPERIMENTAL] Automatically overwrite style.font_scale_dpi when Monitor DPI changes. This
     * will scale fonts but _NOT_ scale sizes/padding for now.
     */
    config_dpi_scale_fonts : bool,
    /** = false          // [EXPERIMENTAL] Scale Dear ImGui and Platform Windows when Monitor DPI changes. */
    config_dpi_scale_viewports : bool,
    /**
     * = defined(__APPLE__) // Swap Cmd<>Ctrl keys + OS X style text editing cursor movement using Alt instead of Ctrl,
     * Shortcuts using Cmd/Super instead of Ctrl, Line/Text Start and End using Cmd+Arrows instead of Home/End, Double
     * click selects by word instead of selecting whole text, Multi-selection in lists uses Cmd/Super instead of Ctrl.
     */
    config_mac_osx_behaviors : bool = OS == .Mac,
    /**
     * = true           // Enable input queue trickling: some types of events submitted during the same frame (e.g.
     * button down + up) will be spread over multiple frames, improving interactions with low framerates.
     */
    config_input_trickle_event_queue : bool = true,
    /** = true           // Enable blinking cursor (optional as some users consider it to be distracting). */
    config_input_text_cursor_blink : bool = true,
    /**
     * = false          // [BETA] Pressing Enter will reactivate item and select all text (single-line only). Ctrl+Enter
     * or Shift+Enter will deactivate normally.
     */
    config_input_text_enter_keep_active : bool,
    /**
     * = <defaults>     // Current settings for ColorEdit/ColorPicker widgets. Must have one bit of
     * ImGuiColorEditFlags_DisplayMask_, one bit of ImGuiColorEditFlags_DataTypeMask_, one bit of
     * ImGuiColorEditFlags_PickerMask_, one bit of ImGuiColorEditFlags_InputMask_. Defaults to
     * ImGuiColorEditFlags_DefaultOptions_. May be further edited by users, unless you also set
     * ImGuiColorEditFlags_NoOptions.
     */
    config_color_edit_flags : ImGuiColorEditFlags = ImGuiColorEditFlags_DefaultOptions_,
    /**
     * = false          // [BETA] Enable turning DragXXX widgets into text input with a simple mouse click-release
     * (without moving). Not desirable on devices without a keyboard.
     */
    config_drag_click_to_input_text : bool,
    /**
     * = true           // Enable resizing of windows from their edges and from the lower-left corner. This requires
     * ImGuiBackendFlags_HasMouseCursors for better mouse cursor feedback. (This used to be a per-window
     * ImGuiWindowFlags_ResizeFromAnySide flag)
     */
    config_windows_resize_from_edges : bool = true,
    /**
     * = false      // Enable allowing to move windows only when clicking on their title bar. Does not apply to windows
     * without a title bar.
     */
    config_windows_move_from_title_bar_only : bool,
    /**
     * = false      // [EXPERIMENTAL] Ctrl+C copy the contents of focused window into the clipboard. Experimental
     * because: (1) has known issues with nested Begin/End pairs (2) text output quality varies (3) text output is in
     * submission order rather than spatial order.
     */
    config_windows_copy_contents_with_ctrl_c : bool,
    /**
     * = true           // Enable scrolling page by page when clicking outside the scrollbar grab. When disabled, always
     * scroll to clicked location. When enabled, Shift+Click scrolls to clicked location.
     */
    config_scrollbar_scroll_by_page : bool = true,
    /**
     * = true         // Enable loading/saving last used day (YYYYMMDD) in some .ini struct, making things easier to
     * audit and allowing custom tools to cleanup old data.
     */
    config_ini_settings_save_last_used_date : bool = true,
    /**
     * = 0          // [BETA] Set number of months after which unused .ini entries are discarded on load. Require
     * platform_io.platform_session_date to be set. For systems supporting the feature, .ini entries without a LastUsed
     * field will always be discarded! Please report if you are using this.
     */
    config_ini_settings_auto_discard_months : i32,
    /**
     * = false          // Save .ini data with extra comments (particularly helpful for Docking, but makes saving
     * slower)
     */
    config_debug_ini_settings : bool,
    /**
     * = false          // Request ImGui to draw a mouse cursor for you (if you are on a platform without a mouse
     * cursor). Cannot be easily renamed to 'io.ConfigXXX' because this is frequently used by backend implementations.
     */
    mouse_draw_cursor : bool,
    /**
     * = 60.0f          // Timer (in seconds) to free transient windows/tables memory buffers when unused. Set to -1.0f
     * to disable.
     */
    config_memory_compact_timer : f32 = 60.0,
    /** = 0.30f          // Time for consecutive clicks to account as a double-click, in seconds. */
    mouse_double_click_time : f32 = 0.30,
    /** = 6.0f           // Distance threshold to stay in to validate a double-click or multiple clicks, in pixels. */
    mouse_double_click_max_dist : f32 = 6.0,
    /**
     * = 0.60f          // Time for a delayed click when using get_item_clicked_count_with_single_click_delay() or
     * is_mouse_released_with_delay(), in seconds. Must be > io.mouse_double_click_time.
     */
    mouse_single_click_delay : f32 = 0.50,
    /** = 6.0f           // Distance threshold before considering we are dragging. */
    mouse_drag_threshold : f32 = 6.0,
    /**
     * = 0.275f         // When holding a key/button, time before it starts repeating, in seconds (for buttons in Repeat
     * mode, etc.).
     */
    key_repeat_delay : f32 = 0.275,
    /** = 0.050f         // When holding a key/button, rate at which it repeats, in seconds. */
    key_repeat_rate : f32 = 0.050,
    /**
     * = true       // Enable error recovery support. Some errors won't be detected and lead to direct crashes if
     * recovery is disabled.
     */
    config_error_recovery : bool = true,
    /**
     * = true       // Enable asserts on recoverable error. By default call IM_ASSERT() when returning from a failing
     * IM_ASSERT_USER_ERROR()
     */
    config_error_recovery_enable_assert : bool = true,
    /** = true       // Enable debug log output on recoverable errors. */
    config_error_recovery_enable_debug_log : bool = true,
    /**
     * = true       // Enable tooltip on recoverable errors. The tooltip include a way to enable asserts if they were
     * disabled.
     */
    config_error_recovery_enable_tooltip : bool = true,
    /** = false          // Enable various tools calling IM_DEBUG_BREAK(). */
    config_debug_is_debugger_present : bool,
    /**
     * = true           // Highlight and show an error message popup when multiple items have conflicting identifiers.
     */
    config_debug_highlight_id_conflicts : bool = true,
    /** =true // Show "Item Picker" button in aforementioned popup. */
    config_debug_highlight_id_conflicts_show_item_picker : bool = true,
    /**
     * = false          // First-time calls to begin()/begin_child() will return false. NEEDS TO BE SET AT APPLICATION
     * BOOT TIME if you don't want to miss windows.
     */
    config_debug_begin_return_value_once : bool,
    /**
     * = false          // Some calls to begin()/begin_child() will return false. Will cycle through window depths then
     * repeat. Suggested use: add "io.ConfigDebugBeginReturnValue = io.key_shift" in your main loop then occasionally
     * press SHIFT. Windows should be flickering while running.
     */
    config_debug_begin_return_value_loop : bool,
    /**
     * = false          // Ignore io.AddFocusEvent(false), consequently not calling
     * io.ClearInputKeys()/io.ClearInputMouse() in input processing.
     */
    config_debug_ignore_focus_loss : bool,
    /** false // Default all ImDrawList to ImDrawFlags_StrokeLegacy mode, mimicking pre-1.93.0 rendering. */
    config_debug_draw_list_defaults_to_stroke_legacy : bool,
    /** = NULL */
    backend_platform_name : string,
    /** = NULL */
    backend_renderer_name : string,
    /** = NULL           // User data for platform backend */
    backend_platform_user_data : rawptr,
    /** = NULL           // User data for renderer backend */
    backend_renderer_user_data : rawptr,
    /** = NULL           // User data for non C++ programming language backend */
    backend_language_user_data : rawptr,
    /**
     * Set when Dear ImGui will use mouse inputs, in this case do not dispatch them to your main game/application
     * (either way, always pass on mouse inputs to imgui). (e.g. unclicked mouse is hovering over an imgui window,
     * widget is active, mouse was clicked over an imgui window, etc.).
     */
    want_capture_mouse : bool,
    /**
     * Set when Dear ImGui will use keyboard inputs, in this case do not dispatch them to your main game/application
     * (either way, always pass keyboard inputs to imgui). (e.g. InputText active, or an imgui window is focused and
     * navigation is enabled, etc.).
     */
    want_capture_keyboard : bool,
    /**
     * Mobile/console: when set, you may display an on-screen keyboard. This is set by Dear ImGui when it wants textual
     * keyboard input to happen (e.g. when a InputText widget is active).
     */
    want_text_input : bool,
    /**
     * mouse_pos has been altered, backend should reposition mouse on next frame. Rarely used! Set only when
     * io.config_nav_move_set_mouse_pos is enabled.
     */
    want_set_mouse_pos : bool,
    /**
     * When manual .ini load/save is active (io.ini_filename == NULL), this will be set to notify your application that
     * you can call save_ini_settings_to_memory() and save yourself. Important: clear io.want_save_ini_settings yourself
     * after saving!
     */
    want_save_ini_settings : bool,
    /**
     * Keyboard/Gamepad navigation is currently allowed (will handle ImGuiKey_NavXXX events) = a window is focused and
     * it doesn't use the ImGuiWindowFlags_NoNavInputs flag.
     */
    nav_active : bool,
    /** Keyboard/Gamepad navigation highlight is visible and allowed (will handle ImGuiKey_NavXXX events). */
    nav_visible : bool,
    /**
     * Estimate of application framerate (rolling average over 60 frames, based on io.delta_time), in frame per second.
     * Solely for convenience. Slow applications may not want to use a moving average or may want to reset underlying
     * buffers occasionally.
     */
    framerate : f32,
    /** Vertices output during last call to render() */
    metrics_render_vertices : i32,
    /** Indices output during last call to render() = number of triangles * 3 */
    metrics_render_indices : i32,
    /** Number of visible windows */
    metrics_render_windows : i32,
    /** Number of active windows */
    metrics_active_windows : i32,
    /**
     * Mouse delta. Note that this is zero if either current or previous position are invalid (-FLT_MAX,-FLT_MAX), so a
     * disappearing/reappearing mouse won't have a huge delta.
     */
    mouse_delta : ImVec2,
    /**
     * Parent UI context. create_context sets it, and code that keeps a pointer to the context copies this one: a g
     * parameter can't be stored, but what's read from it can.
     */
    ctx : ptr[mut ImGuiContext],
    /**
     * Mouse position, in pixels. Set to ImVec2(-FLT_MAX, -FLT_MAX) if mouse is unavailable (on another screen, etc.)
     */
    mouse_pos : ImVec2 = f32.[-FLT_MAX, -FLT_MAX],
    /**
     * Mouse buttons: 0=left, 1=right, 2=middle + extras (ImGuiMouseButton_COUNT == 5). Dear ImGui mostly uses left and
     * right buttons. Other buttons allow us to track if the mouse is being used by your application + available to user
     * as a convenience via IsMouse** API.
     */
    mouse_down : bool[5],
    /**
     * Mouse wheel Vertical: 1 unit scrolls about 5 lines text. >0 scrolls Up, <0 scrolls Down. Hold Shift to turn
     * vertical scroll into horizontal scroll.
     */
    mouse_wheel : f32,
    /**
     * Mouse wheel Horizontal. >0 scrolls Left, <0 scrolls Right. Most users don't have a mouse with a horizontal wheel,
     * may not be filled by all backends.
     */
    mouse_wheel_h : f32,
    /** Mouse actual input peripheral (Mouse/TouchScreen/Pen). */
    mouse_source : ImGuiMouseSource = .Mouse,
    /**
     * (Optional) Modify using io.AddMouseViewportEvent(). With multi-viewports: viewport the OS mouse is hovering. If
     * possible _IGNORING_ viewports with the ImGuiViewportFlags_NoInputs flag is much better (few backends can handle
     * that). Set io.backend_flags |= ImGuiBackendFlags_HasMouseHoveredViewport if you can provide this info. If you
     * don't imgui will infer the value using the rectangles and last focused time of the viewports it knows about
     * (ignoring other OS windows).
     */
    mouse_hovered_viewport : ImGuiID,
    /** Keyboard modifier down: Ctrl (non-macOS), Cmd (macOS) */
    key_ctrl : bool,
    /** Keyboard modifier down: Shift */
    key_shift : bool,
    /** Keyboard modifier down: Alt */
    key_alt : bool,
    /** Keyboard modifier down: Windows/Super (non-macOS), Ctrl (macOS) */
    key_super : bool,
    /**
     * Key mods flags (any of ImGuiMod_Ctrl/ImGuiMod_Shift/ImGuiMod_Alt/ImGuiMod_Super flags, same as
     * io.key_ctrl/key_shift/key_alt/key_super but merged into flags). Read-only, updated by new_frame()
     */
    key_mods : ImGuiKeyChord,
    /**
     * Key state for all known keys. MUST use 'key - ImGuiKey_NamedKey_BEGIN' as index. Use IsKeyXXX() functions to
     * access this.
     */
    keys_data : ImGuiKeyData[ImGuiKey_NamedKey_COUNT],
    /**
     * Alternative to want_capture_mouse: (want_capture_mouse == true && want_capture_mouse_unless_popup_close == false)
     * when a click over void is expected to close a popup.
     */
    want_capture_mouse_unless_popup_close : bool,
    /**
     * Previous mouse position (note that mouse_delta is not necessary == mouse_pos-mouse_pos_prev, in case either
     * position is invalid)
     */
    mouse_pos_prev : ImVec2 = f32.[-FLT_MAX, -FLT_MAX],
    /** Position at time of clicking */
    mouse_clicked_pos : ImVec2[5],
    /** Time of last click (used to figure out double-click) */
    mouse_clicked_time : f64[5],
    /** Mouse button went from !Down to Down (same as mouse_clicked_count[x] != 0) */
    mouse_clicked : bool[5],
    /** Has mouse button been double-clicked? (same as mouse_clicked_count[x] == 2) */
    mouse_double_clicked : bool[5],
    /**
     * == 0 (not clicked), == 1 (same as mouse_clicked[]), == 2 (double-clicked), == 3 (triple-clicked) etc. when going
     * from !Down to Down
     */
    mouse_clicked_count : u16[5],
    /** Count successive number of clicks. Stays valid after mouse release. Reset after another click is done. */
    mouse_clicked_last_count : u16[5],
    /** Mouse button went from Down to !Down */
    mouse_released : bool[5],
    /**
     * Time of last released (rarely used! but useful to handle delayed single-click when trying to disambiguate them
     * from double-click).
     */
    mouse_released_time : f64[5],
    /**
     * Track if button was clicked inside a dear imgui window or over void blocked by a popup. We don't request mouse
     * capture from the application if click started outside ImGui bounds.
     */
    mouse_down_owned : bool[5],
    /** Track if button was clicked inside a dear imgui window. */
    mouse_down_owned_unless_popup_close : bool[5],
    /**
     * On a non-Mac system, holding Shift requests WheelY to perform the equivalent of a WheelX event. On a Mac system
     * this is already enforced by the system.
     */
    mouse_wheel_request_axis_swap : bool,
    /** (OSX) Set to true when the current click was a Ctrl+Click that spawned a simulated right click */
    mouse_ctrl_left_as_right_click : bool,
    /** Duration the mouse button has been down (0.0f == just clicked) */
    mouse_down_duration : f32[5] = f32.[-1, -1, -1, -1, -1],
    /** Previous time the mouse button has been down */
    mouse_down_duration_prev : f32[5] = f32.[-1, -1, -1, -1, -1],
    /** Maximum distance, absolute, on each axis, of how much mouse has traveled from the clicking point */
    mouse_drag_max_distance_abs : ImVec2[5],
    /** Squared maximum distance of how much mouse has traveled from the clicking point (used for moving thresholds) */
    mouse_drag_max_distance_sqr : f32[5],
    /**
     * Touch/Pen pressure (0.0f to 1.0f, should be >0.0f only when mouse_down[0] == true). Helper storage currently
     * unused by Dear ImGui.
     */
    pen_pressure : f32,
    /** Only modify via AddFocusEvent() */
    app_focus_lost : bool,
    /** Only modify via SetAppAcceptingEvents() */
    app_accepting_events : bool = true,
    /** For AddInputCharacterUTF16() */
    input_queue_surrogate : u16,
    /** Queue of _characters_ input (obtained by platform backend). Fill using AddInputCharacter() helper. */
    input_queue_characters : u32[..],
}

// [SECTION] Misc data structures (ImGuiInputTextCallbackData, ImGuiSizeCallbackData, ImGuiPayload)

/*
 * Shared state of input_text(), passed as an argument to your callback when a ImGuiInputTextFlags_Callback* flag is
 * used. The callback function should return 0 by default.
 * Callbacks (follow a flag name and see comments in ImGuiInputTextFlags_ declarations for more details)
 * - ImGuiInputTextFlags_CallbackEdit:        Callback on buffer edit. Note that input_text() already returns true on
 *   edit + you can always use is_item_edited(). The callback is useful to manipulate the underlying buffer while focus
 *   is active.
 * - ImGuiInputTextFlags_CallbackAlways:      Callback on each iteration
 * - ImGuiInputTextFlags_CallbackCompletion:  Callback on pressing TAB
 * - ImGuiInputTextFlags_CallbackHistory:     Callback on pressing Up/Down arrows
 * - ImGuiInputTextFlags_CallbackCharFilter:  Callback on character inputs to replace or discard them. Modify
 *   'EventChar' to replace or discard, or return 1 in callback to discard.
 * - ImGuiInputTextFlags_CallbackResize:      Callback on buffer capacity changes request (beyond 'buf_size' parameter
 *   value), allowing the string to grow.
 *
 * #scoped, as upstream's lives on input_text's stack and buf may be the caller's buffer, which may be on its
 * stack: a callback may store a heap buffer into buf, never keep the data itself.
 */
ImGuiInputTextCallbackData :: struct #scoped {
    /** Parent UI context */
    ctx : ptr[mut ImGuiContext]?,
    /** One ImGuiInputTextFlags_Callback*    // Read-only */
    event_flag : ImGuiInputTextFlags,
    /** What user passed to input_text()      // Read-only */
    flags : ImGuiInputTextFlags,
    /** What user passed to input_text()      // Read-only */
    user_data : rawptr,
    /** Widget ID                            // Read-only */
    id : ImGuiID,
    /** Key pressed (Up/Down/TAB)            // Read-only    // [Completion,History] */
    event_key : ImGuiKey,
    /**
     * Character input                      // Read-write   // [CharFilter] Replace character with another one, or set
     * to zero to drop. return 1 is equivalent to setting event_char=0;
     */
    event_char : u32,
    /** Input field just got activated       // Read-only    // [Always] */
    event_activated : bool,
    /** Set if you modify buf/buf_text_len!    // Write        // [Completion,History,Always] */
    buf_dirty : bool,
    /**
     * Text buffer                          // Read-write   // [Resize] Can replace pointer /
     * [Completion,History,Always] Only write to pointed data, don't replace the actual pointer!
     */
    buf : mut u8[],
    /**
     * Text length (in bytes)               // Read-write   // [Resize,Completion,History,Always] Exclude
     * zero-terminator storage. In C land: == strlen(some_text), in C++ land: string.length()
     */
    buf_text_len : i32,
    /**
     * Buffer size (in bytes) = capacity+1  // Read-only    // [Resize,Completion,History,Always] Include
     * zero-terminator storage. In C land: == ARRAYSIZE(my_char_array), in C++ land: string.capacity()+1
     */
    buf_size : i32,
    /** Read-write   // [Completion,History,Always,CharFilter] */
    cursor_pos : i32,
    /** Read-write   // [Completion,History,Always,CharFilter] == to selection_end when no selection */
    selection_start : i32,
    /** Read-write   // [Completion,History,Always,CharFilter] */
    selection_end : i32,
}

input_text_callback_data_select_all :: fn(input_text_callback_data : ptr[mut ImGuiInputTextCallbackData]) {
    input_text_callback_data.selection_start = 0
    input_text_callback_data.cursor_pos = input_text_callback_data.buf_text_len
    input_text_callback_data.selection_end = input_text_callback_data.buf_text_len
}

input_text_callback_data_set_selection :: fn(
    input_text_callback_data : ptr[mut ImGuiInputTextCallbackData],
    s : i32,
    e : i32
) {
    assert(
        s >= 0 && s <= input_text_callback_data.buf_text_len,
        "ImGuiInputTextCallbackData::SetSelection: s is outside the text"
    )
    assert(
        e >= 0 && e <= input_text_callback_data.buf_text_len,
        "ImGuiInputTextCallbackData::SetSelection: e is outside the text"
    )
    input_text_callback_data.selection_start = s
    input_text_callback_data.cursor_pos = e
    input_text_callback_data.selection_end = e
}

input_text_callback_data_clear_selection :: fn(input_text_callback_data : ptr[mut ImGuiInputTextCallbackData]) {
    input_text_callback_data.selection_start = input_text_callback_data.buf_text_len
    input_text_callback_data.selection_end = input_text_callback_data.buf_text_len
}

input_text_callback_data_has_selection :: fn(input_text_callback_data : ptr[ImGuiInputTextCallbackData]) -> bool {
    return input_text_callback_data.selection_start != input_text_callback_data.selection_end
}

/*
 * Resizing callback data to apply custom constraint. As enabled by set_next_window_size_constraints(). Callback is
 * called during the next begin(). NB: For basic min/max size constraint on each axis you don't need to use the
 * callback! The set_next_window_size_constraints() parameters are enough.
 */
ImGuiSizeCallbackData :: struct {
    /**
     * Read-only.   What user passed to set_next_window_size_constraints(). Generally store an integer or float in here
     * (need reinterpret_cast<>).
     */
    user_data : rawptr,
    /** Read-only.   Window position, for reference. */
    pos : ImVec2,
    /** Read-only.   Current window size. */
    current_size : ImVec2,
    /** Read-write.  Desired size, based on user's mouse position. Write to this field to restrain resizing. */
    desired_size : ImVec2,
    /**
     * Read-only.   Axes driving the resizing request. 0=unspecified, 1=X axis only, 2=Y axis only, 3=both axises. Does
     * not restrict which output dimensions may change.
     */
    resize_axis_mask : i32,
}

/*
 * [ALPHA] Rarely used / very advanced uses only. Use with set_next_window_class() and dock_space() functions.
 * Important: the content of this class is still highly WIP and likely to change and be refactored
 * before we stabilize Docking features. Please be mindful if using this.
 * Provide hints:
 * - To the platform backend via altered viewport flags (enable/disable OS decoration, OS task bar icons, etc.)
 * - To the platform backend for OS level parent/child relationships of viewport (otherwise: default is configured via
 *   io.config_viewports_no_default_parent)
 * - To the docking system for various options and filtering.
 */
ImGuiWindowClass :: struct {
    /** User data. 0 = Default class (unclassed). Windows of different classes cannot be docked with each other. */
    class_id : ImGuiID,
    /**
     * Hint for the platform backend. -1: use default. 0: request platform backend to not parent the platform. != 0:
     * request platform backend to create a parent<>child relationship between the platform windows. Not conforming
     * backends are free to e.g. parent every viewport to the main viewport or not.
     */
    parent_viewport_id : ImGuiID = cast[ImGuiID](-1),
    /**
     * ID of parent window for shortcut focus route evaluation, e.g. shortcut() call from Parent Window will succeed
     * when this window is focused.
     */
    focus_route_parent_window_id : ImGuiID,
    /**
     * Viewport flags to set when a window of this class owns a viewport. This allows you to enforce OS decoration or
     * task bar icon, override the defaults on a per-window basis.
     */
    viewport_flags_override_set : ImGuiViewportFlags,
    /**
     * Viewport flags to clear when a window of this class owns a viewport. This allows you to enforce OS decoration or
     * task bar icon, override the defaults on a per-window basis.
     */
    viewport_flags_override_clear : ImGuiViewportFlags,
    /**
     * [EXPERIMENTAL] TabItem flags to set when a window of this class gets submitted into a dock node tab bar. May use
     * with ImGuiTabItemFlags_Leading or ImGuiTabItemFlags_Trailing.
     */
    tab_item_flags_override_set : ImGuiTabItemFlags,
    /**
     * [EXPERIMENTAL] Dock node flags to set when a window of this class is hosted by a dock node (it doesn't have to be
     * selected!)
     */
    dock_node_flags_override_set : ImGuiDockNodeFlags,
    /**
     * Set to true to enforce single floating windows of this class always having their own docking node (equivalent of
     * setting the global io.config_docking_always_tab_bar)
     */
    docking_always_tab_bar : bool,
    /**
     * Set to true to allow windows of this class to be docked/merged with an unclassed window. // FIXME-DOCK: Move to
     * DockNodeFlags override?
     */
    docking_allow_unclassed : bool = true,
    /** [EXPERIMENTAL] Pass opaque data for Platform backend to handle. */
    platform_icon_data : rawptr,
}

// Data payload for Drag and Drop operations: accept_drag_drop_payload(), get_drag_drop_payload()
ImGuiPayload :: struct {
    /** Data (copied and owned by dear imgui) */
    data : rawptr,
    /** Data size */
    data_size : i32,
    /** Source item id */
    source_id : ImGuiID,
    /** Source parent id (if available) */
    source_parent_id : ImGuiID,
    /** Data timestamp */
    data_frame_count : i32 = -1,
    /** Data type tag (short user-supplied string, 32 characters max) */
    data_type : u8[32 + 1],
    /**
     * Set when accept_drag_drop_payload() was called and mouse has been hovering the target item (nb: handle
     * overlapping drag targets)
     */
    preview : bool,
    /** Set when accept_drag_drop_payload() was called and mouse button is released over the target item. */
    delivery : bool,
}

payload_clear :: fn(payload : ptr[mut ImGuiPayload]) {
    payload^ = ImGuiPayload.{}
}

/** Whether the payload has been set, and its type is type_, compared as upstream's strcmp to its zero. */
payload_is_data_type :: fn(payload : ptr[ImGuiPayload], type_ : string) -> bool {
    return payload.data_frame_count != -1 && type_ == text_before_zero(payload.data_type)
}

payload_is_preview :: fn(payload : ptr[ImGuiPayload]) -> bool {
    return payload.preview
}

payload_is_delivery :: fn(payload : ptr[ImGuiPayload]) -> bool {
    return payload.delivery
}

/**
 * A zero-terminated text in a buffer, as a string: the bytes before the first zero, or all of them with none. The
 * port's own.
 */
text_before_zero :: fn(bytes : u8[]) -> string {
    for i in 0..<bytes.count {
        if bytes[i] == 0 {
            return string_of_bytes(bytes[0..<i])
        }
    }
    return string_of_bytes(bytes)
}

/*
 * [SECTION] Helpers (ImGuiOnceUponAFrame, ImGuiTextFilter, ImGuiTextBuffer, ImGuiStorage, ImGuiListClipper, Math
 * Operators, ImColor)
 */

IM_UNICODE_CODEPOINT_INVALID :: 0xFFFD

IM_UNICODE_CODEPOINT_MAX :: 0x10FFFF

/*
 * Helper: Execute a block of code at maximum once a frame. Convenient if you want to quickly create a UI within
 * deep-nested code that runs multiple times every frame. Usage: static ImGuiOnceUponAFrame oaf; if (oaf)
 * text("This will be called only once per frame");
 */
ImGuiOnceUponAFrame :: struct {
    ref_frame : i32 = -1,
}

ImGuiTextFilter :: struct {
    /** User input buffer */
    input_buf : u8[256],
    /** [Internal] >= 0 count of leading exclude */
    count_exclude : i32,
    /** [Internal] Pre-parsed, trimmed, reordered items */
    items : ImGuiTextFilterItem[..],
}

// Upstream's ImGuiTextFilter() does more than set fields: make_text_filter.
/**
 * ImGuiTextFilter::ImGuiTextFilter: a filter, parsed from default_filter.
 *
 * @param default_filter The filter's text, as text_filter_build reads it; cut to 255 bytes, input_buf's room.
 */
make_text_filter :: fn(default_filter : string = "") -> ImGuiTextFilter {
    filter : ImGuiTextFilter
    if default_filter.count != 0 {
        im_strncpy(filter.input_buf, default_filter, filter.input_buf.count)
        text_filter_build(&filter)
    }
    return filter
}

/** Clear filter */
text_filter_clear :: fn(g : ptr[mut ImGuiContext], text_filter : ptr[mut ImGuiTextFilter]) {
    text_filter.input_buf[0] = 0
    text_filter_build(text_filter)
}

/** Useful if you need e.g. an alternative code-path when there are no filters */
text_filter_is_active :: fn(text_filter : ptr[ImGuiTextFilter]) -> bool {
    return text_filter.items.count != 0
}

/*
 * Helper: Growable text buffer for logging/accumulating text
 * (this could be called 'ImGuiTextBuilder' / 'ImGuiStringBuilder')
 */
ImGuiTextBuffer :: struct {
    buf : u8[..],
}

/**
 * ImGuiTextBuffer::begin: the text, without its zero terminator; "" before anything's appended. It's good until the
 * buffer next changes.
 */
text_buffer_begin :: fn(text_buffer : ptr[ImGuiTextBuffer]) -> string {
    count :: text_buffer.buf.count
    if count == 0 {
        return ""
    }
    return string_of_bytes(text_buffer.buf[0..<count - 1])
}

/**
 * ImGuiTextBuffer::end: Buf is zero-terminated, so end() will point on the zero-terminator. The empty rest of the text
 * at its end, as the port gives upstream's pointers (imgui_helpers_string.hsc).
 */
text_buffer_end :: fn(text_buffer : ptr[ImGuiTextBuffer]) -> string {
    text :: text_buffer_begin(text_buffer)
    return text[text.count..]
}

/** ImGuiTextBuffer::size: the text's bytes, not counting the zero terminator. */
text_buffer_size :: fn(text_buffer : ptr[ImGuiTextBuffer]) -> i32 {
    return if text_buffer.buf.count != 0 { cast[i32](text_buffer.buf.count - 1) } else { 0 }
}

text_buffer_empty :: fn(text_buffer : ptr[ImGuiTextBuffer]) -> bool {
    return text_buffer.buf.count <= 1
}

/** ImGuiTextBuffer::clear: no text, the memory freed, as ImVector's clear frees it. */
text_buffer_clear :: fn(g : ptr[mut ImGuiContext], text_buffer : ptr[mut ImGuiTextBuffer]) {
    array_free(&text_buffer.buf)
}

/**
 * Similar to resize(0) on ImVector: empty string but don't free buffer.
 *
 * @param size The text's new count, at least 0: a shorter text is cut, a longer one padded with zeros.
 */
text_buffer_resize :: fn(g : ptr[mut ImGuiContext], text_buffer : ptr[mut ImGuiTextBuffer], size : i32) {
    at :: cast[usize](max(size, 0))
    if text_buffer.buf.count > at {
        text_buffer.buf[at] = 0
    }
    old :: text_buffer.buf.count
    array_resize(&text_buffer.buf, if at != 0 { at + 1 } else { 0 })
    // Upstream's resize fills new bytes with 0
    for i in old..<text_buffer.buf.count {
        text_buffer.buf[i] = 0
    }
}

/** ImGuiTextBuffer::reserve: room for capacity bytes, the zero terminator among them, without changing the text. */
text_buffer_reserve :: fn(g : ptr[mut ImGuiContext], text_buffer : ptr[mut ImGuiTextBuffer], capacity : i32) {
    array_reserve(&text_buffer.buf, cast[usize](max(capacity, 0)))
}

/** ImGuiTextBuffer::c_str: the text, as text_buffer_begin; a string needs no terminator. */
text_buffer_c_str :: fn(text_buffer : ptr[ImGuiTextBuffer]) -> string {
    return text_buffer_begin(text_buffer)
}

// [Internal] Key+Value for ImGuiStorage
ImGuiStoragePair :: struct {
    key : ImGuiID,
    using union_ : ImGuiStoragePairUnion,
}

/** ImGuiStoragePairUnion: the members of ImGuiStoragePair's anonymous union, upstream's. */
ImGuiStoragePairUnion :: struct #union {
    val_i : i32,
    val_f : f32,
    val_p : rawptr,
}

/*
 * Helper: Key->Value storage
 * Typically you don't have to worry about this since a storage is held within each Window.
 * We use it to e.g. store collapse state for a tree (Int 0/1)
 * This is optimized for efficient lookup (dichotomy into a contiguous buffer) and rare insertion (typically tied to
 * user interactions aka max once a frame) You can use it as custom user storage for temporary values. Declare your own
 * storage if, for example:
 * - You want to manipulate the open/close state of a particular sub-tree in your interface (tree node uses Int 0/1 to
 *   store their state).
 * - You want to store custom debug data easily without adding or editing structures in your code (probably not
 *   efficient, but convenient)
 * Types are NOT stored, so it is up to you to make sure your Key don't collide with different types.
 */
ImGuiStorage :: struct {
    data : ImGuiStoragePair[..],
}

/*
 * - Get***() functions find pair, never add/allocate. Pairs are sorted so a query is O(log N)
 * - Set***() functions find pair, insertion on demand if missing.
 * - Sorted insertion is costly, paid once. A typical frame shouldn't need to insert any new pair.
 */
storage_clear :: fn(g : ptr[mut ImGuiContext], storage : ptr[mut ImGuiStorage]) {
    array_free(&storage.data)
}

ImSmallStack_ :: struct[T, Capacity : i32, SZ_T] {
    /** FIXME: should evolve into using heap, e.g union {} with T* HeapData + add SZ_T Capacity. */
    local_data : T[Capacity],
    size : SZ_T,
}

/** ImSmallStack_::clear: empty it. */
small_stack_clear :: fn[T, Capacity : i32, SZ_T](small_stack : ptr[mut ImSmallStack_[T, Capacity, SZ_T]]) {
    small_stack.size = 0
}

/** ImSmallStack_::back: the value pushed last; it mustn't be empty. */
small_stack_back :: fn[T, Capacity : i32, SZ_T](small_stack : ptr[ImSmallStack_[T, Capacity, SZ_T]]) -> T {
    size :: cast[usize](small_stack.size)
    assert(size > 0 && size <= cast[usize](Capacity), "back of an empty ImSmallStack_")
    return small_stack.local_data[size - 1]
}

/** ImSmallStack_::push_back: push a value; it mustn't be full. */
small_stack_push_back :: fn[T, Capacity : i32, SZ_T](small_stack : ptr[mut ImSmallStack_[T, Capacity, SZ_T]], v : T) {
    size :: cast[usize](small_stack.size)
    assert(size < cast[usize](Capacity), "push_back on a full ImSmallStack_")
    small_stack.local_data[size] = v
    small_stack.size += 1
}

/** ImSmallStack_::pop_back: drop the value pushed last; it mustn't be empty. */
small_stack_pop_back :: fn[T, Capacity : i32, SZ_T](small_stack : ptr[mut ImSmallStack_[T, Capacity, SZ_T]]) {
    assert(small_stack.size > 0, "pop_back of an empty ImSmallStack_")
    small_stack.size -= 1
}

/** ImSmallStack_::capacity: how many it holds at most. */
small_stack_capacity :: fn[T, Capacity : i32, SZ_T](small_stack : ptr[ImSmallStack_[T, Capacity, SZ_T]]) -> i32 {
    return Capacity
}

/*
 * Flags for ImGuiListClipper (currently not fully exposed in function calls: a future refactor will likely add this to
 * list_clipper_begin function equivalent)
 */
ImGuiListClipperFlags_None : ImGuiListClipperFlags : 0
/** [Internal] Disabled modifying table row counters. Avoid assumption that 1 clipper item == 1 table row. */
ImGuiListClipperFlags_NoSetTableRowCounters : ImGuiListClipperFlags : 1 << 0

/*
 * Helper: Manually clip large list of items.
 * If you have lots of evenly spaced items and you have random access to the list, you can perform coarse
 * clipping based on visibility to only submit items that are in view.
 * The clipper calculates the range of visible items and advances the cursor to compensate for the non-visible items we
 * have skipped. (Dear ImGui already clips items based on their bounds but: it needs to first lay out the item to do so,
 * and generally fetching/submitting your own data incurs additional cost. Coarse clipping using ImGuiListClipper allows
 * you to easily scale using lists with tens of thousands of items without a problem)
 * Usage:
 * ImGuiListClipper clipper;
 * clipper.Begin(1000);         // We have 1000 elements, evenly spaced.
 * while (clipper.Step())
 * for (int i = clipper.display_start; i < clipper.display_end; i++)
 * text("line number %d", i);
 * Generally what happens is:
 * - Clipper lets you process the first element (DisplayStart = 0, DisplayEnd = 1) regardless of it being visible or
 *   not.
 * - User code submits that one element.
 * - Clipper can measure the height of the first element
 * - Clipper calculates the actual range of elements to display based on the current clipping rectangle and positions
 *   the cursor before the first visible element.
 * - User code submits visible elements.
 * - The clipper also handles various subtleties related to keyboard/gamepad navigation, wrapping etc.
 */
ImGuiListClipper :: struct {
    /** First item to display, updated by each call to Step() */
    display_start : i32,
    /** End of items to display (exclusive) */
    display_end : i32,
    /** Helper storage for user convenience/code. Optional, and otherwise unused if you don't use it. */
    user_index : i32,
    /** [Internal] Number of items */
    items_count : i32,
    /** [Internal] Height of item after a first step and item submission can calculate it */
    items_height : f32,
    /** [Internal] Flags, currently not yet well exposed. */
    flags : ImGuiListClipperFlags,
    /** [Internal] Cursor position at the time of begin() or after table frozen rows are all processed */
    start_pos_y : f64,
    /** [Internal] Account for frozen rows in a table and initial loss of precision in very large windows. */
    start_seek_offset_y : f64,
    /** [Internal] Parent UI context */
    ctx : ptr[mut ImGuiContext]?,
    /** [Internal] Internal data */
    temp_data : mut rawptr,
}

/*
 * Call IncludeItemByIndex() or IncludeItemsByIndex() *BEFORE* first call to Step() if you need a range of items to not
 * be clipped, regardless of their visibility. (Due to alignment / padding of certain items it is possible that an extra
 * item may be included on either end of the display range).
 */
list_clipper_include_item_by_index :: fn(list_clipper : ptr[mut ImGuiListClipper], item_index : i32) {
    list_clipper_include_items_by_index(list_clipper, item_index, item_index + 1)
}

IM_COL32_G_SHIFT :: 8

IM_COL32_A_SHIFT :: 24

IM_COL32_A_MASK :: 0xFF000000

IM_COL32_R_SHIFT :: 0

IM_COL32_B_SHIFT :: 16

IM_COL32_WHITE :: im_col32(255, 255, 255, 255)

IM_COL32_BLACK :: im_col32(0, 0, 0, 255)

IM_COL32_BLACK_TRANS :: im_col32(0, 0, 0, 0)

/*
 * Helper: ImColor() implicitly converts colors to either ImU32 (packed 4x1 byte) or ImVec4 (4x1 float)
 * Prefer using im_col32() macros if you want a guaranteed compile-time ImU32 for usage with ImDrawList API.
 * **Avoid storing ImColor! Store either u32 of ImVec4. This is not a full-featured color class. MAY OBSOLETE.
 * **None of the ImGui API are using ImColor directly but you can use it as a convenience to pass colors in either ImU32
 * or ImVec4 formats. Explicitly cast to ImU32 or ImVec4 if needed.
 */
ImColor :: struct {
    value : ImVec4,
}

// FIXME-OBSOLETE: May need to obsolete/cleanup those helpers.
color_set_hsv :: fn(color : ptr[mut ImColor], h : f32, s : f32, v : f32, a : f32 = 1.0) {
    color_convert_hsv_to_rgb(h, s, v, &color.value[0], &color.value[1], &color.value[2])
    color.value[3] = a
}

color_hsv :: fn(h : f32, s : f32, v : f32, a : f32 = 1.0) -> ImColor {
    r, g, b : f32
    color_convert_hsv_to_rgb(h, s, v, &r, &g, &b)
    return ImColor.{value = f32.[r, g, b, a]}
}

/*
 * [SECTION] Multi-Select API flags and structures (ImGuiMultiSelectFlags, ImGuiSelectionRequestType,
 * ImGuiSelectionRequest, ImGuiMultiSelectIO, ImGuiSelectionBasicStorage)
 */

// Flags for begin_multi_select()
ImGuiMultiSelectFlags_None : ImGuiMultiSelectFlags : 0
/**
 * Disable selecting more than one item. This is available to allow single-selection code to share same code/logic if
 * desired. It essentially disables the main purpose of begin_multi_select() tho!
 */
ImGuiMultiSelectFlags_SingleSelect : ImGuiMultiSelectFlags : 1 << 0
/** Disable Ctrl+A shortcut to select all. */
ImGuiMultiSelectFlags_NoSelectAll : ImGuiMultiSelectFlags : 1 << 1
/**
 * Disable Shift+selection mouse/keyboard support (useful for unordered 2D selection). With BoxSelect is also ensure
 * contiguous SetRange requests are not combined into one. This allows not handling interpolation in SetRange requests.
 */
ImGuiMultiSelectFlags_NoRangeSelect : ImGuiMultiSelectFlags : 1 << 2
/** Disable selecting items when navigating (useful for e.g. supporting range-select in a list of checkboxes). */
ImGuiMultiSelectFlags_NoAutoSelect : ImGuiMultiSelectFlags : 1 << 3
/**
 * Disable clearing selection when navigating or selecting another one (generally used with
 * ImGuiMultiSelectFlags_NoAutoSelect. useful for e.g. supporting range-select in a list of checkboxes).
 */
ImGuiMultiSelectFlags_NoAutoClear : ImGuiMultiSelectFlags : 1 << 4
/** Disable clearing selection when clicking/selecting an already selected item. */
ImGuiMultiSelectFlags_NoAutoClearOnReselect : ImGuiMultiSelectFlags : 1 << 5
/**
 * Enable box-selection with same width and same x pos items (e.g. full row selectable()). Box-selection works better
 * with little bit of spacing between items hit-box in order to be able to aim at empty space.
 */
ImGuiMultiSelectFlags_BoxSelect1d : ImGuiMultiSelectFlags : 1 << 6
/**
 * Enable box-selection with varying width or varying x pos items support (e.g. different width labels, or 2D
 * layout/grid). This is slower: alters clipping logic so that e.g. horizontal movements will update selection of
 * normally clipped items.
 */
ImGuiMultiSelectFlags_BoxSelect2d : ImGuiMultiSelectFlags : 1 << 7
/** Disable scrolling when box-selecting and moving mouse near edges of scope. */
ImGuiMultiSelectFlags_BoxSelectNoScroll : ImGuiMultiSelectFlags : 1 << 8
/** Clear selection when pressing Escape while scope is focused. */
ImGuiMultiSelectFlags_ClearOnEscape : ImGuiMultiSelectFlags : 1 << 9
/** Clear selection when clicking on empty location within scope. */
ImGuiMultiSelectFlags_ClearOnClickVoid : ImGuiMultiSelectFlags : 1 << 10
/**
 * Scope for _BoxSelect and _ClearOnClickVoid is whole window (Default). Use if begin_multi_select() covers a whole
 * window or used a single time in same window.
 */
ImGuiMultiSelectFlags_ScopeWindow : ImGuiMultiSelectFlags : 1 << 11
/**
 * Scope for _BoxSelect and _ClearOnClickVoid is rectangle encompassing begin_multi_select()/end_multi_select(). Use if
 * begin_multi_select() is called multiple times in same window.
 */
ImGuiMultiSelectFlags_ScopeRect : ImGuiMultiSelectFlags : 1 << 12
/**
 * Apply selection on mouse down when clicking on unselected item, on mouse up when clicking on selected item. (Default)
 */
ImGuiMultiSelectFlags_SelectOnAuto : ImGuiMultiSelectFlags : 1 << 13
/**
 * Apply selection on mouse down when clicking on any items. Prevents Drag and Drop from being used on
 * multiple-selection, but allows e.g. BoxSelect to always reselect even when clicking inside an existing selection.
 * (Excel style behavior)
 */
ImGuiMultiSelectFlags_SelectOnClickAlways : ImGuiMultiSelectFlags : 1 << 14
/**
 * Apply selection on mouse release when clicking an unselected item. Allow dragging an unselected item without altering
 * selection.
 */
ImGuiMultiSelectFlags_SelectOnClickRelease : ImGuiMultiSelectFlags : 1 << 15
/**
 * [Temporary] Enable navigation wrapping on X axis. Provided as a convenience because we don't have a design for the
 * general Nav API for this yet. When the more general feature be public we may obsolete this flag in favor of new one.
 */
ImGuiMultiSelectFlags_NavWrapX : ImGuiMultiSelectFlags : 1 << 16
/** Disable default right-click processing, which selects item on mouse down, and is designed for context-menus. */
ImGuiMultiSelectFlags_NoSelectOnRightClick : ImGuiMultiSelectFlags : 1 << 17
ImGuiMultiSelectFlags_SelectOnMask_ : ImGuiMultiSelectFlags : ImGuiMultiSelectFlags_SelectOnAuto
    | ImGuiMultiSelectFlags_SelectOnClickAlways
    | ImGuiMultiSelectFlags_SelectOnClickRelease
/** [Internal] */
ImGuiMultiSelectFlags_CheckboxMode_ : ImGuiMultiSelectFlags : 1 << 20

/*
 * Main IO structure returned by begin_multi_select()/end_multi_select().
 * This mainly contains a list of selection requests.
 * - Use 'Demo->Tools->Debug Log->Selection' to see requests as they happen.
 * - Some fields are only useful if your list is dynamic and allows deletion (getting post-deletion focus/state right is
 *   shown in the demo)
 * - Below: who reads/writes each fields? 'r'=read, 'w'=write, 'ms'=multi-select code, 'app'=application/user code.
 */
ImGuiMultiSelectIO :: struct {
    /** ms:w, app:r     /  ms:w  app:r   // Requests to apply to your selection data. */
    requests : ImGuiSelectionRequest[..],
    /**
     * ms:w  app:r     /                // (If using clipper) Begin: Source item (often the first selected item) must
     * never be clipped: use clipper.IncludeItemByIndex() to ensure it is submitted.
     */
    range_src_item : ImGuiSelectionUserData,
    /**
     * ms:w, app:r     /                // (If using deletion) Last known set_next_item_selection_user_data() value for
     * NavId (if part of submitted items).
     */
    nav_id_item : ImGuiSelectionUserData,
    /**
     * ms:w, app:r     /        app:r   // (If using deletion) Last known selection state for NavId (if part of
     * submitted items).
     */
    nav_id_selected : bool,
    /**
     * app:w     /  ms:r          // (If using deletion) Set before end_multi_select() to reset ResetSrcItem (e.g. if
     * deleted selection).
     */
    range_src_reset : bool,
    /**
     * ms:w, app:r     /        app:r   // 'int items_count' parameter to begin_multi_select() is copied here for
     * convenience, allowing simpler calls to your ApplyRequests handler. Not used internally.
     */
    items_count : i32,
}

// Selection request type
ImGuiSelectionRequestType :: enum #backed_by(u32) {
    None,
    /**
     * Request app to clear selection (if Selected==false) or select all items (if Selected==true). We cannot set
     * RangeFirstItem/RangeLastItem as its contents is entirely up to user (not necessarily an index)
     */
    SetAll,
    /**
     * Request app to select/unselect [RangeFirstItem..RangeLastItem] items (inclusive) based on value of Selected. Only
     * end_multi_select() request this, app code can read after begin_multi_select() and it will always be false.
     */
    SetRange,
}

// Selection request item
ImGuiSelectionRequest :: struct {
    /**
     * ms:w, app:r     /  ms:w, app:r   // Request type. You'll most often receive 1 Clear + 1 SetRange with a
     * single-item range.
     */
    type_ : ImGuiSelectionRequestType,
    /** ms:w, app:r     /  ms:w, app:r   // Parameter for SetAll/SetRange requests (true = select, false = unselect) */
    selected : bool,
    /**
     * /  ms:w  app:r   // Parameter for SetRange request: +1 when range_first_item comes before range_last_item, -1
     * otherwise. Useful if you want to preserve selection order on a backward Shift+Click.
     */
    range_direction : i8,
    /**
     * /  ms:w, app:r   // Parameter for SetRange request (this is generally == RangeSrcItem when shift selecting from
     * top to bottom).
     */
    range_first_item : ImGuiSelectionUserData,
    /**
     * /  ms:w, app:r   // Parameter for SetRange request (this is generally == RangeSrcItem when shift selecting from
     * bottom to top). Inclusive!
     */
    range_last_item : ImGuiSelectionUserData,
}

/*
 * Optional helper to store multi-selection state + apply multi-selection requests.
 * - Used by our demos and provided as a convenience to easily implement basic multi-selection.
 * - Iterate selection with 'void* it = NULL; ImGuiID id; while (selection.GetNextSelectedItem(&it, &id)) { ... }'
 * Or you can check 'if (Contains(id)) { ... }' for each possible object if their number is not too high to iterate.
 * - USING THIS IS NOT MANDATORY. This is only a helper and not a required API.
 * To store a multi-selection, in your application you could:
 * - Use this helper as a convenience. We use our simple key->value ImGuiStorage as a std::set<ImGuiID> replacement.
 * - Use your own external storage: e.g. std::set<MyObjectId>, std::vector<MyObjectId>, interval trees, intrusively
 *   stored selection etc.
 * In ImGuiSelectionBasicStorage we:
 * - always use indices in the multi-selection API (passed to set_next_item_selection_user_data(), retrieved in
 *   ImGuiMultiSelectIO)
 * - use the AdapterIndexToStorageId() indirection layer to abstract how persistent selection data is derived from an
 *   index.
 * - use decently optimized logic to allow queries and insertion of very large selection sets.
 * - do not preserve selection order.
 * Many combinations are possible depending on how you prefer to store your items and how you prefer to store your
 * selection. Large applications are likely to eventually want to get rid of this indirection layer and do their own
 * thing.
 * See https://github.com/ocornut/imgui/wiki/Multi-Select for details and pseudo-code using this helper.
 */
ImGuiSelectionBasicStorage :: struct {
    /** Number of selected items, maintained by this helper. */
    size : i32,
    /**
     * = false  // GetNextSelectedItem() will return ordered selection (currently implemented by two additional sorts of
     * selection. Could be improved)
     */
    preserve_order : bool,
    /** = NULL   // User data for use by adapter function        // e.g. selection.user_data = (void*)my_items; */
    user_data : rawptr,
    /**
     * e.g. selection.adapter_index_to_storage_id = [](ImGuiSelectionBasicStorage* self, int idx) { return
     * ((MyItems**)self.user_data)[idx]->ID; };
     */
    adapter_index_to_storage_id : fn(
        self : ptr[mut ImGuiSelectionBasicStorage],
        idx : i32
    ) -> ImGuiID = selection_basic_storage_default_adapter,
    /** [Internal] Increasing counter to store selection order */
    selection_order : i32 = 1,
    /**
     * [Internal] Selection set. Think of this as similar to e.g. std::set<ImGuiID>. Prefer not accessing directly:
     * iterate with GetNextSelectedItem().
     */
    storage : ImGuiStorage,
}

/**
 * The adapter ImGuiSelectionBasicStorage() sets, upstream's lambda: an item's ID is its index.
 *
 * - self: unused.
 * - idx: the item's index; 0 or more.
 * - Returns: idx as an ImGuiID.
 */
selection_basic_storage_default_adapter :: fn(self : ptr[mut ImGuiSelectionBasicStorage], idx : i32) -> ImGuiID {
    return cast[ImGuiID](idx)
}

/** Convert index to item id based on provided adapter. */
selection_basic_storage_get_storage_id_from_index :: fn(
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    idx : i32
) -> ImGuiID {
    return selection_basic_storage.adapter_index_to_storage_id(selection_basic_storage, idx)
}

/*
 * Optional helper to apply multi-selection requests to existing randomly accessible storage.
 * Convenient if you want to quickly wire multi-select API on e.g. an array of bool or items storing their own selection
 * state.
 */
ImGuiSelectionExternalStorage :: struct #scoped {
    /**
     * User data for use by adapter function                                // e.g. selection.user_data =
     * (void*)my_items;
     */
    user_data : rawptr,
    /**
     * e.g. adapter_set_item_selected = [](ImGuiSelectionExternalStorage* self, int idx, bool selected) {
     * ((MyItems**)self.user_data)[idx]->Selected = selected; }
     */
    adapter_set_item_selected : (fn(self : ptr[mut ImGuiSelectionExternalStorage], idx : i32, selected : bool))?,
}

/*
 * [SECTION] Drawing API (ImDrawCmd, ImDrawIdx, ImDrawVert, ImDrawChannel, ImDrawListSplitter, ImDrawFlags, ImDrawList,
 * ImDrawData)
 */

/** Default: 16-bit (for maximum compatibility with renderer backends) */
ImDrawIdx :: alias u16

ImDrawCallback :: alias fn(parent_list : ptr[ImDrawList], cmd : ptr[ImDrawCmd])

/*
 * Typically, 1 command = 1 GPU draw call (unless command is a callback)
 * - VtxOffset: When 'io.backend_flags & ImGuiBackendFlags_RendererHasVtxOffset' is enabled,
 * this fields allow us to render meshes larger than 64K vertices while keeping 16-bit indices.
 * Backends made for <1.71. will typically ignore the VtxOffset fields.
 * - The ClipRect/TexRef/VtxOffset fields must be contiguous as we memcmp() them together (this is asserted for).
 */
ImDrawCmd :: struct {
    /**
     * 4*4  // Clipping rectangle (x1, y1, x2, y2). Subtract ImDrawData->DisplayPos to get clipping rectangle in
     * "viewport" coordinates
     */
    clip_rect : ImVec4,
    /**
     * 16   // Reference to a font/texture atlas (where backend called texture_data_set_tex_id()) or to a user-provided
     * texture ID (via e.g. ImGui::Image() calls). Both will lead to a ImTextureID value.
     */
    tex_ref : ImTextureRef,
    /**
     * 4    // Start offset in vertex buffer. ImGuiBackendFlags_RendererHasVtxOffset: always 0, otherwise may be >0 to
     * support meshes larger than 64K vertices with 16-bit indices.
     */
    vtx_offset : u32,
    /** 4    // Start offset in index buffer. */
    idx_offset : u32,
    /**
     * 4    // Number of indices (multiple of 3) to be rendered as triangles. Vertices are stored in the callee
     * ImDrawList's vtx_buffer[] array, indices in idx_buffer[].
     */
    elem_count : u32,
    /**
     * 4-8  // If != NULL, call the function instead of rendering the vertices. clip_rect and texture_id will be set
     * normally.
     */
    user_callback : ImDrawCallback?,
    /**
     * 4-8  // Callback user data (when user_callback != NULL). If called AddCallback() with size == 0, this is a copy
     * of the AddCallback() argument. If called AddCallback() with size > 0, this is pointing to a buffer where data is
     * stored.
     */
    user_callback_data : rawptr,
    /** 4 // Size of callback user data when using storage, otherwise 0. */
    user_callback_data_size : i32,
    /** 4 // [Internal] Offset of callback user data when using storage, otherwise -1. */
    user_callback_data_offset : i32,
}

ImDrawVert :: struct {
    pos : ImVec2,
    uv : ImVec2,
    col : u32,
}

// [Internal] For use by ImDrawList
ImDrawCmdHeader :: struct {
    clip_rect : ImVec4,
    tex_ref : ImTextureRef,
    vtx_offset : u32,
}

// [Internal] For use by ImDrawListSplitter
ImDrawChannel :: struct {
    cmd_buffer : ImDrawCmd[..],
    idx_buffer : ImDrawIdx[..],
}

/*
 * Split/Merge functions are used to split the draw list into different layers which can be drawn into out of order.
 * This is used by the Columns/Tables API, so items of each column can be batched together in a same draw call.
 */
ImDrawListSplitter :: struct {
    /** Current channel number (0) */
    current : i32,
    /** Number of active channels (1+) */
    count : i32,
    /** Draw channels (not resized down so _Count might be < Channels.Size) */
    channels : ImDrawChannel[..],
}

/**
 * Clear: back to one channel, the first current. Do not clear Channels[] so our allocations are reused next frame.
 *
 * @param draw_list_splitter The splitter; its channels' buffers are kept for reuse.
 */
draw_list_splitter_clear :: fn(draw_list_splitter : ptr[mut ImDrawListSplitter]) {
    draw_list_splitter.current = 0
    draw_list_splitter.count = 1
}

// Flags for ImDrawList functions
ImDrawFlags_None : ImDrawFlags : 0
/** OK   --    // Round top-left corner only (when 'rounding > 0.0f', we default to all corners). */
ImDrawFlags_RoundTopLeft : ImDrawFlags : 1 << 4
/** OK   --    // Round top-right corner only (when 'rounding > 0.0f', we default to all corners). */
ImDrawFlags_RoundTopRight : ImDrawFlags : 1 << 5
/** OK   --    // Round bottom-left corner only (when 'rounding > 0.0f', we default to all corners). */
ImDrawFlags_RoundBottomLeft : ImDrawFlags : 1 << 6
/** OK   --    // Round bottom-right corner only (when 'rounding > 0.0f', we default to all corners). */
ImDrawFlags_RoundBottomRight : ImDrawFlags : 1 << 7
/** OK   --    // Disable rounding even when 'rounding > 0.0f'. This value is NOT zero, it is NOT an implicit flag! */
ImDrawFlags_RoundNone : ImDrawFlags : 1 << 8
/** (Default!!) */
ImDrawFlags_RoundAll    : ImDrawFlags : ImDrawFlags_RoundTopLeft
    | ImDrawFlags_RoundTopRight
    | ImDrawFlags_RoundBottomLeft
    | ImDrawFlags_RoundBottomRight
ImDrawFlags_RoundTop    : ImDrawFlags : ImDrawFlags_RoundTopLeft | ImDrawFlags_RoundTopRight
ImDrawFlags_RoundBottom : ImDrawFlags : ImDrawFlags_RoundBottomLeft | ImDrawFlags_RoundBottomRight
ImDrawFlags_RoundLeft   : ImDrawFlags : ImDrawFlags_RoundBottomLeft | ImDrawFlags_RoundTopLeft
ImDrawFlags_RoundRight  : ImDrawFlags : ImDrawFlags_RoundBottomRight | ImDrawFlags_RoundTopRight
/** OK   --     // PathStroke(), AddPolyline(): specify that shape should be closed. */
ImDrawFlags_Closed : ImDrawFlags : 1 << 9
/**
 * OK   --     // PathStroke(), AddPolyline(): use miter joins/corners only. This assumes that the input polyline does
 * not have corners sharper than 90 degrees. Slightly faster.
 */
ImDrawFlags_JoinMiter : ImDrawFlags : 1 << 10
/** OK   --     // PathStroke(), AddPolyline(): use square cap line ends. */
ImDrawFlags_CapSquare : ImDrawFlags : 1 << 11
/** OK*  OK(1)  // Enable anti-aliasing for Filled shapes. */
ImDrawFlags_AAFill : ImDrawFlags : 1 << 12
/** OK*  OK(1)  // Enable anti-aliasing for Strokes (lines, borders). */
ImDrawFlags_AALines : ImDrawFlags : 1 << 13
/**
 * OK   OK(0)  // Enable anti-aliasing for Strokes Ends. Requires AALines to also be enabled. Useful on thick strokes or
 * for precise continuity of multiple lines. A little more costly.
 */
ImDrawFlags_AALineEnds : ImDrawFlags : 1 << 14
/**
 * OK   --     // Draw stroke inside of the shape outline (default for closed shapes and AddLineH, AddLineV functions)
 */
ImDrawFlags_StrokeInside : ImDrawFlags : 1 << 17
/** OK   --     // Draw stroke at the center of the shape outline (default for paths, bezier, and AddLine functions) */
ImDrawFlags_StrokeCenter : ImDrawFlags : 2 << 17
/**
 * OK   --     // Draw stroke at the center of the shape outline, so that half thickness rounded down will be outside,
 * and the rest inside the shape outline. Useful for axis-aligned shapes: AddLineH, AddLineV, AddRect. Does not animate
 * well!
 */
ImDrawFlags_StrokeCenterBiased : ImDrawFlags : 3 << 17
/** OK   --     // Draw stroke outside of the shape outline */
ImDrawFlags_StrokeOutside : ImDrawFlags : 4 << 17
/** OK   OK(0)  // Use legacy positioning + enable JoinMiter + disable AALineEnds. Must be all bits set. */
ImDrawFlags_StrokeLegacy : ImDrawFlags : 7 << 17
/** OK   OK(0)  // Disable automatically snapping AddText() calls to pixel boundaries. */
ImDrawFlags_TextNoPixelSnap : ImDrawFlags : 1 << 20
/**
 * --   OK(1)  // Enable using textures instead of strokes to draw rounded corners/circles where possible (faster). Used
 * by default unless 'ImFontAtlasFlags_NoBakedRoundCorners' is enabled in the font atlas.
 */
ImDrawFlags_UseTexForRoundCorners : ImDrawFlags : 1 << 21
/**
 * --   OK(1)  // Can emit 'VtxOffset > 0' to allow large meshes with 16-bit ImDrawIdx. Used by default when
 * 'ImGuiBackendFlags_RendererHasVtxOffset' is enabled by the backend.
 */
ImDrawFlags_UseVtxOffset : ImDrawFlags : 1 << 22
/** --   OK(1)  // [Internal] */
ImDrawFlags_AllowTexForRoundCorners_ : ImDrawFlags : 1 << 23
/** [Internal] */
ImDrawFlags_RoundMask_ : ImDrawFlags : ImDrawFlags_RoundAll | ImDrawFlags_RoundNone
/** [Internal] Values allowed in PushDrawFlag() scope. */
ImDrawFlags_AllowInPushScope_ : ImDrawFlags : ImDrawFlags_AAFill
    | ImDrawFlags_AALines
    | ImDrawFlags_AALineEnds
    | ImDrawFlags_StrokeLegacy
    | ImDrawFlags_TextNoPixelSnap
    | ImDrawFlags_UseTexForRoundCorners
    | ImDrawFlags_UseVtxOffset
    | ImDrawFlags_RoundMask_
ImDrawFlags_AllowInFrameScope_ : ImDrawFlags : ImDrawFlags_AllowInPushScope_ | ImDrawFlags_AllowTexForRoundCorners_
/** [Internal] */
ImDrawFlags_StrokeMask_ : ImDrawFlags : 0x07 << 17
/** [Internal] == 0x8000000F. Reserved to detect misuses. */
ImDrawFlags_InvalidMask_ : ImDrawFlags : ~0x7FFFFFF0

/*
 * Draw command list
 * This is the low-level list of polygons that ImGui:: functions are filling. At the end of the frame,
 * all command lists are passed to your ImGuiIO::RenderDrawListFn function for rendering.
 * Each dear imgui window contains its own ImDrawList. You can use get_window_draw_list() to
 * access the current window draw list and draw custom primitives.
 * You can interleave normal ImGui:: calls with adding primitives to the current draw list.
 * In single viewport mode, top-left is == get_main_viewport().pos (generally 0,0), bottom-right is ==
 * get_main_viewport().pos+Size (generally io.display_size). You are totally free to apply whatever transformation
 * matrix you want to the data (depending on the use of the transformation you may want to apply it to ClipRect as
 * well!) Important: Primitives are always added to the list and not culled (culling is done at higher-level by ImGui::
 * functions), if you use this API a lot consider coarse culling your drawn objects.
 */
ImDrawList :: struct {
    /** Draw commands. Typically 1 command = 1 GPU draw call, unless the command is a callback. */
    cmd_buffer : ImDrawCmd[..],
    /** Index buffer. Each command consume ImDrawCmd.elem_count of those */
    idx_buffer : ImDrawIdx[..],
    /** Vertex buffer. */
    vtx_buffer : ImDrawVert[..],
    /**
     * Current flags for drawing primitives.  Alter with PushDrawFlag()/PopDrawFlags() to adjust defaults to a given
     * scope.
     */
    flags : ImDrawFlags,
    /** [Internal] generally == vtx_buffer.Size unless we are past 64K vertices, in which case this gets reset to 0. */
    vtx_current_idx : u32,
    /**
     * Pointer to shared draw data (you can use get_draw_list_shared_data() to get the one from current ImGui
     * context)
     */
    data : ptr[mut ImDrawListSharedData]?,
    /**
     * [Internal] point within vtx_buffer.Data after each add command (to avoid using the ImVector<> operators too much)
     *
     * Upstream's is a ImDrawVert* into vtx_buffer; Hemera has no pointer arithmetic, and a pointer walked past what
     * PrimReserve() reserved couldn't be bounds checked, so it's the index of the next vertex to write.
     */
    vtx_write_ptr : usize,
    /**
     * [Internal] point within idx_buffer.Data after each add command (to avoid using the ImVector<> operators too much)
     *
     * Upstream's is a ImDrawIdx* into idx_buffer; an index here, as vtx_write_ptr is.
     */
    idx_write_ptr : usize,
    /** [Internal] current path building */
    path : ImVec2[..],
    /** [Internal] template of active commands. Fields should match those of cmd_buffer.back(). */
    cmd_header : ImDrawCmdHeader,
    /** [Internal] for channels api (note: prefer using your own persistent instance of ImDrawListSplitter!) */
    splitter : ImDrawListSplitter,
    /** [Internal] */
    clip_rect_stack : ImVec4[..],
    /** [Internal] */
    texture_stack : ImTextureRef[..],
    /** [Internal] */
    callbacks_data_buf : u8[..],
    /** [Internal] */
    draw_flags_stack : ImSmallStack_[ImDrawFlags, 3, u16],
    /**
     * [Internal] anti-alias fringe is scaled by this value, this helps to keep things sharp while zooming at vertex
     * buffer content
     */
    fringe_scale : f32,
    /** [internal] 1.0 / fringe_scale // FIXME: Consider renaming to pixel_density. */
    inv_fringe_scale : f32,
    /** [Internal] true if 1/fringe_scale is a whole number, used to select fast path for rendering */
    fringe_scale_is_integer : bool,
    /** Pointer to owner window's name for debugging */
    owner_name : string,
}

/** GetClipRectMin: the top left of the clip rectangle pushed last; one has to be pushed. */
draw_list_get_clip_rect_min :: fn(draw_list : ptr[ImDrawList]) -> ImVec2 {
    cr :: runtime.peek(draw_list.clip_rect_stack)
    return f32.[cr.x, cr.y]
}

/** GetClipRectMax: the bottom right of the clip rectangle pushed last; one has to be pushed. */
draw_list_get_clip_rect_max :: fn(draw_list : ptr[ImDrawList]) -> ImVec2 {
    cr :: runtime.peek(draw_list.clip_rect_stack)
    return f32.[cr.z, cr.w]
}

/*
 * General polygon
 * - Only simple polygons are supported by filling functions (no self-intersections, no holes).
 * - Concave polygon fill is more expensive than convex one: it has O(N^2) complexity. Provided as a convenience for the
 *   user but not used by the main library.
 */
/**
 * AddPolyline: a stroke along points, centered on them by default.
 *
 * @param points The path, in pixels; fewer than 2 draw nothing.
 * @param col Its colour; with no alpha, nothing is drawn.
 * @param thickness In pixels.
 * @param flags ImDrawFlags_Closed to join the last point to the first, a stroke position, joins and caps.
 */
draw_list_add_polyline :: fn(
    draw_list : ptr[mut ImDrawList],
    points : ImVec2[],
    col : u32,
    thickness : f32,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    draw_list_add_polyline_internal(draw_list, points, col, thickness, flags, FLT_MAX)
}

/*
 * Stateful path API, add points then finish with PathFillConvex() or PathStroke()
 * - Important: filled shapes must always use clockwise winding order! The anti-aliasing fringe depends on it.
 *   Counter-clockwise shapes will have "inward" anti-aliasing.
 * so e.g. 'PathArcTo(center, radius, PI * -0.5f, PI)' is ok, whereas 'PathArcTo(center, radius, PI, PI * -0.5f)' won't
 * have correct anti-aliasing when followed by PathFillConvex().
 */
/** PathClear: empty the path, keeping its memory. */
draw_list_path_clear :: fn(draw_list : ptr[mut ImDrawList]) {
    array_reset(&draw_list.path)
}

/** PathLineTo: add a point to the path. */
draw_list_path_line_to :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2) {
    array_add(&draw_list.path, pos)
}

/** PathLineToMergeDuplicate: add a point to the path unless it's the same as the last. */
draw_list_path_line_to_merge_duplicate :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2) {
    count :: draw_list.path.count
    // Upstream compares the points' bytes with memcmp(); as numbers here, 0 and -0 are the same point, a NaN never is
    if count == 0 || draw_list.path[count - 1] != pos {
        array_add(&draw_list.path, pos)
    }
}

/** PathFillConvex: fill the path, clockwise and convex, then clear it. */
draw_list_path_fill_convex :: fn(draw_list : ptr[mut ImDrawList], col : u32, flags : ImDrawFlags = ImDrawFlags_None) {
    draw_list_add_convex_poly_filled(draw_list, draw_list.path, col, flags)
    array_reset(&draw_list.path)
}

/** PathFillConcave: fill the path, a simple polygon of any shape, then clear it. */
draw_list_path_fill_concave :: fn(draw_list : ptr[mut ImDrawList], col : u32) {
    draw_list_add_concave_poly_filled(draw_list, draw_list.path, col)
    array_reset(&draw_list.path)
}

/** PathStroke: stroke the path, then clear it. */
draw_list_path_stroke :: fn(
    draw_list : ptr[mut ImDrawList],
    col : u32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    draw_list_add_polyline_internal(draw_list, draw_list.path, col, thickness, flags, FLT_MAX)
    array_reset(&draw_list.path)
}

/*
 * Advanced: Channels
 * - Use to split render into layers. By switching channels to can render out-of-order (e.g. submit FG primitives before
 *   BG primitives)
 * - Use to minimize draw calls (e.g. if going back-and-forth between multiple clipping rectangles, prefer to append
 *   into separate channels then merge at the end)
 * - This API shouldn't have been in ImDrawList in the first place!
 * Prefer using your own persistent instance of ImDrawListSplitter as you can stack them.
 * Using the ImDrawList::ChannelsXXXX you cannot stack a split over another.
 */
/** ChannelsSplit: split into count channels, the list's own splitter's. */
draw_list_channels_split :: fn(draw_list : ptr[mut ImDrawList], count : i32) {
    draw_list_splitter_split(&draw_list.splitter, draw_list, count)
}

/** ChannelsMerge: put the channels back together, in order. */
draw_list_channels_merge :: fn(draw_list : ptr[mut ImDrawList]) {
    draw_list_splitter_merge(&draw_list.splitter, draw_list)
}

/** ChannelsSetCurrent: draw into channel n from now on. */
draw_list_channels_set_current :: fn(draw_list : ptr[mut ImDrawList], n : i32) {
    draw_list_splitter_set_current_channel(&draw_list.splitter, draw_list, n)
}

/** PrimWriteVtx: write a vertex where the last PrimReserve() left room. */
draw_list_prim_write_vtx :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2, uv : ImVec2, col : u32) {
    im_append_vtx(draw_list, pos.x, pos.y, uv, col)
}

/** PrimWriteIdx: write an index where the last PrimReserve() left room. */
draw_list_prim_write_idx :: fn(draw_list : ptr[mut ImDrawList], idx : ImDrawIdx) {
    at :: draw_list.idx_write_ptr
    // Bounds: PrimReserve reserved it, which its caller knows but this function can't be told
    if at < draw_list.idx_buffer.count {
        draw_list.idx_buffer[at] = idx
    }
    draw_list.idx_write_ptr = at + 1
}

/** PrimVtx: write vertex with unique index */
draw_list_prim_vtx :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2, uv : ImVec2, col : u32) {
    draw_list_prim_write_idx(draw_list, cast[ImDrawIdx](draw_list.vtx_current_idx))
    draw_list_prim_write_vtx(draw_list, pos, uv, col)
}

/*
 * All draw data to render a Dear ImGui frame
 * (NB: the style and the naming convention here is a little inconsistent, we currently preserve them for backward
 * compatibility purpose, as this is one of the oldest structure exposed by the library! Basically, ImDrawList ==
 * CmdList)
 */
ImDrawData :: struct {
    /** Only valid after render() is called and before the next new_frame() is called. */
    valid : bool,
    /** Frame counter of the emitter context. Mostly for debugging purpose. */
    frame_count : i32,
    /** For convenience, sum of all ImDrawList's IdxBuffer.Size */
    total_idx_count : i32,
    /** For convenience, sum of all ImDrawList's VtxBuffer.Size */
    total_vtx_count : i32,
    /** Array of ImDrawList* to render. The ImDrawLists are owned by ImGuiContext and only pointed to from here. */
    cmd_lists : ptr[mut ImDrawList][..],
    /**
     * Top-left position of the viewport to render (== top-left of the orthogonal projection matrix to use) (==
     * get_main_viewport().pos for the main viewport, == (0.0) in most single-viewport applications)
     */
    display_pos : ImVec2,
    /**
     * Size of the viewport to render (== get_main_viewport().size for the main viewport, == io.display_size in most
     * single-viewport applications)
     */
    display_size : ImVec2,
    /**
     * Amount of pixels for each unit of display_size. Copied from viewport.framebuffer_scale (==
     * io.display_framebuffer_scale for main viewport). Generally (1,1) on normal display, (2,2) on OSX with Retina
     * display.
     */
    framebuffer_scale : ImVec2,
    /** Viewport carrying the ImDrawData instance, might be of use to the renderer (generally not). */
    owner_viewport : ptr[mut ImGuiViewport]?,
    /**
     * List of textures to update. Most of the times the list is shared by all ImDrawData, has only 1 texture and it
     * doesn't need any update. This almost always points to get_platform_io().textures[]. May be overridden or set
     * to NULL if you want to manually update textures.
     */
    textures : ptr[mut ptr[mut ImTextureData][..]]?,
}

// [SECTION] Texture API (ImTextureFormat, ImTextureStatus, ImTextureRect, ImTextureData)

/*
 * We intentionally support a limited amount of texture formats to limit burden on CPU-side code and extension.
 * Most standard backends only support RGBA32 but we provide a single channel option for low-resource/embedded systems.
 */
ImTextureFormat :: enum #backed_by(u32) {
    /** 4 components per pixel, each is unsigned 8-bit. Total size = TexWidth * TexHeight * 4 */
    RGBA32,
    /** 1 component per pixel, each is unsigned 8-bit. Total size = TexWidth * TexHeight */
    Alpha8,
}

// Status of a texture to communicate with Renderer Backend.
ImTextureStatus :: enum #backed_by(u32) {
    OK,
    /** Backend destroyed the texture. */
    Destroyed,
    /** Requesting backend to create the texture. Set status OK when done. */
    WantCreate,
    /**
     * Requesting backend to update specific blocks of pixels (write to texture portions which have never been used
     * before). Set status OK when done.
     */
    WantUpdates,
    /** Requesting backend to destroy the texture. Set status to Destroyed when done. */
    WantDestroy,
}

/*
 * Coordinates of a rectangle within a texture.
 * When a texture is in ImTextureStatus_WantUpdates state, we provide a list of individual rectangles to copy to the
 * graphics system. You may use ImTextureData.updates[] for the list, or ImTextureData::UpdateBox for a single bounding
 * box.
 */
ImTextureRect :: struct {
    /** Upper-left coordinates of rectangle to update, within the parent Pixels[] array. */
    x : u16,
    /** Upper-left coordinates of rectangle to update, within the parent Pixels[] array. */
    y : u16,
    /** Size of rectangle to update (in pixels) */
    w : u16,
    /** Size of rectangle to update (in pixels) */
    h : u16,
}

/*
 * Specs and pixel storage for a texture used by Dear ImGui.
 * This is only useful for (1) core library and (2) backends. End-user/applications do not need to care about this.
 * Renderer Backends will create a GPU-side version of this.
 * Why does we store two identifiers: TexID and BackendUserData?
 * - ImTextureID    TexID           = lower-level identifier stored in ImDrawCmd. ImDrawCmd can refer to textures not
 *   created by the backend, and for which there's no ImTextureData.
 * - void*          BackendUserData = higher-level opaque storage for backend own book-keeping. Some backends may have
 *   enough with TexID and not need both.
 * In columns below: who reads/writes each fields? 'r'=read, 'w'=write, 'core'=main library, 'backend'=renderer backend
 */
ImTextureData :: struct {
    /**
     * w    -   // [DEBUG] Sequential index to facilitate identifying a texture when debugging/printing. Unique per
     * atlas.
     */
    unique_id : i32,
    /** rw   rw  // ImTextureStatus_OK/_WantCreate/_WantUpdates/_WantDestroy. Always use SetStatus() to modify! */
    status : ImTextureStatus = .Destroyed,
    /** -    rw  // Convenience storage for backend. Some backends may have enough with tex_id. */
    backend_user_data : rawptr,
    /**
     * r    -   // Convenience storage for a staged/multi-threaded rendering texture queue (e.g.
     * imgui_threaded_rendering.h. See #8597). When != NULL, core assumes the texture is referenced by the queue.
     */
    queue_user_data : rawptr,
    /**
     * r    w   // Backend-specific texture identifier. Always use SetTexID() to modify! The identifier will stored in
     * draw_cmd_get_tex_id() and passed to backend's RenderDrawData function.
     */
    tex_id : ImTextureID = ImTextureID_Invalid,
    /** w    r   // ImTextureFormat_RGBA32 (default) or ImTextureFormat_Alpha8 */
    format : ImTextureFormat,
    /** w    r   // Texture width */
    width : i32,
    /** w    r   // Texture height */
    height : i32,
    /** w    r   // 4 or 1 */
    bytes_per_pixel : i32,
    /**
     * w    r   // Pointer to whole texture buffer holding 'Width*Height' pixels and 'Width*Height*BytesPerPixels'
     * bytes.
     */
    pixels : u8[..], // Upstream: unsigned char*, IM_ALLOC'd; empty where upstream's is NULL
    /** w    r   // Bounding box encompassing all past and queued Updates[]. */
    used_rect : ImTextureRect,
    /** w    r   // Bounding box encompassing all queued Updates[]. */
    update_rect : ImTextureRect,
    /** w    r   // Array of individual updates. */
    updates : ImTextureRect[..],
    /**
     * w    r   // In order to facilitate handling Status==WantDestroy in some backend: this is a count successive
     * frames where the texture was not used. Always >0 when Status==WantDestroy.
     */
    unused_frames : i32,
    /** w    r   // Number of contexts using this texture. Used during backend shutdown. */
    ref_count : u16,
    /** w    r   // Tell whether our texture data is known to use colors (rather than just white + alpha). */
    use_colors : bool,
    /**
     * rw   -   // [Internal] Queued to set ImTextureStatus_WantDestroy next frame. May still be used in the current
     * frame.
     */
    want_destroy_next_frame : bool,
}

/**
 * GetPixels: the whole texture's pixels.
 *
 * @return Width * Height * BytesPerPixel bytes, rows of get_pitch bytes, top row first; the texture's, until it's
 *     destroyed or created again. Upstream: void*.
 */
texture_data_get_pixels :: fn(texture_data : ptr[mut ImTextureData]) -> mut u8[] {
    assert(texture_data.pixels.count != 0, "ImTextureData::GetPixels: the texture has no pixels")
    return texture_data.pixels
}

/**
 * GetPixelsAt: the texture's pixels from one of them on.
 *
 * @param x The pixel's column, from the left: from 0 to Width - 1.
 * @param y The pixel's row, from the top: from 0 to Height - 1.
 * @return The bytes from that pixel's first to the end of the texture, so a row from it is its first
 *     (Width - x) * BytesPerPixel bytes, and the next row starts get_pitch bytes on. Upstream: void*, at the pixel.
 */
texture_data_get_pixels_at :: fn(texture_data : ptr[mut ImTextureData], x : i32, y : i32) -> mut u8[] {
    assert(texture_data.pixels.count != 0, "ImTextureData::GetPixelsAt: the texture has no pixels")
    pixels : mut u8[] = texture_data.pixels
    at :: cast[usize]((x + y * texture_data.width) * texture_data.bytes_per_pixel)
    assert(x >= 0 && y >= 0 && at <= pixels.count, "ImTextureData::GetPixelsAt: the pixel isn't in the texture")
    return pixels[at..<pixels.count]
}

texture_data_get_size_in_bytes :: fn(texture_data : ptr[ImTextureData]) -> i32 {
    return texture_data.width * texture_data.height * texture_data.bytes_per_pixel
}

texture_data_get_pitch :: fn(texture_data : ptr[ImTextureData]) -> i32 {
    return texture_data.width * texture_data.bytes_per_pixel
}

texture_data_get_tex_ref :: fn(texture_data : ptr[mut ImTextureData]) -> ImTextureRef {
    return ImTextureRef.{tex_data = texture_data, tex_id = ImTextureID_Invalid}
}

texture_data_get_tex_id :: fn(texture_data : ptr[ImTextureData]) -> ImTextureID {
    return texture_data.tex_id
}

/*
 * Called by Renderer backend
 * - Call SetTexID() and SetStatus() after honoring texture requests. Never modify TexID and Status directly!
 * - A backend may decide to destroy a texture that we did not request to destroy, which is fine (e.g. freeing
 *   resources), but we immediately set the texture back in _WantCreate mode.
 */
texture_data_set_tex_id :: fn(texture_data : ptr[mut ImTextureData], tex_id : ImTextureID) {
    texture_data.tex_id = tex_id
}

texture_data_set_status :: fn(texture_data : ptr[mut ImTextureData], status : ImTextureStatus) {
    texture_data.status = status
    if status == .Destroyed && !texture_data.want_destroy_next_frame && texture_data.pixels.count != 0 {
        texture_data.status = .WantCreate
    }
}

// [SECTION] Font API (ImFontConfig, ImFontGlyph, ImFontAtlasFlags, ImFontAtlas, ImFontGlyphRangesBuilder, ImFont)

// A font input/source (we may rename this to ImFontSource in the future)
ImFontConfig :: struct {
    /** <auto>   // Name (strictly to ease debugging, hence limited size buffer) */
    name : u8[40],
    /**
     * TTF/OTF data. Upstream: void* FontData and int FontDataSize; a view knows its size. It isn't on the stack: the
     * atlas keeps it, and frees it with free_array when font_data_owned_by_atlas.
     */
    font_data : u8[],
    /**
     * true     // TTF/OTF data ownership taken by the owner ImFontAtlas (will delete memory itself). SINCE 1.92, THE
     * DATA NEEDS TO PERSIST FOR WHOLE DURATION OF ATLAS.
     */
    font_data_owned_by_atlas : bool = true,
    /**
     * false    // Merge into previous ImFont, so you can combine multiple inputs font into one ImFont (e.g. ASCII font
     * + icons + Japanese glyphs). You may want to use glyph_offset.y when merge font of different heights.
     */
    merge_mode : bool,
    /**
     * false    // Align every glyph AdvanceX to pixel boundaries. Prevents fractional font size from working correctly!
     * Useful e.g. if you are merging a non-pixel aligned font with the default font. If enabled, oversample_h/v will
     * default to 1.
     */
    pixel_snap_h : bool,
    /**
     * 0 (2)    // Rasterize at higher quality for sub-pixel positioning. 0 == auto == 1 or 2 depending on size. Note the difference between 2 and 3 is minimal. You can reduce this to 1 for large glyphs save memory. Read https://github.com/nothings/stb/blob/master/tests/oversample/README.md for details.
     */
    oversample_h : i8,
    /**
     * 0 (1)    // Rasterize at higher quality for sub-pixel positioning. 0 == auto == 1. This is not really useful as
     * we don't use sub-pixel positions on the Y axis.
     */
    oversample_v : i8,
    /**
     * 0        // Explicitly specify Unicode codepoint of ellipsis character. When fonts are being merged first
     * specified ellipsis will be used.
     */
    ellipsis_char : u32,
    /** Output size in pixels for rasterizer (more or less maps to the resulting font height). */
    size_pixels : f32,
    /**
     * NULL     // *LEGACY* THE ARRAY DATA NEEDS TO PERSIST AS LONG AS THE FONT IS ALIVE. Pointer to a user-provided
     * list of Unicode range (2 value per range, values are inclusive, zero-terminated list).
     */
    glyph_ranges : u32[], // Upstream: const ImWchar*; empty where upstream's is NULL, still zero-terminated otherwise
    /**
     * NULL     // Pointer to a small user-provided list of Unicode ranges (2 value per range, values are inclusive,
     * zero-terminated list). This is very close to glyph_ranges[] but designed to exclude ranges from a font source,
     * when merging fonts with overlapping glyphs. Use "Input Glyphs Overlap Detection Tool" to find about your
     * overlapping ranges.
     */
    glyph_exclude_ranges : u32[], // Upstream: const ImWchar*; empty where upstream's is NULL, still zero-terminated otherwise
    /**
     * 0, 0     // Offset (in pixels) all glyphs from this font input. Absolute value for default size, other sizes will
     * scale this value.
     */
    glyph_offset : ImVec2,
    /**
     * 0        // Minimum AdvanceX for glyphs, set Min to align font icons, set both Min/Max to enforce mono-space
     * font. Absolute value for default size, other sizes will scale this value.
     */
    glyph_min_advance_x : f32,
    /** FLT_MAX  // Maximum AdvanceX for glyphs */
    glyph_max_advance_x : f32 = FLT_MAX,
    /**
     * 0        // Extra spacing (in pixels) between glyphs. Please contact us if you are using this. // FIXME-NEWATLAS:
     * Intentionally unscaled
     */
    glyph_extra_advance_x : f32,
    /** 0        // Index of font within TTF/OTF file */
    font_no : u32,
    /**
     * 0        // Settings for custom font builder. THIS IS BUILDER IMPLEMENTATION DEPENDENT. Leave as zero if unsure.
     */
    font_loader_flags : u32,
    /**
     * 1.0f     // Linearly brighten (>1.0f) or darken (<1.0f) font output. Brightening small fonts may be a good
     * workaround to make them more readable. This is a silly thing we may remove in the future.
     */
    rasterizer_multiply : f32 = 1.0,
    /**
     * 1.0f     // [LEGACY: this only makes sense when ImGuiBackendFlags_RendererHasTextures is not supported] DPI scale
     * multiplier for rasterization. Not altering other font metrics: makes it easy to swap between e.g. a 100% and a
     * 400% fonts for a zooming display, or handle Retina screen. IMPORTANT: If you change this it is expected that you
     * increase/decrease font scale roughly to the inverse of this, otherwise quality may look lowered.
     */
    rasterizer_density : f32 = 1.0,
    /** 1.0f     // Extra rasterizer scale over size_pixels. */
    extra_size_scale : f32 = 1.0,
    /** Font flags (don't use just yet, will be exposed in upcoming 1.92.X updates) */
    flags : ImFontFlags,
    /** Target font (as we merging fonts, multiple ImFontConfig may target the same font) */
    dst_font : ptr[mut ImFont]?,
    /** Custom font backend for this source (default source is the one stored in ImFontAtlas) */
    font_loader : ptr[ImFontLoader]?,
    /** Font loader opaque storage (per font config) */
    font_loader_data : rawptr,
}

/*
 * Hold rendering data for one glyph.
 * (Note: some language parsers may fail to convert the bitfield members, in this case maybe drop store a single u32 or
 * we can rework this)
 */
ImFontGlyph :: struct {
    /**
     * Flag to indicate glyph is colored and should generally ignore tinting (make it usable with no shift on
     * little-endian as this is used in loops)
     */
    colored : u32,
    /** Flag to indicate glyph has no visible pixels (e.g. space). Allow early out when rendering. */
    visible : u32,
    /** Index of source in parent font */
    source_idx : u32,
    /** 0x0000..0x10FFFF */
    codepoint : u32,
    /** Horizontal distance to advance cursor/layout position. */
    advance_x : f32,
    /** Glyph corners. Offsets from current cursor/layout position. */
    x0 : f32,
    /** Glyph corners. Offsets from current cursor/layout position. */
    y0 : f32,
    /** Glyph corners. Offsets from current cursor/layout position. */
    x1 : f32,
    /** Glyph corners. Offsets from current cursor/layout position. */
    y1 : f32,
    /**
     * Texture coordinates for the current value of ImFontAtlas->TexRef. Cached equivalent of calling GetCustomRect()
     * with pack_id.
     */
    u0 : f32,
    /**
     * Texture coordinates for the current value of ImFontAtlas->TexRef. Cached equivalent of calling GetCustomRect()
     * with pack_id.
     */
    v0 : f32,
    /**
     * Texture coordinates for the current value of ImFontAtlas->TexRef. Cached equivalent of calling GetCustomRect()
     * with pack_id.
     */
    u1 : f32,
    /**
     * Texture coordinates for the current value of ImFontAtlas->TexRef. Cached equivalent of calling GetCustomRect()
     * with pack_id.
     */
    v1 : f32,
    /** [Internal] ImFontAtlasRectId value (FIXME: Cold data, could be moved elsewhere?) */
    pack_id : i32 = -1,
}

/*
 * Helper to build glyph ranges from text/string data. Feed your application strings/characters to it then call
 * BuildRanges(). This is essentially a tightly packed of vector of 64k booleans = 8KB storage.
 */
ImFontGlyphRangesBuilder :: struct {
    /** Store 1-bit per Unicode code point (0=unused, 1=used) */
    used_chars : u32[..],
}

// Upstream's ImFontGlyphRangesBuilder() does more than set fields: make_font_glyph_ranges_builder.
/** ImFontGlyphRangesBuilder(): every code point unused; free_font_glyph_ranges_builder gives its bits back. */
make_font_glyph_ranges_builder :: fn() -> ImFontGlyphRangesBuilder {
    builder := ImFontGlyphRangesBuilder.{}
    font_glyph_ranges_builder_clear(&builder)
    return builder
}

/** ~ImFontGlyphRangesBuilder: its bits given back. */
free_font_glyph_ranges_builder :: fn(font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder]) {
    runtime.array_free(&font_glyph_ranges_builder.used_chars)
}

font_glyph_ranges_builder_clear :: fn(font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder]) {
    size_in_bytes :: (IM_UNICODE_CODEPOINT_MAX + 1) / 8
    runtime.array_resize(&font_glyph_ranges_builder.used_chars, cast[usize](size_in_bytes / size_of(u32)))
    for &bits in font_glyph_ranges_builder.used_chars {
        bits^ = 0
    }
}

/** Get bit n in the array */
font_glyph_ranges_builder_get_bit :: fn(font_glyph_ranges_builder : ptr[ImFontGlyphRangesBuilder], n : usize) -> bool {
    off :: n >> 5
    mask :: cast[u32](1) << cast[u32](n & 31)
    // Bounds: n is a code point, at most IM_UNICODE_CODEPOINT_MAX, which clear made room for
    assert(off < font_glyph_ranges_builder.used_chars.count, "ImFontGlyphRangesBuilder::GetBit: n isn't a code point")
    return (font_glyph_ranges_builder.used_chars[off] & mask) != 0
}

/** Set bit n in the array */
font_glyph_ranges_builder_set_bit :: fn(font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder], n : usize) {
    off :: n >> 5
    mask :: cast[u32](1) << cast[u32](n & 31)
    // Bounds: n is a code point, at most IM_UNICODE_CODEPOINT_MAX, which clear made room for
    assert(off < font_glyph_ranges_builder.used_chars.count, "ImFontGlyphRangesBuilder::SetBit: n isn't a code point")
    font_glyph_ranges_builder.used_chars[off] |= mask
}

/** Add character */
font_glyph_ranges_builder_add_char :: fn(font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder], c : u32) {
    font_glyph_ranges_builder_set_bit(font_glyph_ranges_builder, cast[usize](c))
}

ImFontAtlasRectId :: alias i32

ImFontAtlasRectId_Invalid :: -1

/*
 * Output of font_atlas_get_custom_rect() when using custom rectangles.
 * Those values may not be cached/stored as they are only valid for the current value of atlas.tex_ref
 * (this is in theory derived from ImTextureRect but we use separate structures for reasons)
 */
ImFontAtlasRect :: struct {
    /** Position (in current texture) */
    x : u16,
    /** Position (in current texture) */
    y : u16,
    /** Size */
    w : u16,
    /** Size */
    h : u16,
    /** UV coordinates (in current texture) */
    uv0 : ImVec2,
    /** UV coordinates (in current texture) */
    uv1 : ImVec2,
}

// Flags for ImFontAtlas build
ImFontAtlasFlags_None : ImFontAtlasFlags : 0
/** Don't round the height to next power of two */
ImFontAtlasFlags_NoPowerOfTwoHeight : ImFontAtlasFlags : 1 << 0
/** Don't build software mouse cursors into the atlas (save a little texture memory) */
ImFontAtlasFlags_NoMouseCursors : ImFontAtlasFlags : 1 << 1
/**
 * Don't build anti-aliased line textures into the atlas (save a little texture memory). SINCE 1.93.0 THIS PREVENTS
 * ANTI-ALIASED LINES FROM WORKING AND WILL DISABLE THEM.
 */
ImFontAtlasFlags_NoBakedLines : ImFontAtlasFlags : 1 << 2
/** Don't build round corners into the atlas. */
ImFontAtlasFlags_NoBakedRoundCorners : ImFontAtlasFlags : 1 << 3

/*
 * Load and rasterize multiple TTF/OTF fonts into the same texture. The font atlas will build a single texture holding:
 * - One or more fonts.
 * - Custom graphics data needed to render the shapes needed by Dear ImGui.
 * - Mouse cursor shapes for software cursor rendering (unless setting 'Flags |= ImFontAtlasFlags_NoMouseCursors' in the
 *   font atlas).
 * - If you don't call any AddFont*** functions, the default font embedded in the code will be loaded for you.
 * It is the rendering backend's responsibility to upload texture into your graphics API:
 * - ImGui_ImplXXXX_RenderDrawData() functions generally iterate platform_io.textures[] to create/update/destroy each
 *   ImTextureData instance.
 * - Backend then sets ImTextureData's TexID and BackendUserData.
 * - Texture IDs are passed back to you during rendering to identify the texture. Read FAQ entry about
 *   ImTextureID/ImTextureRef for more details.
 * Legacy path:
 * - Call Build() + GetTexDataAsAlpha8() or GetTexDataAsRGBA32() to build and retrieve pixel data.
 * - Call SetTexID(my_tex_id); and pass the pointer/identifier to your texture in a format natural to your graphics API.
 * Common pitfalls:
 * - If you pass a 'glyph_ranges' array to AddFont*** functions, you need to make sure that your array persists up until
 *   the
 * atlas is built (when calling GetTexData*** or Build()). We only copy the pointer, not the data.
 * - Important: By default, AddFontFromMemoryTTF() takes ownership of the data. Even though we are not writing to it, we
 *   will free the pointer on destruction.
 * You can set font_cfg.font_data_owned_by_atlas=false to keep ownership of your data and it won't be freed,
 * - Even though many functions are suffixed with "TTF", OTF data is supported just as well.
 * - This is an old API and it is currently awkward for those and various other reasons! We will address them in the
 *   future!
 */
ImFontAtlas :: struct {
    /** Build flags (see ImFontAtlasFlags_) */
    flags : ImFontAtlasFlags,
    /** Desired texture format (default to ImTextureFormat_RGBA32 but may be changed to ImTextureFormat_Alpha8). */
    tex_desired_format : ImTextureFormat = .RGBA32,
    /**
     * FIXME: Should be called "TexPackPadding". Padding between glyphs within texture in pixels. Defaults to 1. If your
     * rendering method never relies on bilinear filtering you may set this to 0.
     */
    tex_glyph_padding : i32 = 1,
    /** Minimum desired texture width. Must be a power of two. Default to 512. */
    tex_min_width : i32 = 512,
    /** Minimum desired texture height. Must be a power of two. Default to 128. */
    tex_min_height : i32 = 128,
    /** Maximum desired texture width. Must be a power of two. Default to 8192. */
    tex_max_width : i32 = 8192,
    /** Maximum desired texture height. Must be a power of two. Default to 8192. */
    tex_max_height : i32 = 8192,
    /** Store your own atlas related user-data (if e.g. you have multiple font atlas). */
    user_data : rawptr,
    /** Latest texture identifier == tex_data->GetTexRef(). */
    tex_ref : ImTextureRef,
    /** Latest texture. */
    tex_data : ptr[mut ImTextureData]?,
    /**
     * Texture list (most often tex_list.Size == 1). tex_data is always == tex_list.back(). DO NOT USE DIRECTLY, USE
     * get_draw_data().textures[]/get_platform_io().textures[] instead!
     */
    tex_list : ptr[mut ImTextureData][..],
    /**
     * Marked as locked during new_frame()..EndFrame() scope if TexUpdates are not supported. Any attempt to
     * modify the atlas will assert.
     */
    locked : bool,
    /** Copy of (BackendFlags & ImGuiBackendFlags_RendererHasTextures) from supporting context. */
    renderer_has_textures : bool,
    /** Set when texture was built matching current font input. Mostly useful for legacy IsBuilt() call. */
    tex_is_built : bool,
    /**
     * Tell whether our texture data is known to use colors (rather than just alpha channel), in order to help backend
     * select a format or conversion process.
     */
    tex_pixels_use_colors : bool,
    /** = (1.0f/tex_data->TexWidth, 1.0f/tex_data->TexHeight). May change as new texture gets created. */
    tex_uv_scale : ImVec2,
    /** Texture coordinates to a white pixel. May change as new texture gets created. */
    tex_uv_white_pixel : ImVec2,
    /**
     * Hold all the fonts returned by AddFont*. Fonts[0] is the default font upon calling new_frame(), use
     * push_font()/pop_font() to change the current font.
     */
    fonts : ptr[mut ImFont][..],
    /** Source/configuration data */
    sources : ImFontConfig[..],
    /** Next value to be stored in tex_data->UniqueID */
    tex_next_unique_id : i32 = 1,
    /** Next value to be stored in ImFont->FontID */
    font_next_unique_id : i32 = 1,
    /** List of users for this atlas. Typically one per Dear ImGui context. */
    draw_list_shared_datas : ptr[mut ImDrawListSharedData][..],
    /** Opaque interface to our data that doesn't need to be public and may be discarded when rebuilding. */
    builder : ptr[mut ImFontAtlasBuilder]?,
    /**
     * Font loader opaque interface (default to use FreeType when IMGUI_ENABLE_FREETYPE is defined, otherwise default to
     * use stb_truetype). Use SetFontLoader() to change this at runtime.
     */
    font_loader : ptr[ImFontLoader]?,
    /** Font loader name (for display e.g. in About box) == font_loader->Name */
    font_loader_name : string,
    /** Font backend opaque storage */
    font_loader_data : rawptr,
    /**
     * Shared flags (for all fonts) for font loader. THIS IS BUILD IMPLEMENTATION DEPENDENT (e.g. Per-font override is
     * also available in ImFontConfig).
     */
    font_loader_flags : u32,
    /** Number of contexts using this atlas */
    ref_count : i32,
    /** Context which own the atlas will be in charge of updating and destroying it. */
    owner_context : ptr[mut ImGuiContext]?,
}

// Upstream's ImFontAtlas() does more than set fields: make_font_atlas.
/**
 * ImFontAtlas(): no fonts, no texture yet. The fields' defaults are upstream's, so this is ImFontAtlas.{}.
 *
 * An atlas is kept where its fonts can point back at it, which is on the heap: new(ImFontAtlas), then
 * atlas^ = make_font_atlas(), or a context's own io.fonts. free_font_atlas gives back what it holds.
 */
make_font_atlas :: fn() -> ImFontAtlas {
    return ImFontAtlas.{}
}

/*
 * Font runtime data for a given size
 * Important: pointers to ImFontBaked are only valid for the current frame.
 */
ImFontBaked :: struct {
    /**
     * 12-16 // out // Sparse. Glyphs->AdvanceX in a directly indexable way (cache-friendly for CalcTextSize functions
     * which only this info, and are often bottleneck in large UI).
     */
    index_advance_x : f32[..],
    /** 4     // out // FindGlyph(FallbackChar).advance_x */
    fallback_advance_x : f32,
    /** 4     // in  // Height of characters/line, set during loading (doesn't change after loading) */
    size : f32,
    /** 4     // in  // Density this is baked at */
    rasterizer_density : f32,
    /** 12-16 // out // Sparse. Index glyphs by Unicode code-point. */
    index_lookup : u16[..],
    /** 12-16 // out // All glyphs. */
    glyphs : ImFontGlyph[..],
    /** 4     // out // Index of FontFallbackChar */
    fallback_glyph_index : i32 = -1,
    /** 4+4   // out // Ascent: distance from top to bottom of e.g. 'A' [0..FontSize] (unscaled) */
    ascent : f32,
    /** 4+4   // out // Ascent: distance from top to bottom of e.g. 'A' [0..FontSize] (unscaled) */
    descent : f32,
    /**
     * 3  // out // Total surface in pixels to get an idea of the font rasterization/texture cost (not exact, we
     * approximate the cost of padding between glyphs)
     */
    metrics_total_surface : u32,
    /** 0  //     // Queued for destroy */
    want_destroy : u32,
    /** 0  //     // Disable loading fallback in lower-level calls. */
    load_no_fallback : u32,
    /**
     * 0  //     // Enable a two-steps mode where calc_text_size() calls will load AdvanceX *without* rendering/packing
     * glyphs. Only advantageous if you know that the glyph is unlikely to actually be rendered, otherwise it is slower
     * because we'd do one query on the first CalcTextSize and one query on the first Draw.
     */
    load_no_render_on_layout : u32,
    /** 4  //     // Record of that time this was bounds */
    last_used_frame : i32,
    /** 4     //     // Unique ID for this baked storage */
    baked_id : ImGuiID,
    /** 4-8   // in  // Parent font */
    owner_font : ptr[mut ImFont]?,
    /**
     * 4-8   //     // Font loader opaque storage (per baked font * sources): single contiguous buffer allocated by
     * imgui, passed to loader.
     */
    font_loader_datas : rawptr,
}

/*
 * Font flags
 * (in future versions as we redesign font loading API, this will become more important and better documented. for now
 * please consider this as internal/advanced use)
 */
ImFontFlags_None : ImFontFlags : 0
/**
 * Disable throwing an error/assert when calling AddFontXXX() with missing file/data. Calling code is expected to check
 * AddFontXXX() return value.
 */
ImFontFlags_NoLoadError : ImFontFlags : 1 << 1
/** [Internal] Disable loading new glyphs. */
ImFontFlags_NoLoadGlyphs : ImFontFlags : 1 << 2
/**
 * [Internal] Disable loading new baked sizes, disable garbage collecting current ones. e.g. if you want to lock a font
 * to a single size. Important: if you use this to preload given sizes, consider the possibility of multiple font
 * density used on Retina display.
 */
ImFontFlags_LockBakedSizes : ImFontFlags : 1 << 3
/** [Internal] Reference size was not set explicitly. */
ImFontFlags_ImplicitRefSize : ImFontFlags : 1 << 4

/*
 * Font runtime data and rendering
 * - ImFontAtlas automatically loads a default embedded font for you if you didn't load one manually.
 * - Since 1.92.0 a font may be rendered as any size! Therefore a font doesn't have one specific size.
 * - Use 'font->GetFontBaked(size)' to retrieve the ImFontBaked* corresponding to a given size.
 * - If you used g.font + g.font_size (which is frequent from the ImGui layer), you can use g.font_baked as a shortcut,
 *   as g.font_baked == g.font->GetFontBaked(g.font_size).
 */
ImFont :: struct {
    /** 4-8   // Cache last bound baked. NEVER USE DIRECTLY. Use get_font_baked(). */
    last_baked : ptr[mut ImFontBaked]?,
    /** 4-8   // What we have been loaded into. */
    owner_atlas : ptr[mut ImFontAtlas]?,
    /** 4     // Font flags. */
    flags : ImFontFlags,
    /** Current rasterizer density. This is a varying state of the font. */
    current_rasterizer_density : f32,
    /** Unique identifier for the font */
    font_id : ImGuiID,
    /**
     * 4     // in  // Font size passed to AddFont(). Use for old code calling push_font() expecting to use that size.
     * (use get_font_baked() to get font baked at current bound size).
     */
    legacy_size : f32,
    /** 16    // in  // List of sources. Pointers within owner_atlas->Sources[] */
    sources : ptr[mut ImFontConfig][..],
    /**
     * 2-4   // out // Character used for ellipsis rendering ('...'). If you ever want to temporarily swap this for an
     * alternative/dummy char, make sure to clear ellipsis_auto_bake.
     */
    ellipsis_char : u32,
    /** 2-4   // out // Character used if a glyph isn't found (U+FFFD, '?') */
    fallback_char : u32,
    /**
     * 1 bytes if ImWchar=ImWchar16, 17 bytes if ImWchar==ImWchar32. Store 1-bit for each block of 8K codepoints that
     * has one active glyph. This is mainly used to facilitate iterations across all used codepoints.
     */
    used8k_pages_map : u8[(IM_UNICODE_CODEPOINT_MAX + 1) / 8192 / 8],
    /** 1     //     // Mark when the "..." glyph (== ellipsis_char) needs to be generated by combining multiple '.'. */
    ellipsis_auto_bake : bool,
    /** 16    //     // Remapping pairs when using AddRemapCodepointXXX(). */
    remap_pairs : ImGuiStorage,
}

font_is_loaded :: fn(font : ptr[ImFont]) -> bool {
    return font.owner_atlas is_some
}

/**
 * GetDebugName: the name of the font's first source (ImFontConfig::Name).
 *
 * @return Up to its terminating zero; "<unknown>" with no sources. Its source's, until the atlas's sources change.
 */
font_get_debug_name :: fn(font : ptr[ImFont]) -> string {
    if font.sources.count == 0 {
        return "<unknown>"
    }
    src :: font.sources[0]
    length := cast[usize](0)
    for c in src.name {
        if c == 0 {
            break
        }
        length += 1
    }
    return string_of(&src.name[0], length)
}

// This is provided for consistency (but we don't actually use this)
/** == (tex_data ? tex_data.tex_id : tex_id) // Implemented below in the file. */
texture_ref_get_tex_id :: fn(texture_ref : ptr[ImTextureRef]) -> ImTextureID {
    match texture_ref.tex_data {
        case Some(tex_data) => {
            assert(
                texture_ref.tex_id == ImTextureID_Invalid,
                "an ImTextureRef has a texture or an identifier, not both"
            )
            return tex_data.tex_id
        }
        case None => return texture_ref.tex_id
    }
}

/*
 * Using an indirection to avoid patching ImDrawCmd after a SetTexID() call (but this could be an alternative solution
 * too)
 */
/** == (tex_ref.tex_data ? tex_ref.tex_data.tex_id : tex_ref.tex_id) */
draw_cmd_get_tex_id :: fn(draw_cmd : ptr[ImDrawCmd]) -> ImTextureID {
    /*
     * If you are getting this assert with ImTextureID_Invalid == 0 and your ImTextureID is used to store an index or an
     * offset:
     * - You can add '#define ImTextureID_Invalid ((ImTextureID)-1)' in your imconfig.h file.
     * If you are getting this assert with a renderer backend with support for ImGuiBackendFlags_RendererHasTextures
     * (1.92+):
     * - You must correctly iterate and handle ImTextureData requests stored in ImDrawData::Textures[]. See
     *   docs/BACKENDS.md.
     */
    match draw_cmd.tex_ref.tex_data {
        case Some(tex_data) => {
            tex_id :: tex_data.tex_id
            assert(
                tex_id != ImTextureID_Invalid,
                "ImDrawCmd is referring to ImTextureData that wasn't uploaded to graphics system. Backend must call ImTextureData::SetTexID() after handling ImTextureStatus_WantCreate request!"
            )
            return tex_id
        }
        case None => return draw_cmd.tex_ref.tex_id
    }
}

// [SECTION] Viewports

// Flags stored in ImGuiViewport.flags, giving indications to the platform backends.
ImGuiViewportFlags_None : ImGuiViewportFlags : 0
/** Represent a Platform Window */
ImGuiViewportFlags_IsPlatformWindow : ImGuiViewportFlags : 1 << 0
/** Represent a Platform Monitor (unused yet) */
ImGuiViewportFlags_IsPlatformMonitor : ImGuiViewportFlags : 1 << 1
/** Platform Window: Is created/managed by the user application? (rather than our backend) */
ImGuiViewportFlags_OwnedByApp : ImGuiViewportFlags : 1 << 2
/**
 * Platform Window: Disable platform decorations: title bar, borders, etc. (generally set all windows, but if
 * ImGuiConfigFlags_ViewportsDecoration is set we only set this on popups/tooltips)
 */
ImGuiViewportFlags_NoDecoration : ImGuiViewportFlags : 1 << 3
/**
 * Platform Window: Disable platform task bar icon (generally set on popups/tooltips, or all windows if
 * ImGuiConfigFlags_ViewportsNoTaskBarIcon is set)
 */
ImGuiViewportFlags_NoTaskBarIcon : ImGuiViewportFlags : 1 << 4
/** Platform Window: Don't take focus when created. */
ImGuiViewportFlags_NoFocusOnAppearing : ImGuiViewportFlags : 1 << 5
/** Platform Window: Don't take focus when clicked on. */
ImGuiViewportFlags_NoFocusOnClick : ImGuiViewportFlags : 1 << 6
/** Platform Window: Make mouse pass through so we can drag this window while peeking behind it. */
ImGuiViewportFlags_NoInputs : ImGuiViewportFlags : 1 << 7
/** Platform Window: Renderer doesn't need to clear the framebuffer ahead (because we will fill it entirely). */
ImGuiViewportFlags_NoRendererClear : ImGuiViewportFlags : 1 << 8
/**
 * Platform Window: Avoid merging this window into another host window. This can only be set via ImGuiWindowClass
 * viewport flags override (because we need to know ahead if we are going to create a viewport in the first place!).
 */
ImGuiViewportFlags_NoAutoMerge : ImGuiViewportFlags : 1 << 9
/** Platform Window: Display on top (for tooltips only). */
ImGuiViewportFlags_TopMost : ImGuiViewportFlags : 1 << 10
/**
 * Viewport can host multiple imgui windows (secondary viewports are associated to a single window). // FIXME: In
 * practice there's still probably code making the assumption that this is always and only on the MainViewport. Will fix
 * once we add support for "no main viewport".
 */
ImGuiViewportFlags_CanHostOtherWindows : ImGuiViewportFlags : 1 << 11
/**
 * Platform Window: Window is minimized, can skip render. When minimized we tend to avoid using the viewport pos/size
 * for clipping window or testing if they are contained in the viewport.
 */
ImGuiViewportFlags_IsMinimized : ImGuiViewportFlags : 1 << 12
/** Platform Window: Window is focused (last call to Platform_GetWindowFocus() returned true) */
ImGuiViewportFlags_IsFocused : ImGuiViewportFlags : 1 << 13

/*
 * - Currently represents the Platform Window created by the application which is hosting our Dear ImGui windows.
 * - With multi-viewport enabled, we extend this concept to have multiple active viewports.
 * - In the future we will extend this concept further to also represent Platform Monitor and support a "no main
 *   platform window" operation mode.
 * - About Main Area vs Work Area:
 * - Main Area = entire viewport.
 * - Work Area = entire viewport minus sections used by main menu bars (for platform windows), or by task bar (for
 *   platform monitor).
 * - Windows are generally trying to stay within the Work Area of their host viewport.
 */
ImGuiViewport :: struct {
    /** Unique identifier for the viewport */
    id : ImGuiID,
    /** See ImGuiViewportFlags_ */
    flags : ImGuiViewportFlags,
    /** Main Area: Position of the viewport (Dear ImGui coordinates are the same as OS desktop/native coordinates) */
    pos : ImVec2,
    /** Main Area: Size of the viewport. */
    size : ImVec2,
    /**
     * Density of the viewport for Retina display (always 1,1 on Windows, may be 2,2 etc on macOS/iOS). This will affect
     * font rasterizer density.
     */
    framebuffer_scale : ImVec2,
    /** Work Area: Position of the viewport minus task bars, menus bars, status bars (>= Pos) */
    work_pos : ImVec2,
    /** Work Area: Size of the viewport minus task bars, menu bars, status bars (<= Size) */
    work_size : ImVec2,
    /** 1.0f = 96 DPI = No extra scale. */
    dpi_scale : f32,
    /**
     * (Advanced) 0: no parent. Instruct the platform backend to set up a parent/child relationship between platform
     * windows.
     */
    parent_viewport_id : ImGuiID,
    /** (Advanced) Direct shortcut to find_viewport_by_id(parent_viewport_id). NULL: no parent. */
    parent_viewport : ptr[mut ImGuiViewport]?,
    /** The ImDrawData corresponding to this viewport. Valid after render() and until the next call to new_frame(). */
    draw_data : ptr[mut ImDrawData]?,
    /**
     * void* to hold custom data structure for the renderer (e.g. swap chain, framebuffers etc.). generally set by your
     * Renderer_CreateWindow function.
     */
    renderer_user_data : rawptr,
    /**
     * void* to hold custom data structure for the OS / platform (e.g. windowing info, render context). generally set by
     * your Platform_CreateWindow function.
     */
    platform_user_data : rawptr,
    /**
     * void* to hold custom data structure for the OS / platform to specify an icon. Currently unused but exposed to
     * allow experiments.
     */
    platform_icon_data : rawptr,
    /**
     * void* to hold higher-level, platform window handle (e.g. HWND for Win32 backend, Uint32 WindowID for SDL,
     * GLFWWindow* for GLFW), for find_viewport_by_platform_handle().
     */
    platform_handle : rawptr,
    /**
     * void* to hold lower-level, platform-native window handle (always HWND on Win32 platform, unused for other
     * platforms).
     */
    platform_handle_raw : rawptr,
    /**
     * Platform window has been created (Platform_CreateWindow() has been called). This is false during the first frame
     * where a viewport is being created.
     */
    platform_window_created : bool,
    /**
     * Platform window requested move (e.g. window was moved by the OS / host window manager, authoritative position
     * will be OS window position)
     */
    platform_request_move : bool,
    /**
     * Platform window requested resize (e.g. window was resized by the OS / host window manager, authoritative size
     * will be OS window size)
     */
    platform_request_resize : bool,
    /**
     * Platform window requested closure (e.g. window was moved by the OS / host window manager, e.g. pressing ALT-F4)
     */
    platform_request_close : bool,
}

// Helpers
viewport_get_center :: fn(viewport : ptr[ImGuiViewport]) -> ImVec2 {
    return f32.[viewport.pos.x + viewport.size.x * 0.5, viewport.pos.y + viewport.size.y * 0.5]
}

viewport_get_work_center :: fn(viewport : ptr[ImGuiViewport]) -> ImVec2 {
    return f32.[viewport.work_pos.x + viewport.work_size.x * 0.5, viewport.work_pos.y + viewport.work_size.y * 0.5]
}

// [SECTION] ImGuiPlatformIO + other Platform Dependent Interfaces (ImGuiPlatformMonitor, ImGuiPlatformImeData)

// Access via get_platform_io()
ImGuiPlatformIO :: struct {
    /** Should return NULL on failure (e.g. clipboard data is not text). */
    platform_get_clipboard_text_fn   : (fn(g : ptr[mut ImGuiContext]) -> string)?,
    platform_set_clipboard_text_fn   : (fn(g : ptr[mut ImGuiContext], text : string))?,
    platform_clipboard_user_data     : rawptr,
    platform_open_in_shell_fn        : (fn(g : ptr[mut ImGuiContext], path : string) -> bool)?,
    platform_open_in_shell_user_data : rawptr,
    platform_set_ime_data_fn         : (fn(
        g : ptr[mut ImGuiContext],
        viewport : ptr[mut ImGuiViewport],
        data : ptr[mut ImGuiPlatformImeData]
    ))?,
    platform_ime_user_data           : rawptr,
    /** '.' */
    platform_locale_decimal_point : u32 = 0x2E,
    /** Integer storing YYYYMMDD e.g. 20261231 corresponding to the beginning of application session. */
    platform_session_date       : i32,
    renderer_texture_max_width  : i32,
    renderer_texture_max_height : i32,
    renderer_render_state       : rawptr,
    /** Request to reset the graphics/render state. */
    draw_callback_reset_render_state : ImDrawCallback?,
    /** Request backend to set texture sampling to Linear. */
    draw_callback_set_sampler_linear : ImDrawCallback?,
    /** Request backend to set texture sampling to Nearest/Point. */
    draw_callback_set_sampler_nearest : ImDrawCallback?,
    /**
     * Request backend to use sampler associated to texture - only available in some backends: OpenGL2/3 and
     * SDLRenderer3.
     */
    draw_callback_set_sampler_from_tex : ImDrawCallback?,
    /*
     * Input - Interface with Platform & Renderer backends for Multi-Viewport support
     *
     * For reference, the second column shows which functions are generally calling the Platform Functions:
     *   N = ImGui::NewFrame()                        ~ beginning of the dear imgui frame: read info from platform/OS
     *                                                  windows (latest size/position)
     *   F = ImGui::Begin(), ImGui::EndFrame()        ~ during the dear imgui frame
     *   U = ImGui::UpdatePlatformWindows()           ~ after the dear imgui frame: create and update all platform/OS
     *                                                  windows
     *   R = ImGui::RenderPlatformWindowsDefault()    ~ render
     *   D = ImGui::DestroyPlatformWindows()          ~ shutdown
     * The general idea is that NewFrame() will read the current Platform/OS state, and UpdatePlatformWindows() will
     * write to it.
     *
     * The handlers are designed so we can mix and match two imgui_impl_xxxx files, one Platform backend and one
     * Renderer backend. Custom engine backends will often provide both Platform and Renderer interfaces together and so
     * may not need to use all functions. Platform functions are typically called _before_ their Renderer counterpart,
     * apart from Destroy functions, which are called in the opposite order.
     *
     * Upstream's Platform_XXX and Renderer_XXX handlers take only the viewport, and backends find their data through
     * GImGui: here they're given the context the viewport is in, g, first.
     *
     * Platform Backend functions (e.g. Win32, GLFW, SDL) ------------------- Called by -----
     */
    /** . . U . .  // Create a new platform window for the given viewport */
    platform_create_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /** N . U . D  // */
    platform_destroy_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /**
     * . . U . .  // Newly created windows are initially hidden so SetWindowPos/Size/Title can be called on them before
     * showing the window
     */
    platform_show_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /** . . U . .  // Set platform window position (given the upper-left corner of client area) */
    platform_set_window_pos : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], pos : ImVec2))?,
    /** N . . . .  // */
    platform_get_window_pos : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]) -> ImVec2)?,
    /** . . U . .  // Set platform window client area size (ignoring OS decorations such as OS title bar etc.) */
    platform_set_window_size : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], size : ImVec2))?,
    /** N . . . .  // Get platform window client area size */
    platform_get_window_size : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]) -> ImVec2)?,
    /**
     * N . . . .  // Return viewport density. Always 1,1 on Windows, often 2,2 on Retina display on macOS/iOS. MUST BE
     * INTEGER VALUES.
     */
    platform_get_window_framebuffer_scale : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]) -> ImVec2)?,
    /** N . . . .  // Move window to front and set input focus */
    platform_set_window_focus : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /** . . U . .  // */
    platform_get_window_focus : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]) -> bool)?,
    /**
     * N . . . .  // Get platform window minimized state. When minimized, we generally won't attempt to get/set size and
     * contents will be culled more easily
     */
    platform_get_window_minimized : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]) -> bool)?,
    /** . . U . .  // Set platform window title (given a UTF-8 string) */
    platform_set_window_title : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], str : string))?,
    /** . . U . .  // (Optional) Setup global transparency (not per-pixel transparency) */
    platform_set_window_alpha : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], alpha : f32))?,
    /**
     * . . U . .  // (Optional) Called by update_platform_windows(). Optional hook to allow the platform backend to do
     * general book-keeping every frame.
     */
    platform_update_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /**
     * . . . R .  // (Optional) Main rendering (platform side! This is often unused, or just setting a "current" context
     * for OpenGL bindings). 'render_arg' is the value passed to render_platform_windows_default().
     */
    platform_render_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], render_arg : rawptr))?,
    /**
     * . . . R .  // (Optional) Call Present/SwapBuffers (platform side! This is often unused!). 'render_arg' is the
     * value passed to render_platform_windows_default().
     */
    platform_swap_buffers : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], render_arg : rawptr))?,
    /** N . . . .  // (Optional) [BETA] FIXME-DPI: DPI handling: Return DPI scale for this viewport. 1.0f = 96 DPI. */
    platform_get_window_dpi_scale : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]) -> f32)?,
    /**
     * . F . . .  // (Optional) [BETA] FIXME-DPI: DPI handling: Called during begin() every time the viewport we are
     * outputting into changes, so backend has a chance to swap fonts to adjust style.
     */
    platform_on_changed_viewport : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /**
     * N . . . .  // (Optional) [BETA] Get initial work area inset for the viewport (won't be covered by main menu bar,
     * dockspace over viewport etc.). Default to (0,0),(0,0). 'safeAreaInsets' in iOS land, 'DisplayCutout' in Android
     * land.
     */
    platform_get_window_work_area_insets : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]) -> ImVec4)?,
    /**
     * (Optional) For a Vulkan Renderer to call into Platform code (since the surface creation needs to tie them both).
     * Upstream passes the VkInstance as an ImU64; it's a pointer (a dispatchable handle), so here it's a rawptr, and
     * neither side casts a pointer to an integer. The VkSurfaceKHR made is a u64, as the handle is.
     */
    platform_create_vk_surface : (fn(
        g : ptr[mut ImGuiContext],
        vp : ptr[mut ImGuiViewport],
        vk_inst : rawptr,
        vk_allocators : rawptr,
        out_vk_surface : ptr[mut u64]
    ) -> i32)?,
    // Renderer Backend functions (e.g. DirectX, OpenGL, Vulkan) ------------ Called by -----
    /** . . U . .  // Create swap chain, frame buffers etc. (called after Platform_CreateWindow) */
    renderer_create_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /** N . U . D  // Destroy swap chain, frame buffers etc. (called before Platform_DestroyWindow) */
    renderer_destroy_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport]))?,
    /** . . U . .  // Resize swap chain, frame buffers etc. (called after Platform_SetWindowSize) */
    renderer_set_window_size : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], size : ImVec2))?,
    /**
     * . . . R .  // (Optional) Clear framebuffer, setup render target, then render the viewport.draw_data. 'render_arg'
     * is the value passed to render_platform_windows_default().
     */
    renderer_render_window : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], render_arg : rawptr))?,
    /**
     * . . . R .  // (Optional) Call Present/SwapBuffers. 'render_arg' is the value passed to
     * render_platform_windows_default().
     */
    renderer_swap_buffers : (fn(g : ptr[mut ImGuiContext], vp : ptr[mut ImGuiViewport], render_arg : rawptr))?,
    /*
     * (Optional) Monitor list
     * - Updated by: app/backend. Update every frame to dynamically support changing monitor or DPI configuration.
     * - Used by: dear imgui to query DPI info, clamp popups/tooltips within same monitor and not have them straddle
     *   monitors.
     */
    monitors : ImGuiPlatformMonitor[..],

    /*
     * Output
     *
     * Textures list (the list is updated by calling ImGui::EndFrame or ImGui::Render)
     * The ImGui_ImplXXXX_RenderDrawData() function of each backend generally access this via ImDrawData::Textures
     * which points to this. The array is available here mostly because backends will want to destroy textures on
     * shutdown.
     */
    /**
     * List of textures used by Dear ImGui (most often 1) + contents of external texture list is automatically appended
     * into this.
     */
    textures : ptr[mut ImTextureData][..],
    /*
     * Viewports list (the list is updated by calling ImGui::EndFrame or ImGui::Render)
     * (in the future we will attempt to organize this feature to remove the need for a "main viewport")
     */
    /** Main viewports, followed by all secondary viewports. */
    viewports : ptr[mut ImGuiViewport][..],
}

/*
 * (Optional) This is required when enabling multi-viewport. Represent the bounds of each connected monitor/display and
 * their DPI. We use this information for multiple DPI support + clamping the position of popups and tooltips so they
 * don't straddle multiple monitors.
 */
ImGuiPlatformMonitor :: struct {
    /** Coordinates of the area displayed on this monitor (Min = upper left, Max = bottom right) */
    main_pos : ImVec2,
    /** Coordinates of the area displayed on this monitor (Min = upper left, Max = bottom right) */
    main_size : ImVec2,
    /**
     * Coordinates without task bars / side bars / menu bars. Used to avoid positioning popups/tooltips inside this
     * region. If you don't have this info, please copy the value for main_pos/main_size.
     */
    work_pos : ImVec2,
    /**
     * Coordinates without task bars / side bars / menu bars. Used to avoid positioning popups/tooltips inside this
     * region. If you don't have this info, please copy the value for main_pos/main_size.
     */
    work_size : ImVec2,
    /** 1.0f = 96 DPI */
    dpi_scale : f32 = 1.0,
    /** Backend dependent data (e.g. HMONITOR, GLFWmonitor*, SDL Display Index, NSScreen*) */
    platform_handle : rawptr,
}

/*
 * (Optional) Support for IME (Input Method Editor) via the platform_io.platform_set_ime_data_fn() function. Handler is
 * called during end_frame().
 */
ImGuiPlatformImeData :: struct {
    /** A widget wants the IME to be visible. */
    want_visible : bool,
    /**
     * A widget wants text input, not necessarily IME to be visible. This is automatically set to the upcoming value of
     * io.want_text_input.
     */
    want_text_input : bool,
    /** Position of input cursor (for IME). */
    input_pos : ImVec2,
    /** Line height (for IME). */
    input_line_height : f32,
    /** ID of platform window/viewport. */
    viewport_id : ImGuiID,
}
