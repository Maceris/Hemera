# Dear ImGui

A port of [Dear ImGui](https://github.com/ocornut/imgui)'s docking branch to Hemera, imported as `vendor:imgui`. It
follows upstream's code as closely as Hemera allows, so later upstream commits can be brought over hunk by hunk. This
file says which commit it matches, how to bring later ones over, and the rules for writing the port: how names
change, what stands in for C++'s overloads, globals and printf, and what isn't ported.

The library and the demo are ported, all but what [What Isn't Ported](#what-isnt-ported) leaves out; the test suite
runs upstream's tests over a driver of the port's own (The Test Suite).

## Where the Port Is

| Upstream | Commit | Recorded in |
| --- | --- | --- |
| `ocornut/imgui`, branch `docking` (1.93.2 WIP, 19312) | `59cd7cafc206d694cc0564d440778af9940ab4be` | `DEAR_IMGUI_COMMIT`, `DEAR_IMGUI_VERSION`, `DEAR_IMGUI_VERSION_NUM` in `package_info.hsc` |
| `ocornut/imgui_test_engine`, branch `main` | `b17993d806e77670f9db1ea9229f5b6971ef0ed8` | `IMGUI_TEST_ENGINE_COMMIT` in `test_suite/package_info.hsc`: the suite's tests (`imgui_test_suite/`) only |

Update these and this table together whenever a sync lands, so the next one knows where to start.

## Layout

| Folder or file | Package | What it holds, from upstream |
| --- | --- | --- |
| `api.hsc` | `imgui` | The types, enums, flags, macros and inline functions of `imgui.h` |
| `internal.hsc` | `imgui` | The types, enums, flags, macros and inline functions of `imgui_internal.h` |
| `imgui_*.hsc` | `imgui` | `imgui.cpp`, a file to each section: `imgui_main.hsc`, `imgui_popups.hsc` |
| `widgets_*.hsc` | `imgui` | `imgui_widgets.cpp`, a file to each section: `widgets_combo.hsc`, `widgets_input_text.hsc` |
| `tables_*.hsc` | `imgui` | `imgui_tables.cpp`, a file to each section: `tables_main.hsc`, `tables_legacy_columns.hsc` |
| `draw_*.hsc` | `imgui` | `imgui_draw.cpp`, a file to each section: `draw_draw_list.hsc`, `draw_font_atlas.hsc` |
| `stb_textedit.hsc` | `imgui` | `imstb_textedit.h`, the text editing InputText does |
| `stb_rect_pack.hsc` | `imgui` | `imstb_rectpack.h`, which packs the atlas's rectangles |
| `draw_default_font_data.hsc` | `imgui` | `imgui_draw.cpp`'s Default font data sections, the fonts embedded from `fonts/` |
| `fonts` | | The two default fonts, decoded from upstream's arrays, and their `LICENSE.txt` |
| `package_info.hsc` | `imgui` | The commit and version followed |
| `tests.hsc` | `imgui` | The port's own tests, run with `hemera --test` |
| `backends/cpu` | `imgui_impl_cpu`, imported from `vendor:imgui/backends/cpu` | A renderer that draws `ImDrawData` into BGRA pixels, with no GPU (the port's own; upstream has none) |
| `backends/window` | `imgui_impl_window`, imported from `vendor:imgui/backends/window` | A platform backend that gives a std/window window's input to ImGuiIO's queue, and its size and frame time, and makes std/window windows for multiple viewports; from `backends/imgui_impl_win32.cpp` |
| `backends/vulkan` | `imgui_impl_vulkan`, imported from `vendor:imgui/backends/vulkan` | A renderer over `vendor:vulkan`, upstream's `backends/imgui_impl_vulkan.cpp` ported as the library is (The Vulkan Backend, below); `build/` is the build package that links its tests and example against the Vulkan loader |
| `examples/spike` | `spike` | A program that draws two windows through the CPU backend into an image |
| `examples/window` | `imgui_window` | The same, in a window, shown with std/window's `present`, its input through the window backend, with the demo window beside it |
| `examples/vulkan` | `imgui_vulkan` | `examples/example_win32_vulkan/main.cpp`: the demo and upstream's example windows in a std/window window, on Windows, Linux and macOS, drawn by the Vulkan backend through the `h_*` swap chain helpers, its input through the window backend; built by `backends/vulkan/build` (`--targets=example`), with the validation layer in a debug build |
| `demo` | `imgui_demo`, imported from `vendor:imgui/demo` | `imgui_demo.cpp`, a file to each section (`demo_window_widgets_basic.hsc`): `show_demo_window(g, &state, &open)`, its statics in the caller's `DemoState` (Upstream's Statics); its package doc says what's ported |
| `test_suite` | `imgui_test_suite` | The test engine's `imgui_test_suite`, a file to each of its files (`imgui_tests_core.hsc`), over `test_driver`; `suite_app.hsc` is the suite app's windows, `suite_helpers.hsc` what its tests share, with the suite's `LICENSE.txt` |
| `test_driver` | `imgui_test_driver`, imported from `vendor:imgui/test_driver` | The port's own driver for tests of Dear ImGui programs, which the suite and any other package's tests run on; its mock viewports' `LICENSE.txt` |
| `tools` | | Scripts for the skeleton and for syncs (below) |
| `LICENSE.txt` | | Upstream's MIT license, which the port is under too |

Every function upstream has is here; the few left out (What Isn't Ported) are stubs (Writing the Code). Each section's
file has a constant named for the file, `IMGUI_POPUPS_PORTED`, false until all of it was ported and true now.


Within a file, everything is in upstream's order, under upstream's `[SECTION]` titles, each as one line
(`// [SECTION] ImDrawList`), so a hunk of an upstream diff has an obvious place to go. A helper of the port's own goes
next to what uses it.

The `.cpp` files are split at their sections, one file each, named for the upstream file and the section in snake
case: `imgui_main.hsc` (MAIN CODE), `imgui_inputs.hsc`, `widgets_combo.hsc`, `draw_font_atlas.hsc`. Never by some
other grouping: a section's file is where its diffs go, and several people can work on different sections at once.
The headers' types stay in `api.hsc` and `internal.hsc`.

## Bringing Later Upstream Commits Over

1. Fetch upstream and list what's new:
   `git log --oneline <DEAR_IMGUI_COMMIT>..origin/docking -- imgui.cpp imgui.h imgui_internal.h imgui_widgets.cpp imgui_tables.cpp imgui_draw.cpp imgui_demo.cpp imstb_textedit.h`.
2. Sort the commits: behavior and API changes to port, and ones that don't apply (see
   [What Isn't Ported](#what-isnt-ported)).
3. Where upstream reworked the same code several times, port the net result (`git diff <old>..<new> -- <file>`)
   rather than replaying each commit.
4. For a new overload, pick its name by the [overload rules](#overloads), counting its uses with
   `tools/overload_uses.py`, and add it to the [table](#overloaded-functions). Overloads already in the table keep
   their names, whatever later counts say.
5. Check the `// Upstream` comments in code a change touches (below): one may be fixed by it, or need doing again.
6. Run `hemera --check --test .` here, then update the commits above.

## Names

C++ names are kept where Hemera can say the same thing, so the port reads like upstream and searches find both.
They change only where Hemera has no counterpart, or where upstream's spelling is C++'s own idiom.

| Upstream | Port | Example |
| --- | --- | --- |
| Types, `Im` and `ImGui` kept | As upstream | `ImDrawList`, `ImGuiWindow`, `ImVec2`, `ImGuiID` |
| Enums that are one value at a time | An enum of upstream's name, its members upstream's without the prefix | `ImGuiCol_Text` → `ImGuiCol.Text`, `.Text` |
| An enum's `_COUNT` | A constant of upstream's name | `ImGuiCol_COUNT` |
| Flags, OR'd together | A `distinct alias` of upstream's name, its values constants of upstream's names | `ImGuiWindowFlags_NoTitleBar : ImGuiWindowFlags : 1 << 0` |
| `ImGui::` functions | Snake case, in package `imgui` | `ImGui::BeginChild` → `imgui.begin_child` |
| Fields | Snake case, a leading `_` dropped | `DisplaySize` → `display_size`, `_VtxWritePtr` → `vtx_write_ptr` |
| Methods | `<type>_<method>` in snake case, the type without `Im` or `ImGui`, taking the struct first | `draw_list->AddLine(...)` → `draw_list_add_line(draw_list, ...)` |
| A method or function whose name starts with `_` | The `_` dropped; where that's a name upstream has too, `_internal` after it | `_ResetForNewFrame` → `draw_list_reset_for_new_frame`, `_AddLine` → `draw_list_add_line_internal` |
| Constructors that only set fields | Field defaults | `ImGuiIO()` → `ImGuiIO.{}`; a lambda as a default is a function named for the field, `selection_basic_storage_default_adapter` |
| Other constructors, destructors | `make_<type>` and `free_<type>`, as std names them | `make_style` (it calls `StyleColorsDark`), `free_draw_list` |
| `Im` helpers that are kept | Snake case, `im_` kept | `ImHashStr` → `im_hash_str`, `ImTrunc` → `im_trunc` |
| Typedefs of C's sized integers | Hemera's own | `ImU32` → `u32`, `ImS64` → `i64`, `ImWchar` → `u32` |
| Macros that are values | A constant of the macro's name | `IM_DRAWLIST_ARCFAST_TABLE_SIZE`, `IM_COL32_WHITE` |
| Macros that take arguments | A function of the macro's name in snake case, a leading `_` dropped | `IM_COL32(r, g, b, a)` → `im_col32(r, g, b, a)`, `_GetStrokePos` → `get_stroke_pos` |

Functions and fields are snake case because they're what every line of a program using the port reads, and calls
in two styles would make it look foreign. A Hemera name can't start with `_`, so upstream's leading underscore, its
mark for internal, can't be kept. Types and constants keep upstream's spelling: they're what names the
things. A method's type goes into its name, as a C binding's would, because Hemera has no methods and names clash
between types and with `ImGui::`: `Clear` is a method of three types, and `PushClipRect` both a method of
`ImDrawList` and a function of `ImGui::`. The type there is without `Im` or `ImGui`, since a function's name is snake
case already, and the prefix is only there to tell methods apart.

## Types

What each C++ type becomes, in a signature or a field. The skeleton's generator (`tools/`) follows this table, and a
reviewer checks against it; where it doesn't say, ask before inventing.

| Upstream | Port | Notes |
| --- | --- | --- |
| `int`, `unsigned int`, `short`, `char` as a number | `i32`, `u32`, `i16`, `i8` | `size_t` is `usize`, `ImS8`... `ImU64` their sizes (Names) |
| `float`, `double` | `f32`, `f64` | |
| `bool` | `bool` | |
| `const char*` text | `string` | `""` where upstream passes `NULL` for none, unless upstream tells `NULL` from `""`: then `string?` |
| `const char* text, const char* text_end` | One `string` | `text_end` of `NULL` (to the terminator) is the whole string |
| `char* buf, size_t buf_size`, text the user edits | `u8[]` | Its count is the size |
| `T*` that's written through, an out parameter | `ptr[mut T]` | `ptr[mut T]?` where upstream allows `NULL`, like `bool* p_open = NULL` |
| `const T*`, `const T&` of a struct | `ptr[T]` | |
| `const T&` of `ImVec2`, `ImVec4`, `ImRect` | `T`, by value | They're 8 to 16 bytes |
| `float v[3]`, `int v[4]`, a fixed array parameter | `ptr[mut f32[3]]`, `ptr[mut i32[4]]` | |
| `T*` fields that point at another object | `ptr[mut T]?`, or `ptr[mut T]` where upstream never leaves it `NULL` | |
| `void* user_data` | `rawptr` | |
| A function pointer typedef | `alias fn(...)` of upstream's name | Its `user_data` stays a separate `rawptr` parameter or field, as upstream has it |
| `ImVector<T>` | `T[..]`, from the context's allocator | |
| `ImSpan<T>` | `T[]` | |
| `ImBitArray`, `ImBitVector`, `ImPool`, `ImChunkStream`, `ImStableVector`, `ImSpanAllocator`, `ImGuiStorage`, `ImGuiTextBuffer` | Kept, upstream's names, generic structs where upstream's are templates (`ImPool[T]`, `ImBitArray[BITCOUNT, OFFSET]`) | Their behavior is upstream's own; their methods are named as methods are (Names) |
| `ImVec2ih` | `i16[2]` | As `ImVec2` is `f32[2]` |
| `union` | A struct `#union`, its members upstream's | There are four |
| A bitfield, `ImU32 Count : 8;` | A plain field of the declared type, `count : u32` | Hemera has none; the structs get a little bigger. Where upstream relies on the width wrapping, like `Generation : 10`, the port masks it (`& 0x3FF`) |
| An array of pointers that may be null, `ImGuiDockNode* ChildNodes[2]` | `Optional[ptr[mut ImGuiDockNode]][2]` | `T?[2]` doesn't parse |
| An enum's member upstream gives -1, like `ImGuiDir_None` | A member after the others, `ImGuiDir.None` is 4 | Hemera's enums are unsigned; the member's doc says so |
| An enum's member whose name starts with a digit, `ImGuiKey_0` | The enum's name without `Im` or `ImGui` first: `ImGuiKey.Key0` | |
| An enum's `_BEGIN`, `_END` and `_COUNT` | Numbers, not members | Upstream does arithmetic with them |
| A name that's one of Hemera's keywords, like `type` | With `_` after it, `type_`, as `vendor:vulkan` does | |
| A printf-style `fmt` parameter | `format_string : string, args : any...` | The name `format_string` is what has the compiler check a format written in place |
| `IM_NEW`, `IM_DELETE`, `IM_ALLOC`, `IM_FREE` | runtime's `new` and `free`, and arrays, from the context's allocator | `SetAllocatorFunctions`, `GetAllocatorFunctions`, `MemAlloc` and `MemFree` aren't ported: Hemera's allocator is the context's |
| `IM_ASSERT` | `assert` | |
| `IM_STATIC_ASSERT`, `IM_ARRAYSIZE`, `IM_OFFSETOF` | `#assert`, `.count`, `offset_of` | |

## Upstream's Statics

Hemera has no mutable globals, and no function-level `static`. Each kind of upstream `static` has one place to go:

* **A table filled once and then only read**, like the character classifier's: a constant, worked out at compile
  time.
* **A `static const`**: a constant.
* **The library's own mutable statics**, the few there are (the debug windows' search buffer and options): fields of
  `ImGuiContext`, in a struct of the port's own at the end, with a `// Upstream` comment naming each static.
* **`GImGui`**: `g`, passed in (Writing the Code).
* **The demo's** (about 388, every checkbox and slider's value): each demo function's statics are fields of a struct
  named for it, `DemoWindowWidgetsBasic` → `DemoWindowWidgetsBasicState`, with upstream's initial values as field
  defaults. `DemoState` holds one of each, the caller owns it, and `show_demo_window(g, &state)` passes each function
  its own: `demo_window_widgets_basic(g, &state.demo_window_widgets_basic)`. Inside, `clicked` reads
  `state.clicked`, and nothing else changes.
* **The suite's** (31): fields of the test's own variables, which the driver keeps for each test as upstream's
  `GetVars<T>()` does.

## Overloads

Hemera has no overloading. For a set of overloads:

1. **Merge what Hemera doesn't need apart.**
   * A string as a pointer and an end, or a pointer to its terminating zero, is one `string`:
     `GetID(str_id_begin, str_id_end)` is `get_id(g, str_id)`.
   * printf's `...` and `va_list` overloads are one function taking Hemera's format string and its values, `args : any...`
     ([format strings](../../docs/format_strings.md)): `TreeNode(str_id, fmt, ...)` and `TreeNodeV` are one.
   * Overloads that differ only by an integer type are one generic: `CheckboxFlags`'s `int*`, `unsigned int*`,
     `ImS64*` and `ImU64*` are `checkbox_flags[T]`.
   * Overloads that differ only by taking the context, now that every function takes it, are one: `GetIO()` and
     `GetIO(ctx)` are `get_io(g)`.
   * A merged overload's uses count toward the one it merged into.
2. **One keeps the bare name.** A function of `imgui.h` before one of `imgui_internal.h`; then the most used, counted
   by `tools/overload_uses.py` over upstream's library, its demo and the test suite; a tie goes to the one declared
   first. The ID functions, `PushID`, `GetID`, `TreePush`, `TreeNode`, `TreeNodeEx`, all keep the string one bare, so
   the same kind of ID goes to the same name in each: `PushID(int)` is used more than `PushID(const char*)`, but
   their IDs are used together.
3. **The others get a suffix:** the types of their parameters, from the first that differs from the bare one's,
   as few as tell it apart from the rest, each written as:

   | Parameter | Suffix |
   | --- | --- |
   | `const char*`, a string | `str` |
   | `const char* const[]`, strings | `str_array` |
   | `int`, `unsigned int`, `float`, `bool` | `int`, `uint`, `float`, `bool` |
   | `ImU32`, `ImS64` and other sized integers | `u32`, `s64` and so on |
   | `ImGuiID` | `id` |
   | `const void*` | `ptr` |
   | A pointer to write a value to, like `bool*` | The value's suffix, then `_ptr`: `bool_ptr` |
   | `ImVec2`, `ImVec4` | `vec2`, `vec4` |
   | A callback | `fn` |
   | A struct, or a pointer to one | Its type's snake case without `Im` or `ImGui`: `window`, `table_temp_data` |
   | A flags or enum type | The same: `input_flags` |
   | None, where the bare one takes some | `none` |

## Overloaded Functions

The names, as the rules above pick them, with the uses counted at `59cd7cafc` (library, demo, test suite). Methods
aren't listed: their type in their names tells them apart.

| Upstream | Bare | Others |
| --- | --- | --- |
| `Begin` | `begin` | |
| `BeginChild(str_id)`, `(id)` | `begin_child`: 178 | `begin_child_id`: 7 |
| `CheckboxFlags`, four integer types | `checkbox_flags[T]` | |
| `CollapsingHeader(label)`, `(label, p_visible)` | `collapsing_header`: 33 | `collapsing_header_bool_ptr`: 2 |
| `Combo(..., items_separated_by_zeros)`, `(..., items[])`, `(..., getter)` | `combo`: 18 | `combo_str_array`: 13, `combo_fn`: 3 |
| `GetColorU32(idx)`, `(ImVec4)`, `(ImU32)` | `get_color_u32`: 133 | `get_color_u32_vec4`: 18, `get_color_u32_u32`: 11 |
| `GetID(str)`, `(begin, end)`, `(ptr)`, `(int)` | `get_id`: 208 | `get_id_ptr`: 7, `get_id_int`: 3 |
| `GetIDWithSeed(begin, end, seed)`, `(n, seed)` | `get_id_with_seed`: 3 | `get_id_with_seed_int`: 1 |
| `GetIO()`, `(ctx)`; `GetPlatformIO()`, `(ctx)` | `get_io`, `get_platform_io` | |
| `IsKeyChordPressed(chord)`, internal `(chord, flags, owner_id)` | `is_key_chord_pressed` | `is_key_chord_pressed_input_flags` |
| `IsKeyDown(key)`, internal `(key, owner_id)` | `is_key_down` | `is_key_down_id` |
| `IsKeyPressed(key, repeat)`, internal `(key, flags, owner_id)` | `is_key_pressed` | `is_key_pressed_input_flags` |
| `IsKeyReleased(key)`, internal `(key, owner_id)` | `is_key_released` | `is_key_released_id` |
| `IsMouseClicked(button, repeat)`, internal `(button, flags, owner_id)` | `is_mouse_clicked` | `is_mouse_clicked_input_flags` |
| `IsMouseDoubleClicked`, `IsMouseDown`, `IsMouseReleased(button)`, internal `(button, owner_id)` | `is_mouse_double_clicked`, `is_mouse_down`, `is_mouse_released` | `is_mouse_double_clicked_id`, `is_mouse_down_id`, `is_mouse_released_id` |
| `IsPopupOpen(str_id)`, internal `(id)` | `is_popup_open` | `is_popup_open_id` |
| `IsRectVisible(size)`, `(rect_min, rect_max)` | `is_rect_visible`: 1 | `is_rect_visible_vec2`: 1 |
| `ListBox(..., items[])`, `(..., getter)` | `list_box`: 3 | `list_box_fn`: 1 |
| `MarkIniSettingsDirty()`, `(window)` | `mark_ini_settings_dirty`: 8, the window's | `mark_ini_settings_dirty_none`: 7 |
| `MenuItem(..., selected)`, `(..., p_selected)` | `menu_item`: 175 | `menu_item_bool_ptr`: 24 |
| `OpenPopup(str_id)`, `(id)` | `open_popup` | `open_popup_id` |
| `PlotHistogram`, `PlotLines(values)`, `(getter)` | `plot_histogram`, `plot_lines` | `plot_histogram_fn`, `plot_lines_fn` |
| `PushID(str)`, `(begin, end)`, `(ptr)`, `(int)` | `push_id`: 50 | `push_id_int`: 76, `push_id_ptr`: 9 |
| `PushStyleColor(idx, ImU32)`, `(idx, ImVec4)` | `push_style_color`, the `ImVec4`: 49 | `push_style_color_u32`: 9 |
| `PushStyleVar(idx, float)`, `(idx, ImVec2)` | `push_style_var`, the `ImVec2`: 78 | `push_style_var_float`: 28 |
| `RadioButton(label, active)`, `(label, v, v_button)` | `radio_button`, the `int*`: 38 | `radio_button_bool`: 22 |
| `Selectable(..., selected)`, `(..., p_selected)` | `selectable`: 129 | `selectable_bool_ptr`: 15 |
| `SetItemKeyOwner(key)`, internal `(key, flags)` | `set_item_key_owner` | `set_item_key_owner_input_flags` |
| `SetScrollX`, `SetScrollY`, `SetScrollFromPosX`, `SetScrollFromPosY`, internal with a window first | `set_scroll_x` and so on | `set_scroll_x_window` and so on |
| `SetWindowCollapsed`, `SetWindowPos`, `SetWindowSize`, `SetWindowFocus`, with a name first, internal with a window first | `set_window_pos` and so on | `set_window_pos_str`, `set_window_pos_window` and so on |
| `Shortcut(chord, flags)`, internal `(chord, flags, owner_id)` | `shortcut` | `shortcut_id` |
| `TabBarQueueFocus(tab_bar, tab)`, `(tab_bar, tab_name)` | `tab_bar_queue_focus`: 6 | `tab_bar_queue_focus_str`: 2 |
| `TabItemCalcSize(label, ...)`, `(window)` | `tab_item_calc_size`: 5 | `tab_item_calc_size_window`: 3 |
| `TableGcCompactTransientBuffers(table)`, `(temp_data)` | `table_gc_compact_transient_buffers`: 1 | `table_gc_compact_transient_buffers_table_temp_data`: 1 |
| `TableGetColumnName(column_n)`, internal `(table, column_n)` | `table_get_column_name` | `table_get_column_name_table` |
| `TreeNode(label)`, `(str_id, fmt, ...)`, `(ptr_id, fmt, ...)`, and `TreeNodeV` | `tree_node`: 157 | `tree_node_str`: 24, `tree_node_ptr`: 14 |
| `TreeNodeEx(label, flags)`, `(str_id, flags, fmt, ...)`, `(ptr_id, flags, fmt, ...)`, and `TreeNodeExV` | `tree_node_ex`: 41 | `tree_node_ex_str`: 4, `tree_node_ex_ptr`: 9 |
| `TreePush(str_id)`, `(ptr_id)` | `tree_push` | `tree_push_ptr` |
| `Value(prefix, bool)`, `(int)`, `(unsigned int)`, `(float)` | `value` | `value_int[T]`, the two integers; `value_float` |

Where no count is given, the bare one is decided before counting: by the header, the ID rule, or a merge.

Upstream's helpers and methods that are overloaded, named by the same rules (overloads that differ only by a number
type, float and double too, are one generic):

| Upstream | Bare | Others |
| --- | --- | --- |
| `ImFloor`, `ImTrunc`, `ImRoundSigned(float)`, `(ImVec2)` | `im_floor` and so on | `im_floor_vec2` and so on |
| `ImLengthSqr(ImVec2)`, `(ImVec4)` | `im_length_sqr` | `im_length_sqr_vec4` |
| `ImIsPowerOfTwo`, `ImSign`, `ImMod`, number types | `im_is_power_of_two`, `im_sign`, `im_mod[T]` | |
| `ImLowerBound(ImGuiStoragePair*, ...)`, `(int*, ...)` | `im_lower_bound` | `im_lower_bound_int` |
| `ImTextCountUtf8BytesFromChar(c)`, `(begin, end)` | `im_text_count_utf8_bytes_from_char` | `im_text_count_utf8_bytes_from_char_str` |
| `GetForegroundDrawList(viewport)`, internal `(window)` | `get_foreground_draw_list` | `get_foreground_draw_list_window` |
| `GetKeyData(key)`, `(ctx, key)` | `get_key_data`, merged | |
| `ItemSize(ImVec2, ...)`, `(ImRect, ...)` | `item_size` | `item_size_rect` |
| `ImRect::Add`, `Contains(ImVec2)`, `(ImRect)` | `rect_add`, `rect_contains` | `rect_add_rect`, `rect_contains_rect` |
| `ImRect::Expand(float)`, `(ImVec2)` | `rect_expand` | `rect_expand_vec2` |
| `ImDrawList::AddText(pos, ...)`, `(font, size, pos, ...)` | `draw_list_add_text` | `draw_list_add_text_font` |
| `ImGuiWindow::GetID(str)`, `(ptr)`, `(int)` | `window_get_id` | `window_get_id_ptr`, `window_get_id_int` |

stb_textedit's hooks in `imgui_widgets.cpp` keep the names stb calls them by: `IMSTB_TEXTEDIT_GETNEXTCHARINDEX_IMPL` is
`imstb_textedit_getnextcharindex`, `STB_TEXTEDIT_MOVEWORDLEFT_IMPL` is `stb_textedit_movewordleft`, and so on.

## Writing the Code

* **The context is `g : ptr[mut ImGuiContext]`, the first parameter of every function that reads upstream's
  `GImGui`.** Hemera has no mutable globals. It isn't kept in Hemera's context either: what the bounds checks know a
  call leaves is tied to the pointers it's given, so the context's arrays stay proven only as a parameter, and each
  thread passes its own context rather than sharing one. Which functions read it is worked out over upstream's calls,
  so a function that calls one that does takes `g` too, a method included: `g` first, then the struct. A function
  that takes upstream's `ImGuiContext* ctx` takes `g` in its place, and so does a function type's parameter.
* **A struct that points back at its context copies `g.io.ctx`**: `window.ctx = g.io.ctx`, never `= g`. A `g`
  parameter can't be stored, since it could point at a caller's stack (`#escaping` would allow it, but every caller
  up the chain would need it too); what's read through it can, and `create_context` sets `io.ctx` from `new`.
  Upstream's methods read their struct's `Ctx` mostly for want of a `g`, and here they're given one.
* **Strings are `string`**, and text in a buffer the user edits is a `u8[]`.
* **Format strings are Hemera's** (`%` for each value, `%{.3}` for a precision): `Text("%d items", n)` is
  `text(g, "% items", n)`, and the demo's and tests' strings are written that way. So are the formats widgets show
  their values with: `SliderFloat("x", &v, 0, 1, "%.3f")` is `slider_float(g, "x", &v, 0, 1, "%{.3}")`, `"%08X"` is
  `"%{08X}"`, and `"%d"` is `"%"`. Upstream's helpers that read a format (`ImParseFormatFindStart`,
  `ImParseFormatPrecision` and the rest) read Hemera's, keeping their names.
* **C++ defaults stay defaults.** Hemera has default parameters, so no `Ex` function is made up for them; upstream's
  own `Ex` functions keep their names.
* **Upstream's `Im` helpers that Hemera or std already has aren't ported:** `ImMin`, `ImMax`, `ImClamp`, `ImLerp`,
  `ImSqrt`, `ImFabs`, `ImStrlen`, `ImVector` (a dynamic array), `ImFormatString` and the like are Hemera's own. A
  helper whose behavior is upstream's own, like `ImTrunc`, which casts toward zero, is kept with its `im_` name.
* **`ImVec2` and `ImVec4` are fixed arrays**, `alias f32[2]` and `alias f32[4]`: their arithmetic is built in, so
  upstream's operators aren't needed.
* **Style values and behavior stay upstream's**, so the demo and the suite's tests mean the same thing here.
* **Upstream's comments are kept**, their names changed to the port's. They explain the code, and they help find
  where a later diff goes. A name is changed where the port has it: `ImGui::NewFrame()`, `NavWindow`,
  `g.LastItemData.StatusFlags`, `ImGuiDir_Left`. Words that are names only by accident (`Fonts`, `Alpha`) and C++
  examples (`clipper.Begin(1000)`) stay as upstream wrote them.
* **The generator's guesses are checked as a section is ported**: a pointer parameter is non-null unless upstream
  defaulted it to NULL, but upstream's code may still take NULL (`PushFont(NULL, size)`), and a `const char*` is a
  `string`, where upstream may tell NULL from "" (then `string?`).
* **Defaults Hemera can't write in place**: a character is written as its number (`0x2E`, upstream's `'.'`); a string
  default of a `string?` field goes through a typed constant; an integer cast to an enum, like `ImGuiCol_COUNT` as an
  `ImGuiCol`, is set by the `make_` function or where the object is made, and the field's doc says so.
* **A change in behavior has a comment starting `// Upstream`**, saying what upstream does and why this doesn't, so
  a sync can find them all: `// Upstream points normals and sqr_lengths into one temp buffer; ...`.
* **A check that's only there for the bounds checks has a comment starting `// Bounds:`**, saying what the check
  can't prove without it, so they can be found and taken out as the checks prove more.
* **A function not ported yet has the body `not_ported("ImGui::BeginPopup isn't ported")`**, which ends the program
  saying so, and needs nothing after it, so every function upstream has can exist, and be called, before it's
  ported.
* **A suite test that needs what isn't ported yet skips itself**, with `needs(t, IMGUI_POPUPS_PORTED)?` first: each
  section's file has its constant, named for the file, set true when it's all ported. A run passes, its skipped count
  is what's left, and finishing a section turns its tests on.
* **A call into a section that isn't ported yet, on a path every frame takes, is gated on its constant**, so it
  doesn't stop the program: `if IMGUI_KEYBOARD_GAMEPAD_NAVIGATION_PORTED { nav_update(g) }`, with
  `// Until <section> is ported` above it. The gate goes when the section lands, in the library and the demo alike,
  with its `else` saying what isn't ported; `grep -rn '_PORTED'` finds them (a gate may be one term of an `&&`).
  A gate is on the constant only: never on a condition of its own (`if g.log_enabled`) that upstream doesn't have.
* **A workaround for a problem in Hemera itself has a comment starting `// Hemera:`**, saying what it works around, so
  it can be taken out when Hemera is fixed. Only for that: a choice of the port's own (a check upstream skips, a read
  that takes more digits) is an `// Upstream` note.
