package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section INPUTS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_INPUTS_PORTED :: false

// [SECTION] INPUTS

get_mod_for_lr_mod_key :: fn(key : ImGuiKey) -> ImGuiKeyChord {
    not_ported("GetModForLRModKey isn't ported")
}

fixup_key_chord :: fn(key_chord : ImGuiKeyChord) -> ImGuiKeyChord {
    not_ported("FixupKeyChord isn't ported")
}

get_key_data :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> ptr[mut ImGuiKeyData]? {
    not_ported("GetKeyData isn't ported")
}

// Upstream's static: static const char* const GKeyNames[] =

get_key_name :: fn(key : ImGuiKey) -> string {
    not_ported("GetKeyName isn't ported")
}

/*
 * Return untranslated names: on macOS, Cmd key will show as Ctrl, Ctrl key will show as super.
 * Lifetime of return value: valid until next call to same function.
 */
get_key_chord_name :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord) -> string {
    not_ported("GetKeyChordName isn't ported")
}

/*
 * t0 = previous time (e.g.: g.Time - g.IO.DeltaTime)
 * t1 = current time (e.g.: g.Time)
 * An event is triggered at:
 * t = 0.0f     t = repeat_delay,    t = repeat_delay + repeat_rate*N
 */
calc_typematic_repeat_amount :: fn(t0 : f32, t1 : f32, repeat_delay : f32, repeat_rate : f32) -> i32 {
    not_ported("CalcTypematicRepeatAmount isn't ported")
}

get_typematic_repeat_rate :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiInputFlags,
    repeat_delay : ptr[mut f32],
    repeat_rate : ptr[mut f32]
) {
    not_ported("GetTypematicRepeatRate isn't ported")
}

/*
 * Return value representing the number of presses in the last time period, for the given repeat rate
 * (most often returns 0 or 1. The result is generally only >1 when RepeatRate is smaller than DeltaTime, aka large
 * DeltaTime or fast RepeatRate)
 */
get_key_pressed_amount :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, repeat_delay : f32, repeat_rate : f32) -> i32 {
    not_ported("GetKeyPressedAmount isn't ported")
}

/*
 * Return 2D vector representing the combination of four cardinal direction, with analog value support (for e.g.
 * ImGuiKey_GamepadLStick* values).
 */
get_key_magnitude2d :: fn(
    g : ptr[mut ImGuiContext],
    key_left : ImGuiKey,
    key_right : ImGuiKey,
    key_up : ImGuiKey,
    key_down : ImGuiKey
) -> ImVec2 {
    not_ported("GetKeyMagnitude2d isn't ported")
}

/*
 * Rewrite routing data buffers to strip old entries + sort by key to make queries not touch scattered data.
 * Entries   D,A,B,B,A,C,B     --> A,A,B,B,B,C,D
 * Index     A:1 B:2 C:5 D:0   --> A:0 B:2 C:5 D:6
 * See 'Metrics->Key Owners & Shortcut Routing' to visualize the result of that operation.
 */
update_key_routing_table :: fn(g : ptr[mut ImGuiContext], rt : ptr[mut ImGuiKeyRoutingTable]) {
    not_ported("UpdateKeyRoutingTable isn't ported")
}

// owner_id may be None/Any, but routing_id needs to be always be set, so we default to GetCurrentFocusScope().
get_routing_id_from_owner_id :: fn(g : ptr[mut ImGuiContext], owner_id : ImGuiID) -> ImGuiID {
    not_ported("GetRoutingIdFromOwnerId isn't ported")
}

get_shortcut_routing_data :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord) -> ptr[mut ImGuiKeyRoutingData]? {
    not_ported("GetShortcutRoutingData isn't ported")
}

/*
 * Current score encoding
 * -        0: Never route
 * -        1: ImGuiInputFlags_RouteGlobal    (lower priority)
 * - 100..199: ImGuiInputFlags_RouteFocused   (if window in focus-stack)
 * 200: ImGuiInputFlags_RouteGlobal  | ImGuiInputFlags_RouteOverFocused
 * 300: ImGuiInputFlags_RouteActive or ImGuiInputFlags_RouteFocused (if item active)
 * 400: ImGuiInputFlags_RouteGlobal  | ImGuiInputFlags_RouteOverActive
 * - 500..599: ImGuiInputFlags_RouteFocused | ImGuiInputFlags_RouteOverActive (if window in focus-stack) (higher
 *   priority)
 * 'flags' should include an explicit routing policy
 */
