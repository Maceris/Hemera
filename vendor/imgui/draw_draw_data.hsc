package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImDrawData
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_DRAW_DATA_PORTED :: false

// [SECTION] ImDrawData

draw_data_clear :: fn(g : ptr[mut ImGuiContext], draw_data : ptr[mut ImDrawData]) {
    not_ported("ImDrawData::Clear isn't ported")
}

/*
 * Important: 'out_list' is generally going to be draw_data->CmdLists, but may be another temporary list
 * as long at it is expected that the result will be later merged into draw_data->CmdLists[].
 */
add_draw_list_to_draw_data_ex :: fn(
    draw_data : ptr[mut ImDrawData],
    out_list : ptr[mut ptr[mut ImDrawList][..]],
    draw_list : ptr[mut ImDrawList]
) {
    not_ported("AddDrawListToDrawDataEx isn't ported")
}

/** Helper to add an external draw list into an existing ImDrawData. */
draw_data_add_draw_list :: fn(draw_data : ptr[mut ImDrawData], draw_list : ptr[mut ImDrawList]) {
    not_ported("ImDrawData::AddDrawList isn't ported")
}

/*
 * For backward compatibility: convert all buffers from indexed to de-indexed, in case you cannot render indexed. Note:
 * this is slow and most likely a waste of resources. Always prefer indexed rendering!
 */
/**
 * Helper to convert all buffers from indexed to non-indexed, in case you cannot render indexed. Note: this is slow and
 * most likely a waste of resources. Always prefer indexed rendering!
 */
draw_data_de_index_all_buffers :: fn(draw_data : ptr[mut ImDrawData]) {
    not_ported("ImDrawData::DeIndexAllBuffers isn't ported")
}

/*
 * Helper to scale the ClipRect field of each ImDrawCmd.
 * Use if your final output buffer is at a different scale than draw_data->DisplaySize,
 * or if there is a difference between your window resolution and framebuffer resolution.
 */
/**
 * Helper to scale the ClipRect field of each ImDrawCmd. Use if your final output buffer is at a different scale than
 * Dear ImGui expects, or if there is a difference between your window resolution and framebuffer resolution.
 */
draw_data_scale_clip_rects :: fn(draw_data : ptr[mut ImDrawData], fb_scale : ImVec2) {
    not_ported("ImDrawData::ScaleClipRects isn't ported")
}