* **The OS is reached through std**, never a foreign call of the port's own, where std can do it (files, processes,
  standard output). Where it can't and the call is small, upstream's call is declared `#foreign` beside its only
  caller, under the `#if OS == ...` that stands for upstream's `#if defined(_WIN32)`, with a comment saying std has
  none: `OutputDebugStringA` in `imgui_debug_log.hsc`. Anything bigger (IME) isn't ported, and
  What Isn't Ported says so.
* **A pointer is never cast to an integer and back** (`cast[ptr[T]](cast[uintptr](p) + ...)`, a node's address as
  selection user data): Hemera's checks stop at the integer, and dereferencing what comes back is undefined behavior.
  Index a `ptr[T]?` array through `view_of(p, count)`, offset a `rawptr` by adding a `usize` to it, keep an index or an
  ID where upstream keeps an address and look it up, and reach a heap object through `g.io.ctx`. A pointer isn't cast
  to an integer to subtract either (Hemera has no pointer difference): compare pointers, or keep the index. An integer
  upstream passes only as an ID (`(void*)(intptr_t)n` to `PushID`/`TreeNode`) may stay a `rawptr` of it, never read.
* **A result upstream never returns null isn't optional** (`GetViewportPlatformMonitor`, `FindOrCreateColumns`), and a
  parameter upstream accepts NULL for is (`TableHeader(NULL)`): read the upstream function, not the skeleton's guess.
