package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: InputText, InputTextMultiline, InputTextWithHint
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_INPUT_TEXT_PORTED :: false

// [SECTION] Widgets: InputText, InputTextMultiline, InputTextWithHint

/** stb_textedit's newline, and its keys: upstream's macros, the values imgui_widgets.cpp gives them. */
STB_TEXTEDIT_NEWLINE : u8 : '\n'
STB_TEXTEDIT_K_LEFT      :: 0x200000
STB_TEXTEDIT_K_RIGHT     :: 0x200001
STB_TEXTEDIT_K_UP        :: 0x200002
STB_TEXTEDIT_K_DOWN      :: 0x200003
STB_TEXTEDIT_K_LINESTART :: 0x200004
STB_TEXTEDIT_K_LINEEND   :: 0x200005
STB_TEXTEDIT_K_TEXTSTART :: 0x200006
STB_TEXTEDIT_K_TEXTEND   :: 0x200007
STB_TEXTEDIT_K_DELETE    :: 0x200008
STB_TEXTEDIT_K_BACKSPACE :: 0x200009
STB_TEXTEDIT_K_UNDO      :: 0x20000A
STB_TEXTEDIT_K_REDO      :: 0x20000B
STB_TEXTEDIT_K_WORDLEFT  :: 0x20000C
STB_TEXTEDIT_K_WORDRIGHT :: 0x20000D
STB_TEXTEDIT_K_PGUP      :: 0x20000E
STB_TEXTEDIT_K_PGDOWN    :: 0x20000F
STB_TEXTEDIT_K_SHIFT     :: 0x400000

/*
 * If you want to use InputText() with std::string or any custom dynamic string type, use the wrapper in
 * misc/cpp/imgui_stdlib.h/.cpp!
 */
input_text :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    buf : mut u8[],
    flags : ImGuiInputTextFlags = 0,
    callback : ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    not_ported("InputText isn't ported")
}

input_text_multiline :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    buf : mut u8[],
    size : ImVec2,
    flags : ImGuiInputTextFlags = 0,
    callback : ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    not_ported("InputTextMultiline isn't ported")
}

input_text_with_hint :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    hint : string,
    buf : mut u8[],
    flags : ImGuiInputTextFlags = 0,
    callback : ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    not_ported("InputTextWithHint isn't ported")
}

input_text_calc_text_size :: fn(
    g : ptr[mut ImGuiContext],
    text_begin : string,
    text_end_display : string,
    out_remaining : string[],
    out_offset : ptr[mut ImVec2],
    flags : ImDrawTextFlags
) -> ImVec2 {
    not_ported("InputTextCalcTextSize isn't ported")
}

stb_textedit_stringlen :: fn(obj : ptr[ImGuiInputTextState]) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_STRINGLEN isn't ported")
}

stb_textedit_getchar :: fn(obj : ptr[ImGuiInputTextState], idx : i32) -> u8 {
    not_ported("ImStb::STB_TEXTEDIT_GETCHAR isn't ported")
}

stb_textedit_getwidth :: fn(obj : ptr[mut ImGuiInputTextState], line_start_idx : i32, char_idx : i32) -> f32 {
    not_ported("ImStb::STB_TEXTEDIT_GETWIDTH isn't ported")
}

// Upstream's static: static char    STB_TEXTEDIT_NEWLINE = '\n'

stb_textedit_layoutrow :: fn(r : ptr[mut StbTexteditRow], obj : ptr[mut ImGuiInputTextState], line_start_idx : i32) {
    not_ported("ImStb::STB_TEXTEDIT_LAYOUTROW isn't ported")
}

imstb_textedit_getnextcharindex :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::IMSTB_TEXTEDIT_GETNEXTCHARINDEX_IMPL isn't ported")
}

imstb_textedit_getprevcharindex :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::IMSTB_TEXTEDIT_GETPREVCHARINDEX_IMPL isn't ported")
}

im_char_is_separator_w :: fn(c : u32) -> bool {
    not_ported("ImStb::ImCharIsSeparatorW isn't ported")
}

is_word_boundary_from_right :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::is_word_boundary_from_right isn't ported")
}

is_word_boundary_from_left :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::is_word_boundary_from_left isn't ported")
}

stb_textedit_movewordleft :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_MOVEWORDLEFT_IMPL isn't ported")
}

stb_textedit_movewordright_mac :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_MOVEWORDRIGHT_MAC isn't ported")
}

stb_textedit_movewordright_win :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_MOVEWORDRIGHT_WIN isn't ported")
}

