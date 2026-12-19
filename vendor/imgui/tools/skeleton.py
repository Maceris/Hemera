"""
Writes the port's skeleton from clang's AST of upstream: every type, enum, flag and constant of imgui.h and
imgui_internal.h, and every function of the library as a stub, `not_ported(...)`, in upstream's order, one file per
upstream section. It follows README.md's Names and Types rules; what it can't translate it lists, for a person.

    clang++ -std=c++17 -fsyntax-only -Xclang -ast-dump=json -I. \
        -DIMGUI_DISABLE_WIN32_FUNCTIONS -DIMGUI_DISABLE_OBSOLETE_FUNCTIONS -DIMGUI_USE_WCHAR32 \
        -DIMGUI_ENABLE_TEST_ENGINE <file>.cpp > <file>.json          (for imgui, imgui_widgets, imgui_tables, imgui_draw)
    python -I extract.py <file>.json <file>.min.json                  (keeps upstream's own declarations)
    clang++ -std=c++17 -E -dM -I. <the same -D options> imgui_tables.cpp > macros.txt   (the live macros)
    python -I skeleton.py <upstream folder> <folder of .min.json> <out folder>

The output is a starting point, written once: after it, the port's files are edited by hand, and later upstream
commits are brought over as diffs (README.md), not by running this again.
"""
import collections
import json
import os
import re
import sys

UPSTREAM = sys.argv[1]
AST = sys.argv[2]
OUT = sys.argv[3]
TUS = ["imgui", "imgui_widgets", "imgui_tables", "imgui_draw"]

KEYWORDS = set("""alias all any as auto_cast bit_cast break case cast compute context continue defer distinct else enum
false fn for from give if import in int is_error is_none is_ok is_some loop match mut null or_break or_continue
or_else or_return package push_context return string struct switch true type union using void while with""".split())

# Upstream's file, and the port's file prefix for its sections.
PREFIX = {"imgui.cpp": "imgui", "imgui_widgets.cpp": "widgets", "imgui_tables.cpp": "tables", "imgui_draw.cpp": "draw"}
HEADER_OUT = {"imgui.h": "api", "imgui_internal.h": "internal"}

# Each section's file, by the start of its title. Sections with nothing to port map to None.
SECTIONS = {
    "imgui.cpp": [
        ("INCLUDES", None), ("FORWARD DECLARATIONS", "forward_declarations"),
        ("CONTEXT AND MEMORY ALLOCATORS", "context"),
        ("USER FACING STRUCTURES", "user_facing_structures"),
        ("MISC HELPERS/UTILITIES (Geometry", "helpers_geometry"),
        ("MISC HELPERS/UTILITIES (String", "helpers_string"),
        ("MISC HELPERS/UTILITIES (File", "helpers_file"),
        ("MISC HELPERS/UTILITIES (ImText", "helpers_text"),
        ("MISC HELPERS/UTILITIES (Color", "helpers_color"),
        ("ImGuiStorage", "storage"), ("ImGuiTextFilter", "text_filter"),
        ("ImGuiTextBuffer", "text_buffer"), ("ImGuiListClipper", "list_clipper"),
        ("STYLING", "styling"), ("RENDER HELPERS", "render_helpers"),
        ("INITIALIZATION, SHUTDOWN", "initialization"), ("MAIN CODE", "main"),
        ("FONTS, TEXTURES", "fonts_textures"), ("ID STACK", "id_stack"), ("INPUTS", "inputs"),
        ("ERROR CHECKING", "error_checking"), ("ITEM SUBMISSION", "item_submission"), ("LAYOUT", "layout"),
        ("SCROLLING", "scrolling"), ("TOOLTIPS", "tooltips"), ("POPUPS", "popups"),
        ("WINDOW FOCUS", "window_focus"), ("KEYBOARD/GAMEPAD NAVIGATION", "navigation"),
        ("DRAG AND DROP", "drag_and_drop"), ("LOGGING/CAPTURING", "logging"), ("SETTINGS", "settings"),
        ("LOCALIZATION", "localization"), ("VIEWPORTS, PLATFORM WINDOWS", "viewports"), ("DOCKING", "docking"),
        ("PLATFORM DEPENDENT HELPERS", "platform_helpers"), ("METRICS/DEBUGGER WINDOW", "metrics"),
        ("DEBUG LOG WINDOW", "debug_log"), ("OTHER DEBUG TOOLS", "debug_tools"),
    ],
    "imgui_widgets.cpp": [
        ("Forward Declarations", "forward_declarations"), ("Widgets: Text", "text"), ("Widgets: Main", "main"),
        ("Widgets: Low-level Layout helpers", "layout"), ("Widgets: ComboBox", "combo"),
        ("Data Type and Data Formatting Helpers", "data_type"), ("Widgets: DragScalar", "drag"),
        ("Widgets: SliderScalar", "slider"), ("Widgets: InputScalar", "input_scalar"),
        ("Widgets: InputText", "input_text"), ("Widgets: ColorEdit", "color"), ("Widgets: TreeNode", "tree_node"),
        ("Widgets: Selectable", "selectable"), ("Widgets: Typing-Select", "typing_select"),
        ("Widgets: Box-Select", "box_select"), ("Widgets: Multi-Select support", "multi_select"),
        ("Widgets: Multi-Select helpers", "multi_select_helpers"), ("Widgets: ListBox", "list_box"),
        ("Widgets: PlotLines", "plot"), ("Widgets: Value helpers", "value"), ("MenuItem", "menu"),
        ("Widgets: BeginTabBar", "tab_bar"), ("Widgets: BeginTabItem", "tab_item"),
    ],
    "imgui_tables.cpp": [
        ("Commentary", None), ("Header mess", None), ("Tables: Main code", "main"),
        ("Tables: Simple accessors", "accessors"), ("Tables: Row changes", "rows"),
        ("Tables: Columns changes", "column_changes"), ("Tables: Columns width management", "column_widths"),
        ("Tables: Drawing", "drawing"), ("Tables: Sorting", "sorting"), ("Tables: Headers", "headers"),
        ("Tables: Context Menu", "context_menu"), ("Tables: Settings", "settings"),
        ("Tables: Garbage Collection", "garbage_collection"), ("Tables: Debugging", "debugging"),
        ("Columns, BeginColumns", "legacy_columns"),
    ],
    "imgui_draw.cpp": [
        ("STB libraries implementation", None), ("Style functions", "style"), ("ImDrawList", "draw_list"),
        ("ImTriangulator", "triangulator"), ("ImDrawListSplitter", "draw_list_splitter"),
        ("ImDrawData", "draw_data"), ("Helpers ShadeVertsXXX", "shade_verts"), ("ImFontConfig", "font_config"),
        ("ImTextureData", "texture_data"), ("ImFontAtlas, ImFontAtlasBuilder", "font_atlas"),
        ("ImFontAtlas: backend for stb_truetype", "font_loader"),
        ("ImFontAtlas: glyph ranges helpers", "glyph_ranges"),
        ("ImFontGlyphRangesBuilder", "glyph_ranges_builder"), ("ImFontBaked, ImFont", "font"),
        ("ImGui Internal Render Helpers", "render_helpers"), ("Decompression code", None),
        ("Default font data", None),
    ],
}