* **Upstream's `IM_ASSERT_USER_ERROR(expr, msg)` is `im_assert_user_error(g, expr, msg)`**, which returns whether
  `expr` held after reporting the error the way the context is set to; its `_RET` form is
  `if !im_assert_user_error(g, expr, msg) { return void }`. `IM_DEBUG_BREAK` is `intrinsics.trap()`.
* **Where upstream hands out a pointer into a text, the port gives the rest of the text from there**, a `string`, and
  a position kept for later is a byte offset (`usize`), never a pointer: a pointer into a struct dangles once the
  struct is copied, as `ImGuiTextFilterItem.begin` would.
* **User data a callee keeps (`void* user_data` stored for a callback) is `#escaping`**, so a caller passes a pointer
  to the heap, never one of its own parameters: the test driver keeps `heap_self` for this. A struct that only lives
  for a call and points at the caller's state (`ImGuiInputTextCallbackData`, `ImGuiSelectionExternalStorage`) is
  `#scoped` instead, so a caller can point it at its locals, as upstream's do.
* **A zero-terminated text in a buffer is read with `text_before_zero`**, and a window's name with `window_name`,
  never `string_of_bytes(window.name)`: the buffer holds the 0, and after a rename to a shorter name the old tail.
* **`get_current_window` where upstream calls `GetCurrentWindow()`**, which marks the window written to (an implicit
  window is only drawn once it's written to). Where upstream calls `GetCurrentWindowRead()` or reads
  `g.CurrentWindow` trusting it's set, `current_window_must(g)`, which only reads; `g.current_window` itself where
  upstream checks it for null.
* **A gate or `// Upstream` note waiting on a section is looked at again when that section lands**, and so is the code
  around a gated call: when the gate skips a function that clears state every frame (`nav_update`), whatever else sets
  that state needs clearing where the call would have been.
* **`IM_ASSERT_USER_ERROR` is always `im_assert_user_error`**, never spelled out by hand.
* **Draw lists, the atlas and fonts take no `g`**: a draw list reaches its context through its shared data
  (`data.context_`), as upstream's do, and the atlas logs through the context it was given. A draw list is made with
  `make_draw_list` (or given its shared data with `draw_list_set_draw_list_shared_data`), never by setting `.data`,
  which would skip registering it with the shared data. Code with no `g` reports a user error with
  `im_font_atlas_assert_user_error`.
* **Where upstream's constructor zeroes a field** (a `memset`, or nothing), the field's default is zero, though the
  object is always set up before use.
* **A table is a constant array**, written out (`offset_of`, `+` of constant strings and `&&` work in one), or made
  by a `#run` function when it has to be worked out; a lookup in it returns the entry by value: a pointer into a
  constant can't be handed out. Upstream's `IM_STATIC_ASSERT` on its count is an `#assert` beside it.

Hemera idioms that come up translating upstream's C++:

* A vector literal is `f32.[x, y]`: `ImVec2.[x, y]` reads as an array of `ImVec2`, and an untyped `.[x, y]` isn't
  accepted.
* `while (c) { ... }` is `loop { ... } while c` (which checks `c` before each pass) or a `for`; `do { ... } while (c)`
  is `loop #at_least_once { ... } while c`; a backward loop is `for i in 0..<n #reverse`. `#elif` is `#else_if`.
* `ImMin`, `ImMax` and `ImLerp` on vectors are std's `linalg.minimum`, `linalg.maximum` and `linalg.lerp`, not
  helpers of the port's own.
* `if (T* p = f())` is `p := f() or_else ...` or a `match`; `or_else break` and `or_else return` don't compile, and a
  `match` can't be the right-hand side of an assignment or of `&&`, so those become a `match` statement.
* Two values written together in a format are `%1%2`, since `%%` is a literal `%`.
* A parameter named like a builtin (`clamp`) or an import (`text_buffer`) hides it: rename the parameter, or import
  as another name.
* The bounds checks forget what they knew of an array across a call, `testing.expect` included: in a test, read an
  element through a helper that checks its index, or copy the value out first.
* `ImClamp` on a number is base's `clamp`, which, as `ImClamp` does, gives `low` when the bounds are inverted.
  `linalg.clamp` on vectors is `minimum(maximum(...))` and gives `high` there: use it only where the bounds can't be
  inverted, and `clamp` on each component otherwise.
* `hemera-format` rewraps a `/* */` block's lines as paragraphs, so upstream's trailing `// note` on a code example
  in a comment runs into the next line: put such a note on its own line above, and keep list items as `- ` bullets
  (continuation lines indented under them), which it leaves alone.
* A generic parameter that the arguments already bind isn't also given in brackets: `im_mod(a, b)`, not
  `im_mod[f32](a, b)`, which warns (W4000).

## The Test Suite

`test_suite` ports upstream's test suite test by test, in upstream's order: each test is a `#test` of upstream's name,
with its GUI and test functions, and starts with `needs(t, ...)?` until the sections it uses are ported. Run it with
`hemera --test test_suite` here; a run passes, and its skipped count is what's left.

The engine those tests run on isn't MIT, so the driver is the port's own, a package any tests can import,
`test_driver`: `context.hsc` runs tests, and `context_items.hsc`, `context_input.hsc` and `context_tables.hsc` act on
windows, items, input and tables. A test over an application's own windows gives them as `ImGuiTest.app`. It has the `ImGuiTestContext` methods the tests call, snake case, the context first (`ctx->ItemClick("OK")` is
`item_click(ctx, "OK")`, and `ctx->ItemClick(id)` is `item_click_id(ctx, id)`). A test drives the frames itself, so
there are no coroutines: `yield`
renders the open frame, starts the next and runs the GUI function. Items are found through upstream's test engine
hooks, which are function values in the context (`g.test_engine_hooks`), called where upstream's
`IMGUI_TEST_ENGINE_ITEM_ADD`, `_ITEM_INFO` and `_LOG` are; a null hook is skipped. The driver's own tests are in
`test_driver/driver_tests.hsc`. A test with `ImGuiTestFlags_RequireViewports` runs with viewports enabled over mock
platform windows (`driver_viewports.hsc`, its API at its top), as upstream's suite runs its viewport tests with
`-viewport-mock`.