stb_textedit_movewordright :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_MOVEWORDRIGHT_IMPL isn't ported")
}

// Reimplementation of stb_textedit_move_line_start()/stb_textedit_move_line_end() which supports word-wrapping.
stb_textedit_movelinestart :: fn(
    obj : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    cursor : i32
) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_MOVELINESTART_IMPL isn't ported")
}

stb_textedit_movelineend :: fn(
    obj : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    cursor : i32
) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_MOVELINEEND_IMPL isn't ported")
}

stb_textedit_deletechars :: fn(obj : ptr[mut ImGuiInputTextState], pos : i32, n : i32) {
    not_ported("ImStb::STB_TEXTEDIT_DELETECHARS isn't ported")
}

stb_textedit_insertchars :: fn(obj : ptr[mut ImGuiInputTextState], pos : i32, new_text : u8[]) -> i32 {
    not_ported("ImStb::STB_TEXTEDIT_INSERTCHARS isn't ported")
}

/*
 * stb_textedit internally allows for a single undo record to do addition and deletion, but somehow, calling
 * the stb_textedit_paste() function creates two separate records, so we perform it manually. (FIXME: Report to
 * nothings/stb?)
 */
stb_textedit_replace :: fn(
    str : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    text : string,
    text_len : i32
) {
    not_ported("ImStb::stb_textedit_replace isn't ported")
}

/** Cannot be inline because we call in code in stb_textedit.h implementation */
input_text_state_on_key_pressed :: fn(
    g : ptr[mut ImGuiContext],
    input_text_state : ptr[mut ImGuiInputTextState],
    key : i32
) {
    not_ported("ImGuiInputTextState::OnKeyPressed isn't ported")
}

input_text_state_on_char_pressed :: fn(input_text_state : ptr[mut ImGuiInputTextState], c : u32) {
    not_ported("ImGuiInputTextState::OnCharPressed isn't ported")
}

// Those functions are not inlined in imgui_internal.h, allowing us to hide ImStbTexteditState from that header.
input_text_state_cursor_anim_reset :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    not_ported("ImGuiInputTextState::CursorAnimReset isn't ported")
}

input_text_state_cursor_clamp :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    not_ported("ImGuiInputTextState::CursorClamp isn't ported")
}

input_text_state_has_selection :: fn(input_text_state : ptr[ImGuiInputTextState]) -> bool {
    not_ported("ImGuiInputTextState::HasSelection isn't ported")
}

input_text_state_clear_selection :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    not_ported("ImGuiInputTextState::ClearSelection isn't ported")
}

input_text_state_get_cursor_pos :: fn(input_text_state : ptr[ImGuiInputTextState]) -> i32 {
    not_ported("ImGuiInputTextState::GetCursorPos isn't ported")
}

input_text_state_get_selection_start :: fn(input_text_state : ptr[ImGuiInputTextState]) -> i32 {
    not_ported("ImGuiInputTextState::GetSelectionStart isn't ported")
}

input_text_state_get_selection_end :: fn(input_text_state : ptr[ImGuiInputTextState]) -> i32 {
    not_ported("ImGuiInputTextState::GetSelectionEnd isn't ported")
}

input_text_state_set_selection :: fn(input_text_state : ptr[mut ImGuiInputTextState], start : i32, end : i32) {
    not_ported("ImGuiInputTextState::SetSelection isn't ported")
}

input_text_state_get_preferred_offset_x :: fn(input_text_state : ptr[ImGuiInputTextState]) -> f32 {
    not_ported("ImGuiInputTextState::GetPreferredOffsetX isn't ported")
}

input_text_state_select_all :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    not_ported("ImGuiInputTextState::SelectAll isn't ported")
}

input_text_state_reload_user_buf_and_select_all :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    not_ported("ImGuiInputTextState::ReloadUserBufAndSelectAll isn't ported")
}

input_text_state_reload_user_buf_and_keep_selection :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    not_ported("ImGuiInputTextState::ReloadUserBufAndKeepSelection isn't ported")
}

input_text_state_reload_user_buf_and_move_to_end :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    not_ported("ImGuiInputTextState::ReloadUserBufAndMoveToEnd isn't ported")
}

/*
 * Public API to manipulate UTF-8 text from within a callback.
 * FIXME: The existence of this rarely exercised code path is a bit of a nuisance.
 * Historically they existed because STB_TEXTEDIT_INSERTCHARS() etc. worked on our ImWchar
 * buffer, but nowadays they both work on UTF-8 data. Should aim to merge both.
 */