# C's types, and upstream's typedefs of them, as Hemera's.
BASIC = {
    "int": "i32", "unsigned int": "u32", "short": "i16", "unsigned short": "u16", "char": "u8", "signed char": "i8",
    "unsigned char": "u8", "long long": "i64", "unsigned long long": "u64", "long": "i32", "unsigned long": "u32",
    "float": "f32", "double": "f64", "bool": "bool", "size_t": "usize", "void": "void",
    "ImS8": "i8", "ImU8": "u8", "ImS16": "i16", "ImU16": "u16", "ImS32": "i32", "ImU32": "u32", "ImS64": "i64",
    "ImU64": "u64", "ImWchar": "u32", "ImWchar32": "u32", "ImWchar16": "u16", "FILE": "rawptr",
    "ImVec2ih": "ImVec2ih", "ImGuiTestEngine": "ImGuiTestEngine", "ImGuiMemAllocFunc": "rawptr",
    "ImGuiMemFreeFunc": "rawptr", "stbtt_fontinfo": "fonts.KeptFont", "stbrp_node": "rawptr",
    "stbrp_context": "rawptr", "stbrp_node_im": "rawptr",
}
# stb_textedit's hooks (imgui_widgets.cpp), as stb_textedit.hsc calls them: upstream's _IMPL names are the macros'
# names stb uses, and the hooks reach the context through obj.ctx, as upstream's do, so they take no g.
RENAMES = {
    "IMSTB_TEXTEDIT_GETNEXTCHARINDEX_IMPL": "imstb_textedit_getnextcharindex",
    "IMSTB_TEXTEDIT_GETPREVCHARINDEX_IMPL": "imstb_textedit_getprevcharindex",
    "STB_TEXTEDIT_MOVEWORDLEFT_IMPL": "stb_textedit_movewordleft",
    "STB_TEXTEDIT_MOVEWORDRIGHT_IMPL": "stb_textedit_movewordright",
    "STB_TEXTEDIT_MOVELINESTART_IMPL": "stb_textedit_movelinestart",
    "STB_TEXTEDIT_MOVELINEEND_IMPL": "stb_textedit_movelineend",
}
STB_OBJ = "obj : ptr[mut ImGuiInputTextState]"
SIGNATURE_OVERRIDES = {
    "stb_textedit_stringlen": (["obj : ptr[ImGuiInputTextState]"], "i32"),
    "stb_textedit_getchar": (["obj : ptr[ImGuiInputTextState]", "idx : i32"], "u8"),
    "stb_textedit_getwidth": ([STB_OBJ, "line_start_idx : i32", "char_idx : i32"], "f32"),
    "stb_textedit_layoutrow": (["r : ptr[mut StbTexteditRow]", STB_OBJ, "line_start_idx : i32"], "void"),
    "imstb_textedit_getnextcharindex": ([STB_OBJ, "idx : i32"], "i32"),
    "imstb_textedit_getprevcharindex": ([STB_OBJ, "idx : i32"], "i32"),
    "stb_textedit_movewordleft": ([STB_OBJ, "idx : i32"], "i32"),
    "stb_textedit_movewordright": ([STB_OBJ, "idx : i32"], "i32"),
    "stb_textedit_movewordright_mac": ([STB_OBJ, "idx : i32"], "i32"),
    "stb_textedit_movewordright_win": ([STB_OBJ, "idx : i32"], "i32"),
    "stb_textedit_movelinestart": ([STB_OBJ, "state : ptr[mut STB_TexteditState]", "cursor : i32"], "i32"),
    "stb_textedit_movelineend": ([STB_OBJ, "state : ptr[mut STB_TexteditState]", "cursor : i32"], "i32"),
    "stb_textedit_deletechars": ([STB_OBJ, "pos : i32", "n : i32"], "void"),
    "stb_textedit_insertchars": ([STB_OBJ, "pos : i32", "new_text : u8[]"], "i32"),
}
# What a section's file has before its functions, of the port's own: macros upstream defines in a .cpp.
SECTION_EXTRA = {
    "widgets_input_text": """
/** stb_textedit's newline, and its keys: upstream's macros, the values imgui_widgets.cpp gives them. */
STB_TEXTEDIT_NEWLINE : u8 : '\\n'
STB_TEXTEDIT_K_LEFT :: 0x200000
STB_TEXTEDIT_K_RIGHT :: 0x200001
STB_TEXTEDIT_K_UP :: 0x200002
STB_TEXTEDIT_K_DOWN :: 0x200003
STB_TEXTEDIT_K_LINESTART :: 0x200004
STB_TEXTEDIT_K_LINEEND :: 0x200005
STB_TEXTEDIT_K_TEXTSTART :: 0x200006
STB_TEXTEDIT_K_TEXTEND :: 0x200007
STB_TEXTEDIT_K_DELETE :: 0x200008
STB_TEXTEDIT_K_BACKSPACE :: 0x200009
STB_TEXTEDIT_K_UNDO :: 0x20000A
STB_TEXTEDIT_K_REDO :: 0x20000B
STB_TEXTEDIT_K_WORDLEFT :: 0x20000C
STB_TEXTEDIT_K_WORDRIGHT :: 0x20000D
STB_TEXTEDIT_K_PGUP :: 0x20000E
STB_TEXTEDIT_K_PGDOWN :: 0x20000F
STB_TEXTEDIT_K_SHIFT :: 0x400000
""",
}
# The port's own declarations of what upstream has in C++ or C's headers: emitted first in their file.
PREAMBLE = {
    "api": """
/** ImVec2: a point or a size, in pixels; x and y. Its arithmetic and swizzles are Hemera's own. */
ImVec2 :: alias f32[2]

/** ImVec4: a clip rectangle (x1, y1, x2, y2), or a colour (r, g, b, a) from 0 to 1. */
ImVec4 :: alias f32[4]

/** IM_COL32: a colour packed as upstream packs it, each channel from 0 to 255. */
im_col32 :: fn(r : u32, g : u32, b : u32, a : u32) -> u32 {
    return (a << IM_COL32_A_SHIFT) | (b << IM_COL32_B_SHIFT) | (g << IM_COL32_G_SHIFT) | (r << IM_COL32_R_SHIFT)
}
""",
    "internal": """
/** ImVec2ih: a 2D vector of 16-bit integers, used to save settings compactly. */
ImVec2ih :: alias i16[2]

/** C's float.h and limits.h values upstream uses. */
FLT_MAX : f32 : 3.40282347e38
FLT_MIN : f32 : 1.17549435e-38
INT_MAX : i32 : 0x7FFFFFFF
INT_MIN : i32 : -0x7FFFFFFF - 1
UINT_MAX : u32 : 0xFFFFFFFF

/**
 * The body of a function not ported yet: it ends the program, through the context's assertion handler, saying which.
 * The port's own; README.md, Writing the Code.
 *
 * @param upstream What isn't ported, as upstream names it and why it stops, like "ImGui::BeginPopup isn't ported".
 * @param location Where it was called from, the stub; the caller's location by default.
 */
not_ported :: fn(upstream : string, location := #caller_location) #never_returns {
    runtime.assert(false, upstream, location)
    intrinsics.trap()
}
""",
}
BY_VALUE = {"ImVec2", "ImVec4", "ImRect", "ImVec2ih", "ImVec1", "ImTextureRef"}
# Types the port has otherwise, so their declarations aren't generated.
SKIP_TYPES = {"ImVec2", "ImVec4", "ImVector", "ImSpan", "ImVec2ih", "ImNewWrapper", "ImGuiMemAllocFunc",
              "ImGuiMemFreeFunc", "stbtt_fontinfo", "stbrp_node", "stbrp_context", "ImS8", "ImU8", "ImS16", "ImU16", "ImS32", "ImU32", "ImS64", "ImU64", "ImWchar",
              "ImWchar16", "ImWchar32", "ImGuiTestEngine"}
# Upstream's helpers that Hemera or std has (README, Writing the Code), and what isn't ported.
SKIP_FUNCTIONS = {"ImMin", "ImMax", "ImClamp", "ImLerp", "ImSwap", "ImSqrt", "ImFabs", "ImFmod", "ImCos", "ImSin",
                  "ImAcos", "ImAtan2", "ImAtof", "ImCeil", "ImPow", "ImLog", "ImAbs", "ImRsqrt", "ImStrlen",
                  "ImFormatString", "ImFormatStringV", "ImIsFloatAboveGuaranteedIntegerPrecision", "ImExp",
                  "ImGui::SetAllocatorFunctions", "ImGui::GetAllocatorFunctions", "ImGui::MemAlloc",
                  "ImGui::MemFree", "ImGui::GetCurrentContext", "ImGui::SetCurrentContext",
                  "ImGui::DebugCheckVersionAndDataLayout", "MallocWrapper", "FreeWrapper", "operator new",
                  "operator delete"}