calc_routing_score :: fn(
    g : ptr[mut ImGuiContext],
    focus_scope_id : ImGuiID,
    owner_id : ImGuiID,
    flags : ImGuiInputFlags
) -> i32 {
    not_ported("CalcRoutingScore isn't ported")
}

/*
 * - We need this to filter some Shortcut() routes when an item e.g. an InputText() is active
 * e.g. ImGuiKey_G won't be considered a shortcut when item is active, but ImGuiMod|ImGuiKey_G can be.
 * - This is also used by UpdateInputEvents() to avoid trickling in the most common case of e.g. pressing ImGuiKey_G
 *   also emitting a G character.
 */
is_key_chord_potentially_char_input :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord) -> bool {
    not_ported("IsKeyChordPotentiallyCharInput isn't ported")
}

/*
 * Request a desired route for an input chord (key + mods).
 * Return true if the route is available this frame.
 * - Routes and key ownership are attributed at the beginning of next frame based on best score and mod state.
 * (Conceptually this does a "Submit for next frame" + "Test for current frame".
 * As such, it could be called TrySetXXX or SubmitXXX, or the Submit and Test operations should be separate.)
 */
set_shortcut_routing :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    flags : ImGuiInputFlags,
    owner_id : ImGuiID
) -> bool {
    not_ported("SetShortcutRouting isn't ported")
}

/*
 * Currently unused by core (but used by tests)
 * Note: this cannot be turned into GetShortcutRouting() because we do the owner_id->routing_id translation, name would
 * be more misleading.
 */
test_shortcut_routing :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord, owner_id : ImGuiID) -> bool {
    not_ported("TestShortcutRouting isn't ported")
}

/*
 * Note that Dear ImGui doesn't know the meaning/semantic of ImGuiKey from 0..511: they are legacy native keycodes.
 * Consider transitioning from 'IsKeyDown(MY_ENGINE_KEY_A)' (<1.87) to IsKeyDown(ImGuiKey_A) (>= 1.87)
 */
is_key_down :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> bool {
    not_ported("IsKeyDown isn't ported")
}

is_key_down_id :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, owner_id : ImGuiID) -> bool {
    not_ported("IsKeyDown isn't ported")
}

is_key_pressed :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, repeat : bool) -> bool {
    not_ported("IsKeyPressed isn't ported")
}

/*
 * Important: unlike legacy IsKeyPressed(ImGuiKey, bool repeat=true) which DEFAULT to repeat, this requires EXPLICIT
 * repeat.
 */
is_key_pressed_input_flags :: fn(
    g : ptr[mut ImGuiContext],
    key : ImGuiKey,
    flags : ImGuiInputFlags,
    owner_id : ImGuiID
) -> bool {
    not_ported("IsKeyPressed isn't ported")
}

is_key_released :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> bool {
    not_ported("IsKeyReleased isn't ported")
}

is_key_released_id :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, owner_id : ImGuiID) -> bool {
    not_ported("IsKeyReleased isn't ported")
}

is_mouse_down :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> bool {
    not_ported("IsMouseDown isn't ported")
}

is_mouse_down_id :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, owner_id : ImGuiID) -> bool {
    not_ported("IsMouseDown isn't ported")
}

is_mouse_clicked :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, repeat : bool) -> bool {
    not_ported("IsMouseClicked isn't ported")
}

is_mouse_clicked_input_flags :: fn(
    g : ptr[mut ImGuiContext],
    button : ImGuiMouseButton,
    flags : ImGuiInputFlags,
    owner_id : ImGuiID
) -> bool {
    not_ported("IsMouseClicked isn't ported")
}

is_mouse_released :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> bool {
    not_ported("IsMouseReleased isn't ported")
}

is_mouse_released_id :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, owner_id : ImGuiID) -> bool {
    not_ported("IsMouseReleased isn't ported")
}

/*
 * Prefer higher-level helper GetItemClickedCountWithSingleClickDelay()
 * Use if you absolutely need to distinguish single-click from double-click by introducing a delay.
 * Generally use with 'delay >= io.MouseDoubleClickTime' + combined with a 'io.MouseClickedLastCount == 1' test.
 * This is a very rarely used UI idiom, but some apps use this: e.g. MS Explorer single click on an icon to rename.
 */