input_text_callback_data_delete_chars :: fn(
    input_text_callback_data : ptr[mut ImGuiInputTextCallbackData],
    pos : i32,
    bytes_count : i32
) {
    not_ported("ImGuiInputTextCallbackData::DeleteChars isn't ported")
}

input_text_callback_data_insert_chars :: fn(
    input_text_callback_data : ptr[mut ImGuiInputTextCallbackData],
    pos : i32,
    text : string
) {
    not_ported("ImGuiInputTextCallbackData::InsertChars isn't ported")
}

push_password_font :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PushPasswordFont isn't ported")
}

pop_password_font :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopPasswordFont isn't ported")
}

// Return false to discard a character.
input_text_filter_character :: fn(
    g : ptr[mut ImGuiContext],
    state : ptr[mut ImGuiInputTextState],
    p_char : ptr[mut u32],
    callback : ImGuiInputTextCallback,
    user_data : rawptr,
    input_source_is_clipboard : bool
) -> bool {
    not_ported("InputTextFilterCharacter isn't ported")
}

/*
 * Find the shortest single replacement we can make to get from old_buf to new_buf
 * Note that this doesn't directly alter state->TextA, state->TextLen. They are expected to be made valid separately.
 * FIXME: Ideally we should transition toward (1) making InsertChars()/DeleteChars() update undo-stack (2) discourage
 * (and keep reconcile) or obsolete (and remove reconcile) accessing buffer directly.
 */
input_text_reconcile_undo_state :: fn(
    state : ptr[mut ImGuiInputTextState],
    old_buf : string,
    old_length : i32,
    new_buf : string,
    new_length : i32
) {
    not_ported("InputTextReconcileUndoState isn't ported")
}

/*
 * As InputText() retains textual data and we currently provide a path for users to not retain it (via local variables)
 * we need some form of hook to reapply data back to user buffer on deactivation frame. (#4714)
 * It would be more desirable that we discourage users from taking advantage of the "user not retaining data" trick,
 * but that is more likely to be attractive when we do have _NoLiveEdit flag available.
 */
input_text_deactivate_hook :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("InputTextDeactivateHook isn't ported")
}

im_lower_bound_int :: fn(in_begin : ptr[mut i32], in_end : ptr[mut i32], v : i32) -> ptr[mut i32]? {
    not_ported("ImLowerBound isn't ported")
}

/*
 * FIXME-WORDWRAP: Bundle some of this into ImGuiTextIndex and/or extract as a different tool?
 * 'max_output_buffer_size' happens to be a meaningful optimization to avoid writing the full line_index when not
 * necessarily needed (e.g. very large buffer, scrolled up, inactive)
 */
input_text_line_index_build :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiInputTextFlags,
    line_index : ptr[mut ImGuiTextIndex],
    buf : string,
    wrap_width : f32,
    max_output_buffer_size : i32,
    out_buf_end : string[]
) -> i32 {
    not_ported("InputTextLineIndexBuild isn't ported")
}

input_text_line_index_get_pos_offset :: fn(
    g : ptr[mut ImGuiContext],
    state : ptr[mut ImGuiInputTextState],
    line_index : ptr[mut ImGuiTextIndex],
    buf : string,
    cursor_n : i32
) -> ImVec2 {
    not_ported("InputTextLineIndexGetPosOffset isn't ported")
}

/*
 * Edit a string of text
 * - buf_size accounts for the zero-terminator, so a buf_size of 6 can hold "Hello" but not "Hello!".
 * This is so we can easily call InputText() on static arrays using ARRAYSIZE().
 * Note that in std::string world, capacity() would omit 1 byte used by the zero-terminator.
 * - When active, hold on a privately held copy of the text (and apply back to 'buf'). So changing 'buf' while the
 *   InputText is active has no effect.
 * - If you want to use InputText() with std::string or any custom dynamic string type, use the wrapper in
 *   misc/cpp/imgui_stdlib.h/.cpp!
 */
input_text_ex :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    hint : string,
    buf : u8[],
    size_arg : ImVec2,
    flags : ImGuiInputTextFlags,
    callback : ImGuiInputTextCallback,
    callback_user_data : rawptr
) -> bool {
    not_ported("InputTextEx isn't ported")
}

debug_node_input_text_state :: fn(g : ptr[mut ImGuiContext], state : ptr[mut ImGuiInputTextState]) {
    not_ported("DebugNodeInputTextState isn't ported")
}