# Overloads, by name (Type::Name for a method) and clang type without spaces: the port's name for each, as README.md's
# Overloaded Functions table gives it, or MERGE for one merged into another (its uses go to the one kept).
MERGE = "MERGE"
OVERLOADS = {
    "BeginChild|bool(constchar*,constImVec2&,ImGuiChildFlags,ImGuiWindowFlags)": "begin_child",
    "BeginChild|bool(ImGuiID,constImVec2&,ImGuiChildFlags,ImGuiWindowFlags)": "begin_child_id",
    "CheckboxFlags|bool(constchar*,int*,int)": "checkbox_flags",
    "CheckboxFlags|bool(constchar*,unsignedint*,unsignedint)": MERGE,
    "CheckboxFlags|bool(constchar*,ImS64*,ImS64)": MERGE,
    "CheckboxFlags|bool(constchar*,ImU64*,ImU64)": MERGE,
    "CollapsingHeader|bool(constchar*,ImGuiTreeNodeFlags)": "collapsing_header",
    "CollapsingHeader|bool(constchar*,bool*,ImGuiTreeNodeFlags)": "collapsing_header_bool_ptr",
    "Combo|bool(constchar*,int*,constchar*,int)": "combo",
    "Combo|bool(constchar*,int*,constchar*const*,int,int)": "combo_str_array",
    "Combo|bool(constchar*,int*,constchar*(*)(void*,int),void*,int,int)": "combo_fn",
    "ImDrawList::AddText|void(constImVec2&,ImU32,constchar*,constchar*)": "draw_list_add_text",
    "ImDrawList::AddText|void(ImFont*,float,constImVec2&,ImU32,constchar*,constchar*,float,constImVec4*)":
        "draw_list_add_text_font",
    "GetColorU32|ImU32(ImGuiCol,float)": "get_color_u32",
    "GetColorU32|ImU32(constImVec4&)": "get_color_u32_vec4",
    "GetColorU32|ImU32(ImU32,float)": "get_color_u32_u32",
    "GetForegroundDrawList|ImDrawList*(ImGuiViewport*)": "get_foreground_draw_list",
    "GetForegroundDrawList|ImDrawList*(ImGuiWindow*)": "get_foreground_draw_list_window",
    "GetID|ImGuiID(constchar*)": MERGE,
    "GetID|ImGuiID(constchar*,constchar*)": "get_id",
    "GetID|ImGuiID(constvoid*)": "get_id_ptr",
    "GetID|ImGuiID(int)": "get_id_int",
    "GetIDWithSeed|ImGuiID(constchar*,constchar*,ImGuiID)": "get_id_with_seed",
    "GetIDWithSeed|ImGuiID(int,ImGuiID)": "get_id_with_seed_int",
    "GetIO|ImGuiIO&()": MERGE,
    "GetIO|ImGuiIO&(ImGuiContext*)": "get_io",
    "GetPlatformIO|ImGuiPlatformIO&()": MERGE,
    "GetPlatformIO|ImGuiPlatformIO&(ImGuiContext*)": "get_platform_io",
    "GetKeyData|ImGuiKeyData*(ImGuiKey)": MERGE,
    "GetKeyData|ImGuiKeyData*(ImGuiContext*,ImGuiKey)": "get_key_data",
    "ImFloor|float(float)": "im_floor",
    "ImFloor|ImVec2(constImVec2&)": "im_floor_vec2",
    "ImTrunc|float(float)": "im_trunc",
    "ImTrunc|ImVec2(constImVec2&)": "im_trunc_vec2",
    "ImRoundSigned|float(float)": "im_round_signed",
    "ImRoundSigned|ImVec2(constImVec2&)": "im_round_signed_vec2",
    "ImLengthSqr|float(constImVec2&)": "im_length_sqr",
    "ImLengthSqr|float(constImVec4&)": "im_length_sqr_vec4",
    "ImIsPowerOfTwo|bool(int)": "im_is_power_of_two",
    "ImIsPowerOfTwo|bool(ImU64)": MERGE,
    "ImSign|float(float)": "im_sign",
    "ImSign|double(double)": MERGE,
    "ImMod|int(int,int)": MERGE, "ImMod|unsignedint(unsignedint,unsignedint)": MERGE,
    "ImMod|longlong(longlong,longlong)": MERGE, "ImMod|unsignedlonglong(unsignedlonglong,unsignedlonglong)": MERGE,
    "ImMod|float(float,float)": MERGE, "ImMod|double(double,double)": MERGE, "ImMod|T(T,T)": "im_mod",
    "ImLowerBound|ImGuiStoragePair*(ImGuiStoragePair*,ImGuiStoragePair*,ImGuiID)": "im_lower_bound",
    "ImLowerBound|int*(int*,int*,int)": "im_lower_bound_int",
    "ImTextCountUtf8BytesFromChar|int(unsignedint)": "im_text_count_utf8_bytes_from_char",
    "ImTextCountUtf8BytesFromChar|int(constchar*,constchar*)": "im_text_count_utf8_bytes_from_char_str",
    "IsKeyChordPressed|bool(ImGuiKeyChord)": "is_key_chord_pressed",
    "IsKeyChordPressed|bool(ImGuiKeyChord,ImGuiInputFlags,ImGuiID)": "is_key_chord_pressed_input_flags",
    "IsKeyDown|bool(ImGuiKey)": "is_key_down", "IsKeyDown|bool(ImGuiKey,ImGuiID)": "is_key_down_id",
    "IsKeyPressed|bool(ImGuiKey,bool)": "is_key_pressed",
    "IsKeyPressed|bool(ImGuiKey,ImGuiInputFlags,ImGuiID)": "is_key_pressed_input_flags",
    "IsKeyReleased|bool(ImGuiKey)": "is_key_released", "IsKeyReleased|bool(ImGuiKey,ImGuiID)": "is_key_released_id",
    "IsMouseClicked|bool(ImGuiMouseButton,bool)": "is_mouse_clicked",
    "IsMouseClicked|bool(ImGuiMouseButton,ImGuiInputFlags,ImGuiID)": "is_mouse_clicked_input_flags",
    "IsMouseDoubleClicked|bool(ImGuiMouseButton)": "is_mouse_double_clicked",
    "IsMouseDoubleClicked|bool(ImGuiMouseButton,ImGuiID)": "is_mouse_double_clicked_id",
    "IsMouseDown|bool(ImGuiMouseButton)": "is_mouse_down",
    "IsMouseDown|bool(ImGuiMouseButton,ImGuiID)": "is_mouse_down_id",
    "IsMouseReleased|bool(ImGuiMouseButton)": "is_mouse_released",
    "IsMouseReleased|bool(ImGuiMouseButton,ImGuiID)": "is_mouse_released_id",
    "IsPopupOpen|bool(constchar*,ImGuiPopupFlags)": "is_popup_open",
    "IsPopupOpen|bool(ImGuiID,ImGuiPopupFlags)": "is_popup_open_id",
    "IsRectVisible|bool(constImVec2&)": "is_rect_visible",
    "IsRectVisible|bool(constImVec2&,constImVec2&)": "is_rect_visible_vec2",
    "ItemSize|void(constImVec2&,float)": "item_size",
    "ItemSize|void(constImRect&,float)": "item_size_rect",
    "ListBox|bool(constchar*,int*,constchar*const*,int,int)": "list_box",
    "ListBox|bool(constchar*,int*,constchar*(*)(void*,int),void*,int,int)": "list_box_fn",
    "MarkIniSettingsDirty|void(ImGuiWindow*)": "mark_ini_settings_dirty",
    "MarkIniSettingsDirty|void()": "mark_ini_settings_dirty_none",
    "MenuItem|bool(constchar*,constchar*,bool,bool)": "menu_item",
    "MenuItem|bool(constchar*,constchar*,bool*,bool)": "menu_item_bool_ptr",
    "OpenPopup|bool(constchar*,ImGuiPopupFlags)": "open_popup",
    "OpenPopup|bool(ImGuiID,ImGuiPopupFlags)": "open_popup_id",
    "PlotHistogram|void(constchar*,constfloat*,int,int,constchar*,float,float,ImVec2,int)": "plot_histogram",
    "PlotHistogram|void(constchar*,float(*)(void*,int),void*,int,int,constchar*,float,float,ImVec2)":
        "plot_histogram_fn",
    "PlotLines|void(constchar*,constfloat*,int,int,constchar*,float,float,ImVec2,int)": "plot_lines",
    "PlotLines|void(constchar*,float(*)(void*,int),void*,int,int,constchar*,float,float,ImVec2)": "plot_lines_fn",
    "PushID|void(constchar*)": MERGE, "PushID|void(constchar*,constchar*)": "push_id",
    "PushID|void(constvoid*)": "push_id_ptr", "PushID|void(int)": "push_id_int",
    "PushStyleColor|void(ImGuiCol,constImVec4&)": "push_style_color",
    "PushStyleColor|void(ImGuiCol,ImU32)": "push_style_color_u32",
    "PushStyleVar|void(ImGuiStyleVar,constImVec2&)": "push_style_var",
    "PushStyleVar|void(ImGuiStyleVar,float)": "push_style_var_float",
    "RadioButton|bool(constchar*,int*,int)": "radio_button",
    "RadioButton|bool(constchar*,bool)": "radio_button_bool",
    "ImRect::Add|void(constImVec2&)": "rect_add", "ImRect::Add|void(constImRect&)": "rect_add_rect",
    "ImRect::Contains|bool(constImVec2&)const": "rect_contains",
    "ImRect::Contains|bool(constImRect&)const": "rect_contains_rect",
    "ImRect::Expand|void(constfloat)": "rect_expand", "ImRect::Expand|void(constImVec2&)": "rect_expand_vec2",
    "Selectable|bool(constchar*,bool,ImGuiSelectableFlags,constImVec2&)": "selectable",
    "Selectable|bool(constchar*,bool*,ImGuiSelectableFlags,constImVec2&)": "selectable_bool_ptr",
    "SetItemKeyOwner|bool(ImGuiKey)": "set_item_key_owner",
    "SetItemKeyOwner|bool(ImGuiKey,ImGuiInputFlags)": "set_item_key_owner_input_flags",
    "SetScrollX|void(float)": "set_scroll_x", "SetScrollX|void(ImGuiWindow*,float)": "set_scroll_x_window",
    "SetScrollY|void(float)": "set_scroll_y", "SetScrollY|void(ImGuiWindow*,float)": "set_scroll_y_window",
    "SetScrollFromPosX|void(float,float)": "set_scroll_from_pos_x",
    "SetScrollFromPosX|void(ImGuiWindow*,float,float)": "set_scroll_from_pos_x_window",
    "SetScrollFromPosY|void(float,float)": "set_scroll_from_pos_y",
    "SetScrollFromPosY|void(ImGuiWindow*,float,float)": "set_scroll_from_pos_y_window",
    "SetWindowCollapsed|void(bool,ImGuiCond)": "set_window_collapsed",
    "SetWindowCollapsed|void(constchar*,bool,ImGuiCond)": "set_window_collapsed_str",
    "SetWindowCollapsed|void(ImGuiWindow*,bool,ImGuiCond)": "set_window_collapsed_window",
    "SetWindowFocus|void()": "set_window_focus", "SetWindowFocus|void(constchar*)": "set_window_focus_str",
    "SetWindowPos|void(constImVec2&,ImGuiCond)": "set_window_pos",
    "SetWindowPos|void(constchar*,constImVec2&,ImGuiCond)": "set_window_pos_str",
    "SetWindowPos|void(ImGuiWindow*,constImVec2&,ImGuiCond)": "set_window_pos_window",
    "SetWindowSize|void(constImVec2&,ImGuiCond)": "set_window_size",
    "SetWindowSize|void(constchar*,constImVec2&,ImGuiCond)": "set_window_size_str",
    "SetWindowSize|void(ImGuiWindow*,constImVec2&,ImGuiCond)": "set_window_size_window",
    "Shortcut|bool(ImGuiKeyChord,ImGuiInputFlags)": "shortcut",
    "Shortcut|bool(ImGuiKeyChord,ImGuiInputFlags,ImGuiID)": "shortcut_id",
    "TabBarQueueFocus|void(ImGuiTabBar*,ImGuiTabItem*)": "tab_bar_queue_focus",
    "TabBarQueueFocus|void(ImGuiTabBar*,constchar*)": "tab_bar_queue_focus_str",
    "TabItemCalcSize|ImVec2(constchar*,bool)": "tab_item_calc_size",
    "TabItemCalcSize|ImVec2(ImGuiWindow*)": "tab_item_calc_size_window",
    "TableGcCompactTransientBuffers|void(ImGuiTable*)": "table_gc_compact_transient_buffers",
    "TableGcCompactTransientBuffers|void(ImGuiTableTempData*)": "table_gc_compact_transient_buffers_table_temp_data",
    "TableGetColumnName|constchar*(int)": "table_get_column_name",
    "TableGetColumnName|constchar*(constImGuiTable*,int)": "table_get_column_name_table",
    "TreeNode|bool(constchar*)": "tree_node", "TreeNode|bool(constchar*,constchar*,...)": "tree_node_str",
    "TreeNode|bool(constvoid*,constchar*,...)": "tree_node_ptr",
    "TreeNodeEx|bool(constchar*,ImGuiTreeNodeFlags)": "tree_node_ex",
    "TreeNodeEx|bool(constchar*,ImGuiTreeNodeFlags,constchar*,...)": "tree_node_ex_str",
    "TreeNodeEx|bool(constvoid*,ImGuiTreeNodeFlags,constchar*,...)": "tree_node_ex_ptr",
    "TreePush|void(constchar*)": "tree_push", "TreePush|void(constvoid*)": "tree_push_ptr",
    "Value|void(constchar*,bool)": "value", "Value|void(constchar*,int)": "value_int",
    "Value|void(constchar*,unsignedint)": MERGE, "Value|void(constchar*,float,constchar*)": "value_float",
    "ImGuiWindow::GetID|ImGuiID(constchar*,constchar*)": "window_get_id",
    "ImGuiWindow::GetID|ImGuiID(constvoid*)": "window_get_id_ptr",
    "ImGuiWindow::GetID|ImGuiID(int)": "window_get_id_int",
}