A driver method does all its upstream counterpart is asked to: `window_resize` focuses the window and checks the grip
is hovered before it drags, as the suite expects, since a shortcut that happens to pass leaves a test checking
nothing. A test's `needs` names every section whose functions it reaches, the widgets it draws included (and
`Scrollbar`, through any resize or scroll), not one gate for the file. A test relying on Ctrl sets
`config_mac_osx_behaviors = false`, since upstream defaults it to true on macOS. The port's own tests share their
fixtures through `test_fixtures.hsc`. Mouse positions are floored as they're queued (`AddMousePosEvent`), so a test
aims at whole pixels and expects the floored position back.

When a section's `*_PORTED` turns true, every test that names it starts running, the port's own and the suite's: run
both, and give a test that now reaches another section's stub (a window's scrollbar reaching Widgets: Main, say) that
section in its `needs` or skip too. A test's own `if !X_PORTED { skip }` and `if X_PORTED { ... } else { ... }`
workarounds go once `X_PORTED` is true.

## What Isn't Ported

* **Obsolete and deprecated API.** Names upstream keeps only for compatibility, like `IMGUI_DISABLE_OBSOLETE_*`'s,
  aren't here; the port has only the current ones.
* **C and C++ build details**: `imconfig.h`'s options (the port is as upstream is with none set, but `ImWchar` is
  32 bits, the obsolete API is never there, as with `IMGUI_DISABLE_OBSOLETE_FUNCTIONS`, and what upstream compiles
  only with `IMGUI_ENABLE_TEST_ENGINE` always is, its hooks null until a test engine sets them; code that differs
  from upstream's default build for these says so in an `// Upstream` note), compiler warnings, debugger hints,
  `IM_ASSERT` (Hemera's `assert`), and `ImVec2`'s operators.
* **Upstream's backends**, but `imgui_impl_vulkan` (backends/vulkan) and the parts of `imgui_impl_win32` that
  backends/window has. The port has its own others, over what Hemera has.
* **Upstream's OS-specific defaults (PLATFORM DEPENDENT HELPERS) and C's stdio.** The defaults use only what Hemera's
  std has: the clipboard is upstream's in-context fallback on every OS (the window backend installs
  handlers for the system's, over std/window), open-in-shell runs `xdg-open`, `open` or, for Windows' ShellExecuteW, `rundll32
  url.dll,FileProtocolHandler` through std:os's `run_process` (the path one argument, never parsed by a shell), and
  the IME handler is upstream's no-op (Win32's needs Imm32). Log files are std:os's, and `log_to_tty` writes through
  std:io, as std:os has no file for standard output. The one OS call std has no counterpart for, the debug log's
  `OutputDebugStringA`, is declared `#foreign` beside its caller (Writing the Code).
