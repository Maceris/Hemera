package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Drawing
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_DRAWING_PORTED :: false

// [SECTION] Tables: Drawing

/*
 * Bg2 is used by Selectable (and possibly other widgets) to render to the background.
 * Unlike our Bg0/1 channel which we use for RowBg/CellBg/Borders and where we guarantee all shapes to be CPU-clipped,
 * the Bg2 channel being widgets-facing will rely on regular ClipRect.
 */
table_push_background_channel :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TablePushBackgroundChannel isn't ported")
}

table_pop_background_channel :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TablePopBackgroundChannel isn't ported")
}

// Also see TableBeginCell()
table_push_column_channel :: fn(g : ptr[mut ImGuiContext], column_n : i32) {
    not_ported("TablePushColumnChannel isn't ported")
}

table_pop_column_channel :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TablePopColumnChannel isn't ported")
}

/*
 * Allocate draw channels. Called by TableUpdateLayout()
 * - We allocate them following storage order instead of display order so reordering columns won't needlessly
 * increase overall dormant memory cost.
 * - We isolate headers draw commands in their own channels instead of just altering clip rects.
 * This is in order to facilitate merging of draw commands.
 * - After crossing FreezeRowsCount, all columns see their current draw channel changed to a second set of channels.
 * - We only use the dummy draw channel so we can push a null clipping rectangle into it without affecting other
 * channels, while simplifying per-row/per-cell overhead. It will be empty and discarded when merged.
 * - We allocate 1 or 2 background draw channels. This is because we know TablePushBackgroundChannel() is only used for
 * horizontal spanning. If we allowed vertical spanning we'd need one background draw channel per merge group (1-4).
 * Draw channel allocation (before merging):
 * - NoClip                       --> 2+D+1 channels: bg0/1 + bg2 + foreground (same clip rect == always 1 draw call)
 * - Clip                         --> 2+D+N channels
 * - FreezeRows                   --> 2+D+N*2 (unless scrolling value is zero)
 * - FreezeRows || FreezeColumns  --> 3+D+N*2 (unless scrolling value is zero)
 * Where D is 1 if any column is clipped or hidden (dummy channel) otherwise 0.
 */
table_setup_draw_channels :: fn(table : ptr[mut ImGuiTable]) {
    not_ported("TableSetupDrawChannels isn't ported")
}

/*
 * This function reorders draw channels based on matching clip rectangle, to facilitate merging them. Called by
 * EndTable(). For simplicity we call it TableMergeDrawChannels() but in fact it only reorders channels + overwrites
 * ClipRect, actual merging is done by table->DrawSplitter.Merge() which is called right after TableMergeDrawChannels().
 * Columns where the contents didn't stray off their local clip rectangle can be merged. To achieve
 * this we merge their clip rect and make them contiguous in the channel list, so they can be merged
 * by the call to DrawSplitter.Merge() following the call to this function.
 * We reorder draw commands by arranging them into a maximum of 4 distinct groups:
 * 1 group:               2 groups:              2 groups:              4 groups:
 * [ 0. ] no freeze       [ 0. ] row freeze      [ 01 ] col freeze      [ 01 ] row+col freeze
 * [ .. ]  or no scroll   [ 2. ]  and v-scroll   [ .. ]  and h-scroll   [ 23 ]  and v+h-scroll
 * Each column itself can use 1 channel (row freeze disabled) or 2 channels (row freeze enabled).
 * When the contents of a column didn't stray off its limit, we move its channels into the corresponding group
 * based on its position (within frozen rows/columns groups or not).
 * At the end of the operation our 1-4 groups will each have a ImDrawCmd using the same ClipRect.
 * This function assumes that each column is pointing to a distinct draw channel,
 * otherwise merge_group->ChannelsCount will not match set bit count of merge_group->ChannelsMask.
 * Column channels will not be merged into one of the 1-4 groups in the following cases:
 * - The contents stray off its clipping rectangle (we only compare the MaxX value, not the MinX value).
 * Direct ImDrawList calls won't be taken into account by default, if you use them make sure the ImGui:: bounds
 * match, by e.g. calling SetCursorScreenPos().
 * - The channel uses more than one draw command itself. We drop all our attempts at merging stuff here..
 * we could do better but it's going to be rare and probably not worth the hassle.
 * Columns for which the draw channel(s) haven't been merged with others will use their own ImDrawCmd.
 * This function is particularly tricky to understand.. take a breath.
 */
table_merge_draw_channels :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableMergeDrawChannels isn't ported")
}

table_get_column_border_col :: fn(
    g : ptr[mut ImGuiContext],
    table : ptr[mut ImGuiTable],
    order_n : i32,
    column_n : i32
) -> u32 {
    not_ported("TableGetColumnBorderCol isn't ported")
}

// FIXME-TABLE: This is a mess, need to redesign how we render borders (as some are also done in TableEndRow)
table_draw_borders :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableDrawBorders isn't ported")
}