report = collections.defaultdict(list)
text_cache = {}


def source(name):
    """Upstream's file as bytes: clang's offsets count bytes."""
    if name not in text_cache:
        with open(os.path.join(UPSTREAM, name), "rb") as f:
            text_cache[name] = f.read()
    return text_cache[name]


def line_of(name, offset):
    return source(name).count(b"\n", 0, offset) + 1


def offset_of(loc):
    """A location's offset in its file: the expansion's, for one in a macro."""
    if loc is None:
        return None
    if "expansionLoc" in loc:
        return loc["expansionLoc"].get("offset")
    return loc.get("offset")


def token_len(loc):
    if "expansionLoc" in loc:
        return loc["expansionLoc"].get("tokLen", 0)
    return loc.get("tokLen", 0)


def span(node):
    rng = node.get("range", {})
    begin = offset_of(rng.get("begin"))
    end = offset_of(rng.get("end"))
    if begin is None or end is None:
        return None
    return begin, end + token_len(rng["end"])


def text_of(name, node):
    s = span(node)
    if s is None:
        return None
    return source(name)[s[0]:s[1]].decode("utf-8", "replace")


def snake(name):
    name = name.lstrip("_")
    s = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", name)
    s = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1_\2", s)
    s = re.sub(r"_+", "_", s)
    return s.lower()


def safe(name):
    return name + "_" if name in KEYWORDS else name


def short_type(name):
    """A type's name in a method's: snake case without Im or ImGui."""
    if name.startswith("ImGui"):
        name = name[5:]
    elif name.startswith("Im"):
        name = name[2:]
    return snake(name)


def comment_text(text):
    return text.replace("*/", "* /").replace("/*", "/ *")


def leading_comments(file, offset):
    """The // lines right above offset, without a blank line between, as text without the slashes."""
    data = source(file)
    start = data.rfind(b"\n", 0, offset) + 1
    lines = []
    while start > 0:
        prev = data.rfind(b"\n", 0, start - 1) + 1
        line = data[prev:start - 1].decode("utf-8", "replace").strip()
        if line.startswith("//"):
            lines.append(line[2:].strip())
            start = prev
        else:
            break
    lines.reverse()
    return [l for l in lines if not re.fullmatch(r"-+", l) and "[SECTION]" not in l]


def trailing_comment(file, end):
    data = source(file)
    stop = data.find(b"\n", end)
    rest = data[end:stop].decode("utf-8", "replace")
    found = rest.find("//")
    if found < 0:
        return None
    text = rest[found + 2:].strip()
    return text or None


def block_comment(lines, indent=""):
    lines = [comment_text(l) for l in lines if l]
    if not lines:
        return ""
    if len(lines) == 1:
        return f"{indent}// {lines[0]}\n"
    return indent + "/*\n" + "".join(f"{indent} * {l}\n" for l in lines) + indent + " */\n"


def doc_comment(lines, indent=""):
    lines = [comment_text(l) for l in lines if l]
    if not lines:
        return ""
    if len(lines) == 1:
        return f"{indent}/** {lines[0]} */\n"
    return indent + "/**\n" + "".join(f"{indent} * {l}\n" for l in lines) + indent + " */\n"


# ---------------------------------------------------------------------------------------------------------------
# What's declared: enums, flags, typedefs, records, functions, across the four translation units.

enum_of_typedef = {}     # "ImGuiCol" -> enum decl node, for typedef'd enums
enum_members = {}        # constant name -> (hemera enum name, member name), for enums (not flags)
flag_types = set()       # Hemera names of flags types
flag_constants = set()
int_constants = set()    # constant names: macros, _COUNT and the like
enum_names = set()
all_records = {}         # record name -> node (definition)
typedef_names = set()


def is_flags_enum(name):
    base = name.rstrip("_")
    if base.endswith("Private"):
        base = base[: -len("Private")]
    return base.endswith("Flags") or base in ("ImGuiKeyChord",)


def enum_hemera_name(node):
    """The name an enum gets: its typedef's (ImGuiCol_ -> ImGuiCol), or its own."""
    name = node.get("name", "")
    base = name[:-1] if name.endswith("_") else name
    if base.endswith("Private"):
        base = base[: -len("Private")]
    return base


def load():
    nodes = []
    seen = set()
    for tu in TUS:
        with open(os.path.join(AST, tu + ".min.json"), encoding="utf-8") as f:
            for node in json.load(f):
                f_name = node["_file"]
                # Headers come in every unit: keep each declaration once, by file and offset.
                s = span(node)
                key = (f_name, s, node.get("kind"), node.get("name"))
                if f_name.endswith(".h") and key in seen:
                    continue
                seen.add(key)
                node["_tu"] = tu
                nodes.append(node)
    return nodes


NODES = load()

for node in NODES:
    kind = node.get("kind")
    if kind == "EnumDecl" and node.get("inner"):
        name = enum_hemera_name(node)
        if is_flags_enum(node.get("name", "")):
            flag_types.add(name)
            for member in node["inner"]:
                if member.get("kind") == "EnumConstantDecl":
                    flag_constants.add(member["name"])
        else:
            enum_names.add(name)
    elif kind == "TypedefDecl":
        typedef_names.add(node["name"])
    elif kind == "CXXRecordDecl" and node.get("completeDefinition") and node.get("name"):
        all_records[node["name"]] = node
    elif kind == "ClassTemplateDecl":
        for inner in node.get("inner", []):
            if inner.get("kind") == "CXXRecordDecl" and inner.get("completeDefinition"):
                all_records[inner["name"]] = inner

for name in list(typedef_names):
    if name.endswith("Flags") or name == "ImGuiKeyChord":
        flag_types.add(name)

# Enum members, with the enum they're in; and the members that become constants instead.
ENUM_LAYOUT = {}  # hemera enum name -> list of (member, value, doc, source node)
ENUM_CONSTANTS = {}  # hemera enum name -> list of (constant name, value text, doc)


def member_value(member):
    for inner in member.get("inner", []):
        if inner.get("kind") == "ConstantExpr" and "value" in inner:
            return int(inner["value"])
    return None


def plan_enums():
    for node in NODES:
        if node.get("kind") != "EnumDecl" or not node.get("inner") or is_flags_enum(node.get("name", "")):
            continue
        name = enum_hemera_name(node)
        prefix = name + "_"
        members = ENUM_LAYOUT.setdefault(name, [])
        constants = ENUM_CONSTANTS.setdefault(name, [])
        values = {m[1]: m[0] for m in members}
        last = members[-1][1] if members else -1
        for member in node["inner"]:
            if member.get("kind") != "EnumConstantDecl":
                continue
            full = member["name"]
            value = member_value(member)
            if value is None:
                value = last + 1
            doc = trailing_comment(node["_file"], span(member)[1]) if span(member) else None
            if not full.startswith(prefix):
                # Members of another prefix, like ImGuiKey's ImGuiMod_ ones: constants of the chord type.
                constants.append((full, value, doc, "other"))
                continue
            short = full[len(prefix):]
            if short == "COUNT" or short.endswith("_COUNT") or short.endswith("_BEGIN") or short.endswith("_END") \
                    or short.endswith("_") or value in values:
                constants.append((full, value, doc, "marker"))
                int_constants.add(full)
                continue
            if short[0].isdigit():
                short = re.sub(r"^Im(Gui)?", "", name) + short
            members.append((short, value, doc, full))
            values[value] = short
            enum_members[full] = (name, short)
            last = value
    # Hemera's enums are backed by unsigned integers: a member upstream gives -1, its None, comes after the rest.
    for name, members in ENUM_LAYOUT.items():
        top = max([m[1] for m in members if m[1] >= 0] + [-1])
        for i, (short, value, doc, full) in enumerate(members):
            if value < 0:
                top += 1
                note = f"Upstream: {value}; Hemera's enums are unsigned, so it's after the rest."
                members[i] = (short, top, (doc + ". " if doc else "") + note, full)
        members.sort(key=lambda m: m[1])


plan_enums()

# ---------------------------------------------------------------------------------------------------------------
# Types.


def split_template_args(text):
    args, depth, cur = [], 0, ""
    for ch in text:
        if ch == "<":
            depth += 1
        elif ch == ">":
            depth -= 1
        if ch == "," and depth == 0:
            args.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        args.append(cur.strip())
    return args


def element(t):
    """A type as an array's element: an optional one written out, `Optional[ptr[mut T]][2]`, as an array needs."""
    return f"Optional[{t[:-1]}]" if t.endswith("?") else t