* **`stb_truetype`, and `stb_decompress` with it.** Glyphs are drawn with std/fonts and std/canvas; `stb_rect_pack` is
  ported, as the atlas's packer. The default fonts are embedded uncompressed, so `AddFontFromMemoryCompressedTTF` and
  `AddFontFromMemoryCompressedBase85TTF` stay stubs, and a section counts as ported without what this list leaves out.
* **The test engine**, as above.

Where upstream fixes a problem the port can't have, the fix is skipped.

## Licenses

The port is a translation of other people's code, so it keeps their notices. Each ported file's header says which
upstream file it's from and the license it's under.

| What | From | License | Its notice |
| --- | --- | --- | --- |
| The library, the demo | Dear ImGui, Copyright (c) 2014-2026 Omar Cornut | MIT | `LICENSE.txt` |
| `stb_textedit.hsc` | `imstb_textedit.h`: stb_textedit.h, Copyright (c) 2017 Sean Barrett, as Dear ImGui modified it | MIT or public domain | Upstream's license block, kept at the end of the file |
| `stb_rect_pack.hsc` | `imstb_rectpack.h`: stb_rect_pack.h, Copyright (c) 2017 Sean Barrett, as Dear ImGui modified it | MIT or public domain | Upstream's license block, kept at the end of the file |
| The default fonts' data | `fonts/ProggyClean.ttf`: ProggyClean, Copyright (c) 2004, 2005 Tristan Grimmer; `fonts/ProggyForever-Regular-minimal.ttf`: ProggyForever, Copyright (c) 2026 Disco Hello, Copyright (c) 2019, 2023 Tristan Grimmer; both decoded from the arrays in `imgui_draw.cpp` | MIT | `fonts/LICENSE.txt`, and upstream's comments, kept above each font's constant in `draw_default_font_data.hsc` |
| `test_suite` | `imgui_test_suite`, Copyright (c) 2018-2026 Omar Cornut; and `test_driver`'s mock viewports (`driver_viewports.hsc`), from the test engine's `shared/imgui_app.cpp`, by the same author under the same license | MIT | `LICENSE.txt` in each, a copy of the suite's own (`shared/LICENSE.txt` is the same text) |

