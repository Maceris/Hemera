package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ERROR CHECKING, STATE RECOVERY
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_ERROR_CHECKING_PORTED :: false

// [SECTION] ERROR CHECKING, STATE RECOVERY

/*
 * Verify ABI compatibility between caller code and compiled version of Dear ImGui. This helps detect some build issues.
 * Called by IMGUI_CHECKVERSION().
 * Verify that the type sizes are matching between the calling file's compilation unit and imgui.cpp's compilation unit
 * If this triggers you have mismatched headers and compiled code versions.
 * - It could be because of a build issue (using new headers with old compiled code)
 * - It could be because of mismatched configuration #define, compilation settings, packing pragma etc.
 * THE CONFIGURATION SETTINGS MENTIONED IN imconfig.h MUST BE SET FOR ALL COMPILATION UNITS INVOLVED WITH DEAR IMGUI.
 * Which is why it is required you put them in your imconfig file (and NOT only before including imgui.h).
 * Otherwise it is possible that different compilation units would see different structure layouts.
 * If you don't want to modify imconfig.h you can use the IMGUI_USER_CONFIG define to change filename.
 */
debug_check_version_and_data_layout :: fn(
    version : string,
    sz_io : usize,
    sz_style : usize,
    sz_vec2 : usize,
    sz_vec4 : usize,
    sz_vert : usize,
    sz_idx : usize
) -> bool {
    not_ported("DebugCheckVersionAndDataLayout isn't ported")
}

/*
 * Until 1.89 (August 2022, IMGUI_VERSION_NUM < 18814) it was legal to use SetCursorPos()/SetCursorScreenPos()
 * to extend contents size of our parent container (e.g. window contents size, which is used for auto-resizing
 * windows, table column contents size used for auto-resizing columns, group size).
 * This was causing issues and ambiguities and we needed to retire that.
 * 2022/08/05 (1.89): extending contents size boundaries REQUIRES AN ITEM TO BE SUBMITTED. However we gated the new
 * logic behind a '#ifndef IMGUI_DISABLE_OBSOLETE_FUNCTIONS' block. 2025/06/25 (1.92): removed the legacy path and
 * turned it into an assert. It was a mistake that there was a #ifndef before: our obsolescence schedule gets pushed
 * back a bit more :( Previously this would make the window content size ~200x200:
 * Begin(...) + SetCursorScreenPos(GetCursorScreenPos() + ImVec2(200,200)) + End();                      // NOT OK
 * ANYMORE Instead, please submit an item:
 * Begin(...) + SetCursorScreenPos(GetCursorScreenPos() + ImVec2(200,200)) + Dummy(ImVec2(0,0)) + End(); // OK
 * Alternative:
 * Begin(...) + Dummy(ImVec2(200,200)) + End(); // OK
 * The assert below detects when the _last_ call in a window was a SetCursorPos() not followed by an Item,
 * and with a position that would grow the parent contents size.
 * Advanced:
 * - For reference, old logic was causing issues because it meant that SetCursorScreenPos(GetCursorScreenPos())
 * had a side-effect on layout! In particular this caused problems when computing group boundaries.
 * e.g. BeginGroup() + SomeItem() + SetCursorScreenPos(GetCursorScreenPos()) + EndGroup() would cause the
 * group to be taller because auto-sizing generally adds padding on bottom and right side.
 * - While this code is a little twisted, no-one would expect SetXXX(GetXXX()) to have a side-effect.
 * Using vertical alignment patterns would frequently trigger this sort of issue.
 * - See https://github.com/ocornut/imgui/issues/5548 for more details.
 */
error_check_using_set_cursor_pos_to_extend_parent_boundaries :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("ErrorCheckUsingSetCursorPosToExtendParentBoundaries isn't ported")
}

error_check_new_frame_sanity_checks :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("ErrorCheckNewFrameSanityChecks isn't ported")
}

error_check_end_frame_sanity_checks :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("ErrorCheckEndFrameSanityChecks isn't ported")
}

// Save current stack sizes. Called e.g. by NewFrame() and by Begin() but may be called for manual recovery.
error_recovery_store_state :: fn(g : ptr[mut ImGuiContext], state_out : ptr[mut ImGuiErrorRecoveryState]) {
    not_ported("ErrorRecoveryStoreState isn't ported")
}

/*
 * Chosen name "Try to recover" over e.g. "Restore" to suggest this is not a 100% guaranteed recovery.
 * Called by e.g. EndFrame() but may be called for manual recovery.
 * Attempt to recover full window stack.
 */
error_recovery_try_to_recover_state :: fn(g : ptr[mut ImGuiContext], state_in : ptr[ImGuiErrorRecoveryState]) {
    not_ported("ErrorRecoveryTryToRecoverState isn't ported")
}

/*
 * Called by e.g. End() but may be called for manual recovery.
 * Read '// Error Handling [BETA]' block in imgui_internal.h for details.
 * Attempt to recover from incorrect usage of BeginXXX/EndXXX/PushXXX/PopXXX calls.
 */
error_recovery_try_to_recover_window_state :: fn(g : ptr[mut ImGuiContext], state_in : ptr[ImGuiErrorRecoveryState]) {
    not_ported("ErrorRecoveryTryToRecoverWindowState isn't ported")
}

error_log :: fn(g : ptr[mut ImGuiContext], msg : string) -> bool {
    not_ported("ErrorLog isn't ported")
}

/*
 * Display an error tooltip when same ID as HoveredId was submitted multiple times.
 * See code in ItemHoverable() for an explanation of why we associate this error to HoveredId + code drawing of
 * rectangles over individual items instances.
 */
error_check_end_frame_finalize_error_tooltip :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("ErrorCheckEndFrameFinalizeErrorTooltip isn't ported")
}

// Pseudo-tooltip. Follow mouse until Ctrl is held. When Ctrl is held we lock position, allowing to click it.
begin_error_tooltip :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginErrorTooltip isn't ported")
}

end_error_tooltip :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndErrorTooltip isn't ported")
}