is_mouse_released_with_delay :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, delay : f32) -> bool {
    not_ported("IsMouseReleasedWithDelay isn't ported")
}

is_mouse_double_clicked :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> bool {
    not_ported("IsMouseDoubleClicked isn't ported")
}

is_mouse_double_clicked_id :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, owner_id : ImGuiID) -> bool {
    not_ported("IsMouseDoubleClicked isn't ported")
}

get_mouse_clicked_count :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> i32 {
    not_ported("GetMouseClickedCount isn't ported")
}

// FIXME: This is close to what BeginDragDropSource() is doing, maybe rework.
last_item_overlay_button_for_null_id :: fn(g : ptr[mut ImGuiContext], mouse_button : ImGuiMouseButton) -> ImGuiID {
    not_ported("LastItemOverlayButtonForNullId isn't ported")
}

/*
 * [BETA] Building block for disambiguation between single-click and double-click.
 * - Returns 1 on single-click but delayed by io.MouseSingleClickDelay (which is always > io.MouseDoubleClickTime) after
 *   mouse release.
 * - Returns 2+ on double-click and subsequent repeated clicks.
 * In order to use that to replicate Windows Explorer's "click on label to rename after a delay",
 * When the function returns 1 for a delayed single click, you can add further tests:
 * - If you want to test that the mouse position AT THE TIME of the click (before the delay): you can use the
 *   'io.MouseClickedPos[mouse_button]' position.
 * - If you want to test that the mouse position is still over the item at the end of delay: you can use '&&
 *   IsItemHovered()'.
 * - If you want to test that the item was selected or the sole selection AT THE TIME of the click (before the delay):
 *   you can test for 'g.LastActiveIdWasSelected' or 'g.LastActiveIdWasSoleSelected'.
 * e.g.
 * int click_count = ImGui::GetItemClickedCountWithSingleClickDelay(mouse_button);
 * if (click_count == 1 && ImGui::GetCurrentContext()->LastActiveIdWasSoleSelected)
 * StartRename();
 * if (click_count == 2)
 * Launch();
 */
get_item_clicked_count_with_single_click_delay :: fn(
    g : ptr[mut ImGuiContext],
    mouse_button : ImGuiMouseButton,
    delay : f32
) -> i32 {
    not_ported("GetItemClickedCountWithSingleClickDelay isn't ported")
}

/*
 * Test if mouse cursor is hovering given rectangle
 * NB- Rectangle is clipped by our current clip setting
 * NB- Expand the rectangle to be generous on imprecise inputs systems (g.Style.TouchExtraPadding)
 */
/** IsMouseHoveringRect, clipped to the window's clip rectangle as upstream's is. */
is_mouse_hovering_rect :: fn(g : ptr[mut ImGuiContext], r_min : ImVec2, r_max : ImVec2) -> bool {
    clipped :: rect_clip_with(ImRect.{r_min, r_max}, get_current_window(g).clip_rect)
    return rect_contains(clipped, g.io.mouse_pos)
}

/*
 * Return if a mouse click/drag went past the given threshold. Valid to call during the MouseReleased frame.
 * [Internal] This doesn't test if the button is pressed
 */
is_mouse_drag_past_threshold :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, lock_threshold : f32) -> bool {
    not_ported("IsMouseDragPastThreshold isn't ported")
}

is_mouse_dragging :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, lock_threshold : f32) -> bool {
    not_ported("IsMouseDragging isn't ported")
}

get_mouse_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetMousePos isn't ported")
}

/*
 * This is called TeleportMousePos() and not SetMousePos() to emphasis that setting MousePosPrev will effectively clear
 * mouse delta as well. It is expected you only call this if (io.BackendFlags & ImGuiBackendFlags_HasSetMousePos) is set
 * and supported by backend.
 */
teleport_mouse_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2) {
    not_ported("TeleportMousePos isn't ported")
}

get_mouse_pos_on_opening_current_popup :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetMousePosOnOpeningCurrentPopup isn't ported")
}

// We typically use ImVec2(-FLT_MAX,-FLT_MAX) to denote an invalid mouse position.
is_mouse_pos_valid :: fn(g : ptr[mut ImGuiContext], mouse_pos : ptr[ImVec2]) -> bool {
    not_ported("IsMousePosValid isn't ported")
}

/*
 * [WILL OBSOLETE] This was designed for backends, but prefer having backend maintain a mask of held mouse buttons,
 * because upcoming input queue system will make this invalid.
 */