Not used, and not copied, translated or paraphrased: the test engine itself (`imgui_test_engine/`, under the Dear
ImGui Test Engine License), implot, the rest of `shared/imgui_app`, and the suite's NotoSans (OFL) and Roboto (Apache
2.0) fonts. `test_driver` is the port's own, written from what the suite's tests ask of it, but for its mock
viewports, ported from `shared/imgui_app.cpp` (MIT).

## The Vulkan Backend

`backends/vulkan` is `backends/imgui_impl_vulkan.cpp` and `.h`, ported by the rules above, with these of its own:

* **Names**: `ImGui_ImplVulkan_RenderDrawData` is `render_draw_data`, `ImGui_ImplVulkanH_CreateOrResizeWindow` is
  `h_create_or_resize_window`, and a static's name loses the prefix the same way (`CreateOrResizeBuffer` is
  `create_or_resize_buffer`). Types drop the prefix (`ImGui_ImplVulkan_InitInfo` is `InitInfo`) and the helpers' keep
  their H (`ImGui_ImplVulkanH_Window` is `HWindow`). Fields keep upstream's names, as `vendor:vulkan`'s do.
* **The context**: a function that reads upstream's current context takes `g` first; a draw callback reaches it
  through its draw list, `parent_list._data.context_`. Upstream's global function table, `g_Functions`, is the
  caller's `Functions`, which `load_functions` fills and `init` is given.