def map_type(qt, where="field", optional=None):
    """
    A clang type as Hemera's. where is field, param or return; optional says whether a pointer may be null
    (None: the default for where).
    """
    qt = qt.strip()
    qt = re.sub(r"__attribute__\(\(\w+\)\)", "", qt).strip()
    qt = re.sub(r"\bstruct |\bunion |\benum ", "", qt)
    qt = re.sub(r"\*\s*const\b", "*", qt).strip()
    if re.sub(r"\s+", "", qt) in ("constchar**", "constchar*const*"):
        return "string[]"
    # Function pointers: R (*)(A, B)
    m = re.fullmatch(r"(.*?)\s*\(\*\)\((.*)\)", qt)
    if m:
        ret = map_type(m.group(1), "return", optional=False)
        args = [a for a in split_template_args(m.group(2)) if a and a != "void"]
        params = ", ".join(f"a{i} : {map_type(a, 'param')}" for i, a in enumerate(args))
        r = "" if ret == "void" else f" -> {ret}"
        t = f"(fn({params}){r})"
        return t + "?" if where != "param" or optional else t
    # Arrays
    m = re.fullmatch(r"(.*?)\s*\[(\w*)\]", qt)
    if m:
        return f"{element(map_type(m.group(1), 'field'))}[{m.group(2)}]"
    const = qt.startswith("const ")
    if const:
        qt = qt[6:].strip()
    if qt.endswith("&"):
        inner = qt[:-1].strip()
        if inner.startswith("const "):
            inner, const = inner[6:].strip(), True
        if const and inner in BY_VALUE:
            return map_type(inner, where)
        target = map_type(inner, "field", optional=False)
        return f"ptr[{target}]" if const else f"ptr[mut {target}]"
    if qt.endswith("*"):
        inner = qt[:-1].strip()
        inner_const = inner.startswith("const ") or const
        inner = inner[6:].strip() if inner.startswith("const ") else inner
        if inner.endswith(" const"):
            inner, inner_const = inner[:-6].strip(), True
        if inner == "char":
            return "string" if inner_const else "u8[]"
        if inner == "void":
            return "rawptr"
        target = map_type(inner, "field", optional=False)
        nullable = optional if optional is not None else where in ("field", "return")
        t = f"ptr[{target}]" if inner_const else f"ptr[mut {target}]"
        return t + "?" if nullable else t
    if qt.endswith(" const"):
        qt = qt[:-6].strip()
    m = re.fullmatch(r"(\w+)<(.*)>", qt)
    if m:
        base, args = m.group(1), split_template_args(m.group(2))
        if base == "ImVector":
            return f"{map_type(args[0], 'field', optional=False)}[..]"
        if base == "ImSmallStack_" and len(args) == 2:
            args.append("ImU16")
        if base == "ImSpan":
            return f"{map_type(args[0], 'field', optional=False)}[]"
        mapped = [map_type(a, "field", optional=False) if not re.fullmatch(r"[-\w ]+", a) or a in all_records
                  or a in BASIC or a in typedef_names else translate_expr(a) or a for a in args]
        return f"{base}[{', '.join(mapped)}]"
    if qt in BASIC:
        return BASIC[qt]
    if "(anonymous" in qt:
        return "ANONYMOUS"
    if "::" in qt:
        return qt.split("::")[-1]
    return qt


# ---------------------------------------------------------------------------------------------------------------
# Expressions: defaults, initial values, constants.

KNOWN_NAMES = {"FLT_MAX", "FLT_MIN", "IM_PI", "INT_MAX", "INT_MIN", "UINT_MAX", "true", "false"}


def convert_format(text):
    """A printf format string as Hemera's (README, Writing the Code)."""
    out = ""
    i = 0
    while i < len(text):
        ch = text[i]
        if ch != "%":
            out += ch
            i += 1
            continue
        m = re.match(r"%([-+ #0]*)(\d*)(?:\.(\d+))?(hh|h|ll|l|z)?([diouxXeEfFgGcsp%])", text[i:])
        if not m:
            out += ch
            i += 1
            continue
        flags, width, precision, _, kind = m.groups()
        i += m.end()
        if kind == "%":
            out += "%%"
            continue
        opts = ""
        if "-" in flags:
            opts += "<"
        if "+" in flags:
            opts += "+"
        if "#" in flags:
            opts += "#"
        if "0" in flags:
            opts += "0"
        opts += width or ""
        if precision is not None:
            opts += "." + precision
        elif kind in "fF":
            opts += ".6"
        if kind in "xXob":
            opts += kind
        nxt = text[i] if i < len(text) else ""
        if opts:
            out += "%{" + opts + "}"
        elif nxt.isdigit() or nxt == "{":
            out += "%{}"
        else:
            out += "%"
    return out


def translate_expr(text, expected=None, is_format=False):
    """C++ source of a constant expression as Hemera's, or None when it isn't one this knows."""
    if text is None:
        return None
    t = text.strip()
    t = re.sub(r"//.*", "", t).strip()
    if t in ("NULL", "nullptr"):
        return "null"
    if t.startswith('"'):
        if not re.fullmatch(r'"(?:[^"\\]|\\.)*"', t):
            return None
        return convert_format(t) if is_format else t
    t = re.sub(r"\(\s*(float|int|unsigned int|double|Im[A-Za-z0-9]+)\s*\)\s*(-?[\w.]+)",
               lambda m: f"cast[{BASIC.get(m.group(1), m.group(1))}]({m.group(2)})", t)
    t = re.sub(r"^\((cast\[\w+\]\([^()]*\))\)$", r"\1", t)
    t = re.sub(r"(?<![\w.])(\d+\.\d*|\.\d+|\d+)([eE][-+]?\d+)?[fF]\b",
               lambda m: (("0" + m.group(1)) if m.group(1).startswith(".") else
                          (m.group(1) + "0" if m.group(1).endswith(".") else m.group(1))) + (m.group(2) or ""), t)
    t = re.sub(r"(?<![\w.])(\d+\.\d*)(?![\w.])", lambda m: m.group(1) + "0" if m.group(1).endswith(".") else m.group(1), t)
    t = re.sub(r"\b(\d+)[uU][lL]{0,2}\b", r"\1", t)
    t = re.sub(r"\bImVec[24]\(\s*\)", lambda m: "f32.[0, 0]" if "2" in m.group(0) else "f32.[0, 0, 0, 0]", t)
    t = re.sub(r"\bImVec[24]\(", "f32.[", t)
    t = re.sub(r"\bIM_COL32\(", "im_col32(", t)
    # Brackets after f32.[ close with ] rather than ).
    out, stack = "", []
    i = 0
    while i < len(t):
        if t.startswith("f32.[", i):
            out += "f32.["
            stack.append("]")
            i += 5
            continue
        ch = t[i]
        if ch == "(":
            stack.append(")")
        elif ch == ")":
            ch = stack.pop() if stack else ")"
        out += ch
        i += 1
    t = out

    def name(m):
        word = m.group(0)
        if word in enum_members:
            enum, member = enum_members[word]
            return "." + member if expected == enum else f"{enum}.{member}"
        return word

    t = re.sub(r"\b[A-Za-z_]\w*\b", name, t)
    for word in re.findall(r"(?<![.\w])[A-Za-z_]\w*\b", t):
        if word in ("f32", "cast", "im_col32", "null", "true", "false", "u32", "i32", "f64", "u8", "i8", "u16", "i16", "u64", "i64") or word in typedef_names or word in flag_types:
            continue
        if word in flag_constants or word in int_constants or word in KNOWN_NAMES or word in MACRO_NAMES:
            continue
        if word in enum_names:
            continue
        return None
    if re.search(r"::|->|\?|sizeof|'", t):
        return None
    return t


# ---------------------------------------------------------------------------------------------------------------
# Macros: the object-like ones whose values are constants become constants; the rest are listed in place.

MACRO_NAMES = set()
MACROS = []  # (file, offset, name, params or None, value text)


def live_macros():
    """The macros as clang ends up with them (`clang++ -E -dM`, in AST/macros.txt): one of each, the live branch's."""
    live = {}
    path = os.path.join(AST, "macros.txt")
    for line in open(path, encoding="utf-8", errors="replace"):
        m = re.match(r"#define (\w+)(\([^)]*\))? ?(.*)", line.rstrip("\n"))
        if m:
            live[m.group(1)] = re.sub(r"\s+", "", m.group(3))
    return live


LIVE = live_macros()


def scan_macros():
    done = set()
    for header in ("imgui.h", "imgui_internal.h"):
        data = source(header).decode("utf-8", "replace")
        offset = 0
        depth_skip = 0
        for line in data.split("\n"):
            raw = line
            stripped = line.strip()
            m = re.match(r"#\s*define\s+(\w+)(\(([^)]*)\))?\s*(.*)", stripped)
            if m:
                name, params, value = m.group(1), m.group(3), m.group(4)
                value = re.sub(r"//.*", "", value).strip()
                if not (name.startswith("IMGUI_") or name in ("IM_ASSERT", "IM_UNUSED", "IM_FMTARGS", "IM_FMTLIST",
                        "IM_MSVC_RUNTIME_CHECKS_OFF", "IM_MSVC_RUNTIME_CHECKS_RESTORE", "IM_STATIC_ASSERT",
                        "IM_ARRAYSIZE", "IM_OFFSETOF", "IM_NEW", "IM_DELETE", "IM_ALLOC", "IM_FREE", "IM_PLACEMENT_NEW",
                        "IM_NEWLINE", "IM_TABSIZE", "IM_STRINGIFY", "IM_STRINGIFY_HELPER", "IMSTB_TEXTEDIT_STRING",
                        "IMSTB_TEXTEDIT_CHARTYPE",
                        "IM_COL32")) and not name.endswith("_H") \
                        and not name.startswith("IMGUI_TEST_ENGINE") and not name.startswith("_") \
                        and name not in done and LIVE.get(name) == re.sub(r"\s+", "", m.group(4).split("//")[0]):
                    done.add(name)
                    MACROS.append((header, offset + raw.find("#"), name, params, value))
                    if params is None:
                        MACRO_NAMES.add(name)
            offset += len(raw.encode("utf-8")) + 1


scan_macros()

# ---------------------------------------------------------------------------------------------------------------
# Which functions read the context: a fixed point over the call graph.

uses_g = {}
calls = collections.defaultdict(set)
takes_ctx = set()


def qualified(node, parent=None):
    name = node.get("name", "")
    if parent:
        return f"{parent}::{name}"
    if node.get("_namespace"):
        return f"{node['_namespace']}::{name}"
    return name


def fkey(qname, qt):
    return qname + "|" + re.sub(r"\s+", "", qt)


def walk_body(node, out_refs, out_member_refs):
    stack = [node]
    while stack:
        cur = stack.pop()
        if not isinstance(cur, dict):
            continue
        k = cur.get("kind")
        if k == "DeclRefExpr":
            ref = cur.get("referencedDecl", {})
            if ref.get("kind") == "VarDecl" and ref.get("name") == "GImGui":
                out_refs.add("GImGui")
            elif ref.get("kind") in ("FunctionDecl", "CXXMethodDecl"):
                out_refs.add(ref.get("name", "") + "|" + re.sub(r"\s+", "", ref.get("type", {}).get("qualType", "")))
        elif k == "MemberExpr":
            out_member_refs.add(cur.get("referencedMemberDecl"))
        stack.extend(cur.get("inner", []))