is_any_mouse_down :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsAnyMouseDown isn't ported")
}

/*
 * Return the delta from the initial clicking position while the mouse button is clicked or was just released.
 * This is locked and return 0.0f until the mouse moves past a distance threshold at least once.
 * NB: This is only valid if IsMousePosValid(). backends in theory should always keep mouse position valid when dragging
 * even outside the client window.
 */
get_mouse_drag_delta :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, lock_threshold : f32) -> ImVec2 {
    not_ported("GetMouseDragDelta isn't ported")
}

reset_mouse_drag_delta :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) {
    not_ported("ResetMouseDragDelta isn't ported")
}

/*
 * Get desired mouse cursor shape.
 * Important: this is meant to be used by a platform backend, it is reset in ImGui::NewFrame(),
 * updated during the frame, and locked in EndFrame()/Render().
 * If you use software rendering by setting io.MouseDrawCursor then Dear ImGui will render those for you
 */
get_mouse_cursor :: fn(g : ptr[mut ImGuiContext]) -> ImGuiMouseCursor {
    not_ported("GetMouseCursor isn't ported")
}

/*
 * We intentionally accept values of ImGuiMouseCursor that are outside our bounds, in case users needs to hack-in a
 * custom cursor value. Custom cursors may be handled by custom backends. If you are using a standard backend and want
 * to hack in a custom cursor, you may handle it before the backend _NewFrame() call and temporarily set
 * ImGuiConfigFlags_NoMouseCursorChange during the backend _NewFrame() call.
 */
set_mouse_cursor :: fn(g : ptr[mut ImGuiContext], cursor_type : ImGuiMouseCursor) {
    not_ported("SetMouseCursor isn't ported")
}

update_alias_key :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, v : bool, analog_value : f32) {
    not_ported("UpdateAliasKey isn't ported")
}

// [Internal] Do not use directly
get_merged_mods_from_keys :: fn(g : ptr[mut ImGuiContext]) -> ImGuiKeyChord {
    not_ported("GetMergedModsFromKeys isn't ported")
}

update_keyboard_inputs :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateKeyboardInputs isn't ported")
}

/** UpdateMouseInputs: clicks, releases, how long held, and double clicks, from mouse_down. */
update_mouse_inputs :: fn(g : ptr[mut ImGuiContext]) {
    io :: &g.io
    for i in 0..<ImGuiMouseButton_COUNT {
        down :: io.mouse_down[i]
        duration :: io.mouse_down_duration[i]
        io.mouse_clicked[i] = down && duration < 0
        io.mouse_released[i] = !down && duration >= 0
        io.mouse_down_duration_prev[i] = duration
        io.mouse_down_duration[i] = if down {
            (if duration < 0 { cast[f32](0) } else { duration + io.delta_time })
        }
        else {
            cast[f32](-1)
        }
        if io.mouse_clicked[i] {
            d :: io.mouse_pos - io.mouse_clicked_pos[i]
            near :: d.x * d.x + d.y * d.y < io.mouse_double_click_max_dist * io.mouse_double_click_max_dist
            if g.time - io.mouse_clicked_time[i] < cast[f64](io.mouse_double_click_time) && near {
                io.mouse_clicked_count[i] = io.mouse_clicked_last_count[i] + 1
            }
            else {
                io.mouse_clicked_count[i] = 1
            }
            io.mouse_clicked_time[i] = g.time
            io.mouse_clicked_pos[i] = io.mouse_pos
            io.mouse_clicked_last_count[i] = io.mouse_clicked_count[i]
        }
        else {
            io.mouse_clicked_count[i] = 0
        }
    }
}

lock_wheeling_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], wheel_amount : f32) {
    not_ported("LockWheelingWindow isn't ported")
}

find_best_wheeling_window :: fn(g : ptr[mut ImGuiContext], wheel : ImVec2) -> ptr[mut ImGuiWindow]? {
    not_ported("FindBestWheelingWindow isn't ported")
}

// Called by NewFrame()
update_mouse_wheel :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateMouseWheel isn't ported")
}

set_next_frame_want_capture_keyboard :: fn(g : ptr[mut ImGuiContext], want_capture_keyboard : bool) {
    not_ported("SetNextFrameWantCaptureKeyboard isn't ported")
}

set_next_frame_want_capture_mouse :: fn(g : ptr[mut ImGuiContext], want_capture_mouse : bool) {
    not_ported("SetNextFrameWantCaptureMouse isn't ported")
}