* **Left out**: descriptor heap mode (`VK_EXT_descriptor_heap` is newer than `vendor:vulkan`'s registry) and
  `IMGUI_IMPL_VULKAN_USE_LOADER` or Volk (`vendor:vulkan` links the loader). Dynamic rendering is always there.
* **The `h_*` helpers that check a call's result take an optional context first**: upstream's hand the result to the
  current context's `CheckVkResultFn`, so the port's take `g : ptr[mut ImGuiContext]?`. Without one (the example
  calls them before it makes its context), a failure goes unheard, as upstream's.
* **Optional where upstream checks sType**: `vendor:vulkan`'s structs start with their `sType` set, so
  `PipelineRenderingCreateInfo` and the custom shaders' create infos are optionals, used when given.
* **What a create info points at comes from an arena** (`std:memory`'s `new_value`): the create info can be a local,
  but a pointer in it to another local is a pointer into the stack escaping (docs/memory.md, Pointers to the Stack).
* **Shaders**: `shaders.hsc` is written by `tools/vulkan_shaders.py` from upstream's arrays (below).
* **Tests** need a Vulkan device: `test_device.hsc` opens one with no window, with the validation layer when it's
  installed, and a test fails on anything the layer reports. Without a device they skip. They're built through the
  build package, `hemera build --targets=tests` in `backends/vulkan`, which finds `vulkan-1.lib` from `VULKAN_SDK`,
  and run as `build/bin/imgui_impl_vulkan_tests`. They pass on Windows, on Linux under X11 and on macOS, over MoltenVK
  and KosmicKrisp; for a system other than the one that builds them, the command line gives the target and where its
  loader is (vendor/vulkan/_generator/README.md, Linking).
* **Surfaces**: a platform backend's `platform_create_vk_surface` is the program's, as upstream's example has it;
  `vendor:vulkan/window` makes one on any std/window window, as `examples/vulkan` does.

## Tools

`tools/vulkan_shaders.py <upstream>` writes `backends/vulkan/shaders.hsc` from `imgui_impl_vulkan.cpp`'s SPIR-V
arrays, after checking each against its GLSL compiled with `glslangValidator` (instructions compared in any order, as
glslang releases order decorations differently); `--check` only compares, for a sync.

`tools/overload_uses.py` counts the calls to each overload, from clang's AST of upstream's sources:

```
clang++ -std=c++17 -fsyntax-only -Xclang -ast-dump -I. imgui.cpp > imgui.txt
python tools/overload_uses.py names.txt lib=imgui.txt demo=imgui_demo.txt suite=imgui_tests_core.txt ...
```

`names.txt` lists the names to count, one to a line. The test suite's files need the test engine's folders and
upstream's `backends` on the include path, and `-DIMGUI_ENABLE_TEST_ENGINE -DIMGUI_BROKEN_TESTS=0`.

`tools/skeleton.py` wrote the port's first files, once, from clang's JSON AST of upstream at `59cd7cafc`: every type,
enum, flag and constant of the headers, and every function as a stub, by the rules above. It isn't run again (later
commits come over as diffs), but it's kept as the record of how each declaration was translated, and for checking a
whole header against the port. Its use is at its top; `tools/extract.py` cuts the AST down to upstream's own files.