FUNCTIONS = []  # dicts: node, file, qname, parent record (or None), template params, kind
RECORD_TEMPLATES = {}  # a template record's name -> its template parameters
method_ids = {}  # per TU: id -> unqualified key


def collect_functions():
    def visit(node, parent=None, template=None, file=None, tu=None):
        kind = node.get("kind")
        file = file or node.get("_file")
        tu = tu or node.get("_tu")
        if kind in ("FunctionDecl", "CXXMethodDecl", "CXXConstructorDecl", "CXXDestructorDecl"):
            if node.get("isImplicit"):
                return
            parent_name = parent
            if not parent_name and kind != "FunctionDecl":
                # An out-of-line definition, like ImDrawList::AddLine: its parent is in the text before the name.
                txt = text_of(file, node) or ""
                m = re.search(r"(\w+)(?:<[^>]*>)?::~?" + re.escape(node.get("name", "").lstrip("~")) + r"\s*\(", txt)
                parent_name = m.group(1) if m else None
            entry = {"node": node, "file": file, "tu": tu, "parent": parent_name, "template": template,
                     "kind": kind, "qname": qualified(node, parent_name)}
            FUNCTIONS.append(entry)
            method_ids[(tu, node.get("id"))] = node.get("name", "") + "|" + re.sub(
                r"\s+", "", node.get("type", {}).get("qualType", ""))
        elif kind == "FunctionTemplateDecl":
            params = [i for i in node.get("inner", []) if i.get("kind", "") in ("TemplateTypeParmDecl", "NonTypeTemplateParmDecl")]
            # The first function is the template; those after it are its instantiations.
            for inner in node.get("inner", []):
                if inner.get("kind") in ("FunctionDecl", "CXXMethodDecl"):
                    inner.setdefault("_namespace", node.get("_namespace"))
                    visit(inner, parent, (template or []) + params, file, tu)
                    break
        elif kind == "CXXRecordDecl":
            for inner in node.get("inner", []):
                if inner.get("kind") in ("CXXRecordDecl",) and inner.get("name") == node.get("name"):
                    continue
                visit(inner, node.get("name") or parent, template, file, tu)
        elif kind == "ClassTemplateDecl":
            params = [i for i in node.get("inner", []) if i.get("kind", "") in ("TemplateTypeParmDecl", "NonTypeTemplateParmDecl")]
            RECORD_TEMPLATES[node.get("name")] = params
            for inner in node.get("inner", []):
                if inner.get("kind") == "CXXRecordDecl":
                    visit(inner, None, params, file, tu)

    for node in NODES:
        visit(node)


collect_functions()


def body_of(node):
    for inner in node.get("inner", []):
        if inner.get("kind") == "CompoundStmt":
            return inner
    return None


def compute_uses_g():
    direct = {}
    graph = collections.defaultdict(set)
    for f in FUNCTIONS:
        node = f["node"]
        key = node.get("name", "") + "|" + re.sub(r"\s+", "", node.get("type", {}).get("qualType", ""))
        params = [p for p in node.get("inner", []) if p.get("kind") == "ParmVarDecl"]
        if params and re.sub(r"\s+", "", params[0].get("type", {}).get("qualType", "")) == "ImGuiContext*":
            takes_ctx.add(key)
        body = body_of(node)
        if body is None:
            continue
        refs, members = set(), set()
        walk_body(body, refs, members)
        if "GImGui" in refs:
            direct[key] = True
        for r in refs:
            if r != "GImGui":
                graph[key].add(r)
        for m in members:
            if (f["tu"], m) in method_ids:
                graph[key].add(method_ids[(f["tu"], m)])
    result = set(k for k in direct)
    changed = True
    while changed:
        changed = False
        for key, callees in graph.items():
            if key in result:
                continue
            if any(c in result and c not in takes_ctx for c in callees):
                result.add(key)
                changed = True
    return result


NEEDS_G = compute_uses_g()

# ---------------------------------------------------------------------------------------------------------------
# Function names, signatures and stubs.


def params_of(node):
    return [p for p in node.get("inner", []) if p.get("kind") == "ParmVarDecl"]


def declaration_for(entry):
    """The declaration with the defaults: the header's, for a definition in a .cpp."""
    return DECLS.get(fkey(entry["qname"], entry["node"].get("type", {}).get("qualType", "")), entry)


DECLS = {}
for f in FUNCTIONS:
    k = fkey(f["qname"], f["node"].get("type", {}).get("qualType", ""))
    if f["file"].endswith(".h") and (k not in DECLS or any("init" in p for p in params_of(f["node"]))):
        DECLS[k] = f


def port_name(entry):
    node = entry["node"]
    name = node.get("name", "")
    parent = entry["parent"]
    key = ((parent + "::") if parent else "") + name + "|" + re.sub(r"\s+", "", node.get("type", {}).get("qualType", ""))
    if name in RENAMES:
        return RENAMES[name]
    if key in OVERLOADS:
        return OVERLOADS[key]
    if name.startswith("_") and parent and any(
            f["parent"] == parent and f["node"].get("name") == name[1:] for f in FUNCTIONS):
        return short_type(parent) + "_" + snake(name) + "_internal"
    if entry["kind"] == "CXXConstructorDecl":
        return "make_" + snake(re.sub(r"^Im(Gui)?", "", parent or name))
    if entry["kind"] == "CXXDestructorDecl":
        return "free_" + snake(re.sub(r"^Im(Gui)?", "", parent or name.lstrip("~")))
    if parent and entry["kind"] == "CXXMethodDecl":
        return short_type(parent) + "_" + snake(name)
    if name.startswith("Im"):
        return "im_" + snake(name[2:])
    return snake(name)


def signature(entry):
    """The parameter list and result of a function, as Hemera's; None when it's a V (va_list) function."""
    node = entry["node"]
    decl = declaration_for(entry)
    dnode = decl["node"]
    dfile = decl["file"]
    qt = node.get("type", {}).get("qualType", "")
    variadic = qt.rstrip().endswith("...)") or ", ...)" in qt
    params = params_of(dnode)
    if any("va_list" in p.get("type", {}).get("qualType", "") for p in params):
        return None
    out = []
    key = node.get("name", "") + "|" + re.sub(r"\s+", "", qt)
    has_ctx = params and re.sub(r"\s+", "", params[0].get("type", {}).get("qualType", "")) == "ImGuiContext*"
    if key in NEEDS_G and not has_ctx:
        out.append("g : ptr[mut ImGuiContext]")
    parent = entry["parent"]
    if parent and entry["kind"] == "CXXMethodDecl" and not node.get("storageClass") == "static":
        const = qt.rstrip().endswith("const")
        self_name = safe(short_type(parent))
        if any(snake(p.get("name", "")) == self_name for p in params):
            self_name += "_self"
        tparams = ""
        if parent in RECORD_TEMPLATES:
            tparams = "[" + ", ".join(t.get("name", "T") for t in RECORD_TEMPLATES[parent]) + "]"
        out.append(f"{self_name} : ptr[{parent}{tparams}]" if const else
                   f"{self_name} : ptr[mut {parent}{tparams}]")
    i = 0
    lost_defaults = []
    while i < len(params):
        p = params[i]
        pname = p.get("name", "") or f"a{i}"
        pqt = p.get("type", {}).get("qualType", "")
        ptext = text_of(dfile, p) or ""
        default_text = None
        if "init" in p and "=" in ptext:
            default_text = ptext.split("=", 1)[1].strip()
        flat = re.sub(r"\s+", "", pqt)
        nxt = params[i + 1] if i + 1 < len(params) else None
        nxt_qt = re.sub(r"\s+", "", nxt.get("type", {}).get("qualType", "")) if nxt else ""
        nxt_name = nxt.get("name", "") if nxt else ""
        if i == 0 and flat == "ImGuiContext*":
            out.insert(0, "g : ptr[mut ImGuiContext]")
            i += 1
            continue
        if flat == "constchar*" and nxt and nxt_qt == "constchar*" and nxt_name.endswith("_end"):
            merged = re.sub(r"_begin$", "", pname)
            default = ' = ""' if default_text in ("NULL", "nullptr") else ""
            out.append(f"{safe(snake(merged))} : string{default}")
            i += 2
            continue
        if flat == "char*" and nxt and re.search(r"size$", nxt_name) and nxt_qt in ("size_t", "int"):
            out.append(f"{safe(snake(pname))} : u8[]")
            i += 2
            continue
        if flat in ("constchar*const*", "constchar**") and nxt and nxt_qt == "int" and nxt_name.endswith("count"):
            out.append(f"{safe(snake(pname))} : string[]")
            i += 2
            continue
        if pname == "fmt" and flat == "constchar*" and variadic:
            out.append("format_string : string, args : any...")
            i += 1
            continue
        arr = re.search(r"\b\w+\s*\[\s*(\w+)\s*\]", ptext)
        if arr and flat.endswith("*"):
            base = map_type(pqt[:-1].strip(), "field", optional=False)
            const = pqt.strip().startswith("const")
            base = base.replace("ptr[", "", 0)
            t = f"ptr[{base}[{arr.group(1)}]]" if const else f"ptr[mut {base}[{arr.group(1)}]]"
        else:
            nullable = default_text in ("NULL", "nullptr")
            t = map_type(pqt, "param", optional=nullable if flat.endswith("*") and flat not in (
                "constchar*", "char*", "void*", "constvoid*") else None)
        piece = f"{safe(snake(pname))} : {t}"
        if default_text is not None:
            is_format = pname in ("format", "fmt", "display_format") or pname.endswith("format")
            enum_name = t if t in enum_names else None
            value = translate_expr(default_text, enum_name, is_format)
            if t == "string[]" and value == "null":
                value = None
            if t == "string" and value == "null":
                value = '""'
            if value is not None and t in flag_types and value == "0":
                none = t + "_None"
                value = none if none in flag_constants else value
            if value is not None and t in enum_names and re.fullmatch(r"-?\d+", value):
                found = [m for m in ENUM_LAYOUT.get(t, []) if m[1] == int(value)]
                value = "." + found[0][0] if found else f"cast[{t}]({value})"
            if value is None:
                lost_defaults.append(f"{snake(pname)} = {default_text}")
            else:
                piece += f" = {value}"
        out.append(piece)
        i += 1
    if variadic and not any("any..." in o for o in out):
        out.append("args : any...")
    ret_qt = re.match(r"(.*?)\s*\(", qt)
    ret = "void"
    if entry["kind"] in ("CXXConstructorDecl", "CXXDestructorDecl"):
        ret = parent if entry["kind"] == "CXXConstructorDecl" else "void"
    elif ret_qt:
        ret = map_type(ret_qt.group(1), "return")
    return out, ret, lost_defaults