get_input_source_name :: fn(source : ImGuiInputSource) -> string {
    not_ported("GetInputSourceName isn't ported")
}

get_mouse_source_name :: fn(source : ImGuiMouseSource) -> string {
    not_ported("GetMouseSourceName isn't ported")
}

debug_print_input_event :: fn(g : ptr[mut ImGuiContext], prefix : string, e : ptr[ImGuiInputEvent]) {
    not_ported("DebugPrintInputEvent isn't ported")
}

/*
 * Process input queue
 * We always call this with the value of 'bool g.IO.ConfigInputTrickleEventQueue'.
 * - trickle_fast_inputs = false : process all events, turn into flattened input state (e.g. successive down/up/down/up
 *   will be lost)
 * - trickle_fast_inputs = true  : process as many events as possible (successive down/up/down/up will be trickled over
 *   several frames so nothing is lost) (new feature in 1.87)
 */
update_input_events :: fn(g : ptr[mut ImGuiContext], trickle_fast_inputs : bool) {
    not_ported("UpdateInputEvents isn't ported")
}

get_key_owner :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> ImGuiID {
    not_ported("GetKeyOwner isn't ported")
}

/*
 * TestKeyOwner(..., ID)   : (owner == None || owner == ID)
 * TestKeyOwner(..., None) : (owner == None)
 * TestKeyOwner(..., Any)  : no owner test
 * All paths are also testing for key not being locked, for the rare cases that key have been locked with using
 * ImGuiInputFlags_LockXXX flags.
 */
test_key_owner :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, owner_id : ImGuiID) -> bool {
    not_ported("TestKeyOwner isn't ported")
}

/*
 * _LockXXX flags are useful to lock keys away from code which is not input-owner aware.
 * When using _LockXXX flags, you can use ImGuiKeyOwner_Any to lock keys from everyone.
 * - SetKeyOwner(..., None)              : clears owner
 * - SetKeyOwner(..., Any, !Lock)        : illegal (assert)
 * - SetKeyOwner(..., Any or None, Lock) : set lock
 * Ownership is automatically released on the frame after a release, see code in UpdateKeyboardInputs().
 */
set_key_owner :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, owner_id : ImGuiID, flags : ImGuiInputFlags) {
    not_ported("SetKeyOwner isn't ported")
}

// Rarely used helper
set_key_owners_for_key_chord :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    owner_id : ImGuiID,
    flags : ImGuiInputFlags
) {
    not_ported("SetKeyOwnersForKeyChord isn't ported")
}

/*
 * This is more or less equivalent to a fancier version of:
 * if (IsItemHovered() || IsItemActive())
 * SetKeyOwner(key, GetItemID());
 * Extensive uses of that (e.g. many calls for a single item) may want to manually perform the tests once and then call
 * SetKeyOwner() multiple times. More advanced usage scenarios may want to call SetKeyOwner() manually based on
 * different condition. Worth noting is that only one item can be hovered and only one item can be active, therefore
 * this usage pattern doesn't need to bother with routing and priority.
 */
set_item_key_owner_input_flags :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, flags : ImGuiInputFlags) -> bool {
    not_ported("SetItemKeyOwner isn't ported")
}

set_item_key_owner :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> bool {
    not_ported("SetItemKeyOwner isn't ported")
}

// This is the only public API until we expose owner_id versions of the API as replacements.
is_key_chord_pressed :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord) -> bool {
    not_ported("IsKeyChordPressed isn't ported")
}

// This is equivalent to comparing KeyMods + doing a IsKeyPressed()
is_key_chord_pressed_input_flags :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    flags : ImGuiInputFlags,
    owner_id : ImGuiID
) -> bool {
    not_ported("IsKeyChordPressed isn't ported")
}

set_next_item_shortcut :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord, flags : ImGuiInputFlags) {
    not_ported("SetNextItemShortcut isn't ported")
}

// Called from within ItemAdd: at this point we can read from NextItemData and write to LastItemData
item_handle_shortcut :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("ItemHandleShortcut isn't ported")
}

shortcut :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord, flags : ImGuiInputFlags) -> bool {
    not_ported("Shortcut isn't ported")
}

shortcut_id :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    flags : ImGuiInputFlags,
    owner_id : ImGuiID
) -> bool {
    not_ported("Shortcut isn't ported")
}