# ---------------------------------------------------------------------------------------------------------------
# Emitting.

ITEMS = collections.defaultdict(list)  # out file stem -> list of (offset, text)


def out_file(file, offset):
    if file in HEADER_OUT:
        return HEADER_OUT[file]
    prefix = PREFIX.get(file)
    if prefix is None:
        return None
    current = None
    data = source(file)
    for m in re.finditer(rb"^// \[SECTION\] (.*)$", data, re.M):
        if m.start() > offset:
            break
        if m.start() < 5000:
            continue  # the index at the top
        title = m.group(1).decode()
        for start, stem in SECTIONS[file]:
            if title.startswith(start):
                current = stem
                break
    if current is None:
        return None
    return f"{prefix}_{current}"


EMITTED = set()


def emit(file, offset, text):
    # One declaration of each name: upstream declares some twice, a forward typedef and the real one.
    m = re.match(r"(?:\s*(?:/\*[\s\S]*?\*/|//[^\n]*)\n)*\s*(\w+) :", text)
    if m:
        if m.group(1) in EMITTED:
            report["declared twice, the first kept"].append(f"{file}:{line_of(file, offset)} {m.group(1)}")
            return
        EMITTED.add(m.group(1))
    stem = out_file(file, offset)
    if stem is None:
        report["outside a section"].append(f"{file}:{line_of(file, offset)}: {text.splitlines()[0][:80]}")
        return
    ITEMS[stem].append((offset, text))


def emit_function(entry):
    node = entry["node"]
    name = node.get("name", "")
    qname = entry["qname"]
    if qname in SKIP_FUNCTIONS or name in SKIP_FUNCTIONS or name.startswith("operator"):
        return
    if entry["kind"] in ("CXXConstructorDecl", "CXXDestructorDecl"):
        return  # constructors and destructors are planned with their records
    if entry["parent"] in SKIP_TYPES or entry["file"] not in HEADER_OUT and entry["file"] not in PREFIX:
        return
    body = body_of(node)
    if body is None:
        return  # a declaration: emitted where it's defined
    sig = signature(entry)
    if sig is None:
        report["va_list functions, merged into their ... ones"].append(qname)
        return
    params, ret, lost = sig
    if port_name(entry) in SIGNATURE_OVERRIDES:
        params, ret = SIGNATURE_OVERRIDES[port_name(entry)]
        lost = []
    pname = port_name(entry)
    if pname == MERGE:
        report["overloads merged into another"].append(qname)
        return
    s = span(node)
    file = entry["file"]
    decl = declaration_for(entry)
    docs = []
    if decl is not entry:
        ds = span(decl["node"])
        if ds:
            t = trailing_comment(decl["file"], ds[1])
            if t:
                docs.append(t)
    comments = leading_comments(file, s[0])
    tparams = ""
    template = decl["template"] or entry["template"]
    if template:
        names = [t.get("name", "T") if t.get("kind") == "TemplateTypeParmDecl" else
                 f"{t.get('name')} : {map_type(t.get('type', {}).get('qualType', 'int'))}" for t in template]
        tparams = "[" + ", ".join(names) + "]"
    result = "" if ret == "void" else f" -> {ret}"
    text = block_comment(comments) + doc_comment(docs)
    for l in lost:
        text += f"// Upstream's default, not translated: {l}\n"
    text += f"{pname} :: fn{tparams}({', '.join(params)}){result} {{\n"
    text += f'    not_ported("{qname} isn\'t ported")\n}}\n'
    emit(file, s[0], text)
    SIGNATURES[pname].append((qname, file, line_of(file, s[0])))


SIGNATURES = collections.defaultdict(list)


def constructor_defaults(record_name):
    """
    The field defaults a record's default constructor gives, and whether it does anything else (so it needs a
    make_ function): from its initializer list and its body's simple assignments.
    """
    defaults = {}
    other = False
    found = False
    for f in FUNCTIONS:
        if f["kind"] != "CXXConstructorDecl" or f["parent"] != record_name:
            continue
        node = f["node"]
        if params_of(node) and not all("init" in p for p in params_of(node)):
            continue
        body = body_of(node)
        if body is None:
            continue
        found = True
        for inner in node.get("inner", []):
            if inner.get("kind") == "CXXCtorInitializer":
                field = inner.get("anyInit", {}).get("name")
                expr = (inner.get("inner") or [None])[0]
                if field and expr is not None and expr.get("kind") not in ("CXXConstructExpr",):
                    defaults[field] = text_of(f["file"], expr)
        for stmt in body.get("inner", []):
            k = stmt.get("kind")
            if k == "BinaryOperator" and stmt.get("opcode") == "=":
                lhs = stmt["inner"][0]
                if lhs.get("kind") == "MemberExpr" and lhs.get("inner", [{}])[0].get("kind") == "CXXThisExpr":
                    defaults[lhs.get("name")] = text_of(f["file"], stmt["inner"][1])
                    continue
                other = True
            elif k == "CallExpr" and "memset" in (text_of(f["file"], stmt) or ""):
                continue
            else:
                other = True
    return defaults, other, found


def emit_record(node, file, template=None, name=None):
    name = name or node.get("name")
    if not name or name in SKIP_TYPES:
        return
    tparams = ""
    if template:
        parts = []
        for t in template:
            if t.get("kind") == "TemplateTypeParmDecl":
                parts.append(t.get("name", "T"))
            else:
                parts.append(f"{t.get('name')} : {map_type(t.get('type', {}).get('qualType', 'int'))}")
        tparams = "[" + ", ".join(parts) + "]"
    s = span(node)
    defaults, other, has_ctor = constructor_defaults(name)
    lines = []
    unions = []
    inner = node.get("inner", [])
    pending_union = None
    for child in inner:
        k = child.get("kind")
        if k == "CXXRecordDecl" and not child.get("name") and child.get("completeDefinition"):
            pending_union = child
            continue
        if k == "CXXRecordDecl" and child.get("name") and child.get("name") != name and child.get("completeDefinition"):
            emit_record(child, file)
            continue
        if k != "FieldDecl":
            continue
        cs = span(child)
        doc = trailing_comment(file, cs[1]) if cs else None
        field_text = text_of(file, child) or ""
        if not child.get("name"):
            if pending_union is not None:
                uname = name + ("Union" if not unions else f"Union{len(unions) + 1}")
                unions.append((uname, pending_union))
                lines.append(f"    using union{'' if len(unions) == 1 else len(unions)}_ : {uname},")
                pending_union = None
            continue
        fname = safe(snake(child["name"]))
        qt = child.get("type", {}).get("qualType", "")
        dims = re.findall(r"\[\s*([^\]]+?)\s*\]", field_text.split("//")[0])
        if dims and "[" in qt:
            base = re.sub(r"\[.*", "", qt).strip()
            t = element(map_type(base, "field"))
            for d in dims:
                t += f"[{translate_expr(d) or d}]"
        else:
            t = map_type(qt, "field")
        line = f"    {fname} : {t}"
        value = defaults.get(child["name"])
        if value is not None:
            v = translate_expr(value, t if t in enum_names else None)
            if v is not None and v not in ("0", "0.0", "false", "null", '""'):
                if t in enum_names and re.fullmatch(r"-?\d+", v):
                    found = [m for m in ENUM_LAYOUT.get(t, []) if m[1] == int(v)]
                    v = "." + found[0][0] if found else None
                if v is not None and t.endswith("]") and v.startswith("f32.["):
                    pass
                if v is not None:
                    line += f" = {v}"
            elif v is None:
                doc = (doc + "; " if doc else "") + f"upstream's constructor sets {value.strip()}"
        if doc:
            lines.append(doc_comment([doc], "    ").rstrip("\n"))
        lines.append(line + ",")
    text = block_comment(leading_comments(file, s[0]))
    kind = "struct #union" if node.get("tagUsed") == "union" else "struct"
    text += f"{name} :: {kind}{tparams} {{\n" + "\n".join(lines) + ("\n" if lines else "") + "}\n"
    for uname, unode in unions:
        ulines = []
        for uf in unode.get("inner", []):
            if uf.get("kind") == "FieldDecl" and uf.get("name"):
                ufield = text_of(file, uf) or ""
                uqt = uf.get("type", {}).get("qualType", "")
                dims = re.findall(r"\[\s*([^\]]+?)\s*\]", ufield)
                ut = map_type(re.sub(r"\[.*", "", uqt).strip(), "field") + "".join(f"[{d}]" for d in dims) \
                    if dims else map_type(uqt, "field")
                ulines.append(f"    {safe(snake(uf['name']))} : {ut},")
            elif uf.get("kind") == "CXXRecordDecl" and uf.get("completeDefinition") and not uf.get("name"):
                report["anonymous structs in unions"].append(f"{name}: {text_of(file, uf)[:60]}")
        text += f"\n/** {uname}: the members of {name}'s anonymous union, upstream's. */\n"
        text += f"{uname} :: struct #union {{\n" + "\n".join(ulines) + "\n}\n"
    if other and not template:
        text += f"\n// Upstream's {name}() does more than set fields: make_{snake(re.sub(r'^Im(Gui)?', '', name))}.\n"
        text += (f"make_{snake(re.sub(r'^Im(Gui)?', '', name))} :: fn() -> {name} {{\n"
                 f'    not_ported("{name}::{name} isn\'t ported")\n}}\n')
    emit(file, s[0], text)


def emit_enum(node, file):
    name = enum_hemera_name(node)
    s = span(node)
    comments = leading_comments(file, s[0])
    if is_flags_enum(node.get("name", "")):
        lines = []
        for member in node.get("inner", []):
            if member.get("kind") != "EnumConstantDecl":
                continue
            ms = span(member)
            doc = trailing_comment(file, ms[1]) if ms else None
            init = text_of(file, member) or ""
            value_text = init.split("=", 1)[1].strip() if "=" in init else None
            value = translate_expr(value_text) if value_text else None
            if value is not None:
                # Upstream's (int) casts, there for C++'s enum arithmetic, aren't needed between flags.
                value = re.sub(r"cast\[i32\]\((\w+)\)", r"\1", value)
                if re.search(r"\.\w+", value.replace("f32.[", "")):
                    value = None  # an enum member in a flag: its number instead
            if value is None:
                value = str(member_value(member))
            if doc:
                lines.append(doc_comment([doc]).rstrip("\n"))
            lines.append(f"{member['name']} : {name} : {value}")
        text = block_comment(comments) + "\n".join(lines) + "\n"
        emit(file, s[0], text)
        return
    # An enum: its members, then its markers and counts as constants. A Private_ enum's members join the public one.
    if node.get("name", "").rstrip("_").endswith("Private"):
        text = block_comment(comments + [f"{node.get('name')}'s members are in {name}, in api.hsc."])
        emit(file, s[0], text)
        return
    members = ENUM_LAYOUT.get(name, [])
    lines = []
    expected = 0
    for short, value, doc, full in members:
        if doc:
            lines.append(doc_comment([doc], "    ").rstrip("\n"))
        lines.append(f"    {short}{'' if value == expected else f' = {value}'},")
        expected = value + 1
    text = block_comment(comments)
    text += f"{name} :: enum #backed_by(u32) {{\n" + "\n".join(lines) + "\n}\n"
    for const, value, doc, why in ENUM_CONSTANTS.get(name, []):
        if why == "other":
            ctype = "ImGuiKeyChord" if const.startswith("ImGuiMod_") else "i32"
            text += (doc_comment([doc]) if doc else "") + f"{const} : {ctype} : {value}\n"
            flag_constants.add(const)
        else:
            alias = [m for m in members if m[1] == value]
            # Markers, like _BEGIN, _END and _COUNT, are numbers, since upstream does arithmetic with them.
            if alias and not re.search(r"_(COUNT|BEGIN|END)$", const):
                text += (doc_comment([doc]) if doc else "") + f"{const} :: {name}.{alias[0][0]}\n"
            else:
                text += (doc_comment([doc]) if doc else "") + f"{const} :: {value}\n"
    emit(file, s[0], text)


def emit_typedef(node, file):
    name = node["name"]
    if name in SKIP_TYPES or name in enum_names:
        return
    qt = node.get("type", {}).get("qualType", "")
    s = span(node)
    doc = trailing_comment(file, s[1]) if s else None
    if name in flag_types:
        text = (doc_comment([doc]) if doc else "") + f"{name} :: distinct alias u32\n"
    elif qt in ("int",) and (name + "_") in [n.get("name") for n in NODES if n.get("kind") == "EnumDecl"]:
        return
    else:
        t = map_type(qt, "param")
        m = re.fullmatch(r"(.*?)\s*\(\*\)\((.*)\)", qt)
        if m:
            src = text_of(file, node) or ""
            pm = re.search(r"\(\s*\*\s*\w+\s*\)\s*\((.*)\)", src, re.S)
            names = []
            if pm:
                for piece in split_template_args(pm.group(1)):
                    w = re.findall(r"\w+", piece)
                    names.append(w[-1] if w else "a")
            args = [a for a in split_template_args(m.group(2)) if a and a != "void"]
            ret = map_type(m.group(1), "return", optional=False)
            ps = ", ".join(f"{safe(snake(names[i] if i < len(names) else f'a{i}'))} : {map_type(a, 'param')}"
                           for i, a in enumerate(args))
            t = f"fn({ps})" + ("" if ret == "void" else f" -> {ret}")
        text = (doc_comment([doc]) if doc else "") + f"{name} :: alias {t}\n"
    emit(file, s[0], text)


def emit_macros():
    for file, offset, name, params, value in MACROS:
        if params is None:
            v = translate_expr(value)
            if v is not None and v != "":
                if re.fullmatch(r"-?\d+\.\d*([eE][-+]?\d+)?", v):
                    emit(file, offset, f"{name} : f32 : {v}\n")
                else:
                    if re.search(r"[-+*/|&]", v):
                        v = re.sub(r"(?<![\w.])([A-Za-z_]\w*\.\w+)(?![\w.(\[])", lambda m: m.group(1) if m.group(1).startswith("f32.") else f"cast[u32]({m.group(1)})", v)
                    emit(file, offset, f"{name} :: {v}\n")
                continue
        args = f"({params})" if params is not None else ""
        emit(file, offset, f"// Upstream's macro {name}{args}: not generated.\n")
        report["macros left to port"].append(f"{name}{args} {value[:60]}")


def emit_statics():
    for node in NODES:
        if node.get("kind") == "VarDecl" and node["_file"].endswith(".cpp"):
            s = span(node)
            first = (text_of(node["_file"], node) or "").split("\n")[0][:100]
            qt = node.get("type", {}).get("qualType", "")
            whole = text_of(node["_file"], node) or ""
            if qt.startswith("const ") and "=" in whole and "[" not in qt:
                value = translate_expr(whole.split("=", 1)[1])
                t = map_type(qt[6:], "field")
                if value is not None:
                    MACRO_NAMES.add(node["name"])
                    doc = trailing_comment(node["_file"], s[1])
                    emit(node["_file"], s[0], (doc_comment([doc]) if doc else "") + f"{node['name']} : {t} : {value}\n")
                    continue
            emit(node["_file"], s[0], f"// Upstream's static: {comment_text(first)}\n")
            report["statics left to port"].append(f"{node['_file']}:{line_of(node['_file'], s[0])} {first}")


def main():
    for node in NODES:
        kind = node.get("kind")
        file = node["_file"]
        if file not in HEADER_OUT and file not in PREFIX:
            continue
        if kind == "EnumDecl" and node.get("inner"):
            emit_enum(node, file)
        elif kind == "TypedefDecl":
            emit_typedef(node, file)
        elif kind == "CXXRecordDecl" and node.get("completeDefinition"):
            emit_record(node, file)
        elif kind == "ClassTemplateDecl":
            params = [i for i in node.get("inner", []) if i.get("kind", "") in ("TemplateTypeParmDecl", "NonTypeTemplateParmDecl")]
            for inner in node.get("inner", []):
                if inner.get("kind") == "CXXRecordDecl" and inner.get("completeDefinition"):
                    emit_record(inner, file, params)
    seen = set()
    for entry in FUNCTIONS:
        key = (entry["file"], span(entry["node"]))
        if key in seen:
            continue
        seen.add(key)
        emit_function(entry)
    emit_macros()
    emit_statics()

    # Overloads: names given twice.
    for name, where in sorted(SIGNATURES.items()):
        if len(where) > 1:
            report["names given twice (overloads to name)"].append(
                f"{name}: " + "; ".join(f"{q} ({f}:{l})" for q, f, l in where))

    os.makedirs(OUT, exist_ok=True)
    for stem, items in ITEMS.items():
        items.sort(key=lambda it: it[0])
        upstream = {v: k for k, v in HEADER_OUT.items()}.get(stem)
        if upstream is None:
            prefix, _, sec = stem.partition("_")
            upstream = {v: k for k, v in PREFIX.items()}[prefix]
        titles = [(m.start(), m.group(1).decode()) for m in
                  re.finditer(rb"^// \[SECTION\] (.*)$", source(upstream), re.M) if m.start() > 5000]
        is_header = stem in HEADER_OUT.values()
        body = []
        ti = 0
        if not is_header:
            # A section's file starts at its own title; the titles before it are other files'.
            title = [t for o, t in titles if o <= items[0][0]][-1]
            while ti < len(titles) and titles[ti][0] <= items[0][0]:
                ti += 1
            body.append(f"\n/** Whether all of this section is ported, so the suite's tests that need it run. */\n"
                        f"{stem.upper()}_PORTED :: false\n")
            body.append(f"\n// [SECTION] {title}\n")
            body.append(SECTION_EXTRA.get(stem, ""))
        else:
            body.append(PREAMBLE.get(stem, ""))
        for offset, text in items:
            while ti < len(titles) and titles[ti][0] <= offset:
                body.append(f"\n// [SECTION] {titles[ti][1]}\n")
                ti += 1
            body.append("\n" + text)
        joined = "".join(body)
        imports = [f'import {name} from "{path}"\n' for name, path in (
            ("intrinsics", "base:intrinsics"), ("runtime", "base:runtime"), ("fonts", "std:fonts"),
            ("math", "std:math")) if re.search(rf"\b{name}\.", joined)]
        out = ["package imgui\n\n"] + imports + ["\n" if imports else "", "/*\n",
               f" * Ported from Dear ImGui's {upstream}, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in"
               f" LICENSE.txt.\n", " *\n"]
        if is_header:
            out.append(f" * {upstream}'s types, enums, flags, macros and inline functions.\n")
        else:
            out.append(f" * {upstream}'s section {title}: its functions, stubs until they're ported.\n")
        out.append(" */\n")
        with open(os.path.join(OUT, stem + ".hsc"), "w", encoding="utf-8", newline="\n") as f:
            f.write("".join(out) + joined)
    with open(os.path.join(OUT, "skeleton_report.txt"), "w", encoding="utf-8", newline="\n") as f:
        for what, lines in report.items():
            f.write(f"== {what} ({len(lines)})\n")
            for l in lines:
                f.write(f"  {l}\n")
    for what, lines in report.items():
        print(f"{what}: {len(lines)}")
    print(f"files: {len(ITEMS)}")


main()
