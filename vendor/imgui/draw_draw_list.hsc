package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImDrawList
 * : its functions.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_DRAW_LIST_PORTED :: true

// [SECTION] ImDrawList

/**
 * ~ImDrawListSharedData(): give back the shared data's scratch. Its draw lists have to be freed, or moved to other
 * shared data, first.
 *
 * @param data The shared data; its arrays are empty afterwards, and it can be used again.
 */
free_draw_list_shared_data :: fn(data : ptr[mut ImDrawListSharedData]) {
    assert(data.draw_lists.count == 0, "a draw list still uses this shared data")
    array_free(&data.temp_buffer)
    array_free(&data.draw_lists)
    array_free(&data.temp_sqr_lengths)
    array_free(&data.temp_triangulator_nodes)
    array_free(&data.temp_triangulator_node_ptrs)
}

/**
 * SetCircleTessellationMaxError: how far a circle's segments may be from round, and the segment counts that follow.
 *
 * @param data The shared data; its circle_segment_counts and arc_fast_radius_cutoff are worked out again.
 * @param max_error In pixels; more than 0.
 */
draw_list_shared_data_set_circle_tessellation_max_error :: fn(data : ptr[mut ImDrawListSharedData], max_error : f32) {
    if data.circle_tessellation_max_error == max_error {
        return void
    }

    assert(max_error > 0, "a circle's error has to be more than nothing")
    data.circle_tessellation_max_error = max_error
    for i in 0..<data.circle_segment_counts.count {
        radius :: cast[f32](i)
        data.circle_segment_counts[i] = if i > 0 {
            cast[u8](im_drawlist_circle_auto_segment_calc(radius, data.circle_tessellation_max_error))
        }
        else {
            cast[u8](IM_DRAWLIST_ARCFAST_SAMPLE_MAX)
        }
    }
    data.arc_fast_radius_cutoff = im_drawlist_circle_auto_segment_calc_r(
        cast[f32](IM_DRAWLIST_ARCFAST_SAMPLE_MAX),
        data.circle_tessellation_max_error
    )
}

/**
 * ImDrawList(shared_data): an empty draw list, using shared data.
 *
 * Upstream's constructor registers the list's own address with the shared data, so the port builds it where it's to
 * live rather than giving back a value whose address would change.
 *
 * @param draw_list Where to make it; whatever was there is overwritten without being freed.
 * @param shared_data The shared data it draws with, which keeps its address; None for none yet.
 */
make_draw_list :: fn(
    draw_list #escaping : ptr[mut ImDrawList],
    shared_data #escaping : ptr[mut ImDrawListSharedData]?
) {
    draw_list^ = ImDrawList.{}
    draw_list_set_draw_list_shared_data(draw_list, shared_data)
}

/**
 * ~ImDrawList(): give back a draw list's memory and leave its shared data's list of them.
 *
 * @param draw_list The list; empty afterwards, with no shared data.
 */
free_draw_list :: fn(draw_list : ptr[mut ImDrawList]) {
    draw_list_clear_free_memory(draw_list)
    // _SetDrawListSharedData(NULL), which can't be given a list that's only being freed: it would keep it
    leave_draw_list_shared_data(draw_list)
    draw_list.data = null
}

/**
 * _SetDrawListSharedData: move a draw list to other shared data, leaving the old one's list of draw lists.
 *
 * @param draw_list The list, which has to keep its address while it's in the shared data's list.
 * @param data The shared data, or None for none.
 */
draw_list_set_draw_list_shared_data :: fn(
    draw_list #escaping : ptr[mut ImDrawList],
    data #escaping : ptr[mut ImDrawListSharedData]?
) {
    leave_draw_list_shared_data(draw_list)
    draw_list.data = data
    match draw_list.data {
        case Some(new_data) => array_add(&new_data.draw_lists, draw_list)
        case None => {}
    }
}

/** The first half of _SetDrawListSharedData(): a draw list out of its shared data's list, if it has shared data. */
leave_draw_list_shared_data :: fn(draw_list : ptr[mut ImDrawList]) {
    match draw_list.data {
        case Some(old) => {
            match runtime.array_find(old.draw_lists, draw_list) {
                case Some(at) => runtime.array_remove_fast(&old.draw_lists, at)
                case None => {}
            }
        }
        case None => {}
    }
}

/*
 * Initialize before use in a new frame. We always have a command ready in the buffer.
 * In the majority of cases, you would want to call draw_list_push_clip_rect() and draw_list_push_texture() after this.
 */
/** _ResetForNewFrame: empty, keeping memory, with one command ready; its shared data has to be set. */
draw_list_reset_for_new_frame :: fn(draw_list : ptr[mut ImDrawList]) {
    /*
     * Upstream asserts ImDrawCmd's header fields are laid out as ImDrawCmdHeader's, for memcmp(); the port compares
     * fields
     */
    if draw_list.splitter.count > 1 {
        draw_list_splitter_merge(&draw_list.splitter, draw_list)
    }

    array_reset(&draw_list.cmd_buffer)
    array_reset(&draw_list.idx_buffer)
    array_reset(&draw_list.vtx_buffer)
    draw_list.flags = draw_list_data(draw_list).initial_draw_flags
    assert((draw_list.flags & ~ImDrawFlags_AllowInFrameScope_) == 0, "only frame scope flags start a frame")
    draw_list.cmd_header = ImDrawCmdHeader.{}
    draw_list.vtx_current_idx = 0
    draw_list.vtx_write_ptr = 0
    draw_list.idx_write_ptr = 0
    array_reset(&draw_list.clip_rect_stack)
    array_reset(&draw_list.texture_stack)
    array_reset(&draw_list.callbacks_data_buf)
    small_stack_clear(&draw_list.draw_flags_stack)
    array_reset(&draw_list.path)
    draw_list_splitter_clear(&draw_list.splitter)
    array_add(&draw_list.cmd_buffer, ImDrawCmd.{})
    // Caller needs to bet draw_list_set_pixel_density() as well.
}

/** _ClearFreeMemory: give back all of a draw list's memory, leaving it empty. */
draw_list_clear_free_memory :: fn(draw_list : ptr[mut ImDrawList]) {
    array_free(&draw_list.cmd_buffer)
    array_free(&draw_list.idx_buffer)
    array_free(&draw_list.vtx_buffer)
    draw_list.flags = ImDrawFlags_None
    draw_list.vtx_current_idx = 0
    draw_list.vtx_write_ptr = 0
    draw_list.idx_write_ptr = 0
    array_free(&draw_list.clip_rect_stack)
    array_free(&draw_list.texture_stack)
    array_free(&draw_list.callbacks_data_buf)
    small_stack_clear(&draw_list.draw_flags_stack)
    array_free(&draw_list.path)
    draw_list_splitter_clear_free_memory(&draw_list.splitter)
}

/*
 * Note: For multi-threaded rendering, consider using `imgui_threaded_rendering` from https://github.com/ocornut/imgui_club
 */
/**
 * CloneOutput: a new draw list with copies of a list's commands, indexes, vertices and flags, and no shared data.
 *
 * @return The copy, the caller's to free with free_draw_list then free.
 */
draw_list_clone_output :: fn(draw_list : ptr[ImDrawList]) -> ptr[mut ImDrawList] {
    dst :: new(ImDrawList)
    make_draw_list(dst, null)
    array_copy(draw_list.cmd_buffer, &dst.cmd_buffer)
    array_copy(draw_list.idx_buffer, &dst.idx_buffer)
    array_copy(draw_list.vtx_buffer, &dst.vtx_buffer)
    dst.flags = draw_list.flags
    return dst
}

/** AddDrawCmd: start a new command with the current clip rectangle, texture and vertex offset. */
draw_list_add_draw_cmd :: fn(draw_list : ptr[mut ImDrawList]) {
    draw_cmd := ImDrawCmd.{}
    draw_cmd.clip_rect = draw_list.cmd_header.clip_rect // Same as calling im_draw_cmd_header_copy()
    draw_cmd.tex_ref = draw_list.cmd_header.tex_ref
    draw_cmd.vtx_offset = draw_list.cmd_header.vtx_offset
    draw_cmd.idx_offset = cast[u32](draw_list.idx_buffer.count)

    assert(
        draw_cmd.clip_rect.x <= draw_cmd.clip_rect.z && draw_cmd.clip_rect.y <= draw_cmd.clip_rect.w,
        "a clip rectangle the right way round"
    )
    array_add(&draw_list.cmd_buffer, draw_cmd)
}

/*
 * Pop trailing draw command (used before merging or presenting to user)
 * Note that this leaves the ImDrawList in a state unfit for further commands, as most code assume that CmdBuffer.Size >
 * 0 && CmdBuffer.back().UserCallback == NULL
 */
/** _PopUnusedDrawCmd: drop empty commands that aren't callbacks from the end. */
draw_list_pop_unused_draw_cmd :: fn(draw_list : ptr[mut ImDrawList]) {
    loop {
        count :: draw_list.cmd_buffer.count
        curr_cmd :: &draw_list.cmd_buffer[count - 1]
        if curr_cmd.elem_count != 0 || curr_cmd.user_callback != null {
            return void // break;
        }
        _ = runtime.pop(&draw_list.cmd_buffer)
    }
    while draw_list.cmd_buffer.count > 0
}

/**
 * AddCallback: a command that calls a function instead of drawing.
 *
 * @param callback The function the renderer calls for it.
 * @param userdata Given to the callback as the command's user_callback_data: this pointer when userdata_size is 0,
 *     otherwise a copy of userdata_size bytes from it, kept by the draw list.
 * @param userdata_size 0, or the size of what userdata points at; under 2^31.
 */
draw_list_add_callback :: fn(
    draw_list : ptr[mut ImDrawList],
    callback : ImDrawCallback,
    userdata #escaping : rawptr = null,
    userdata_size : usize = 0
) {
    // Upstream swaps the obsolete ImDrawCallback_ResetRenderState for the context's own here; obsolete API isn't ported

    curr_cmd := current_cmd(draw_list)
    assert(curr_cmd.user_callback == null, "the last command isn't a callback")
    if curr_cmd.elem_count != 0 {
        draw_list_add_draw_cmd(draw_list)
        curr_cmd = current_cmd(draw_list)
    }

    curr_cmd.user_callback = callback
    if userdata_size == 0 {
        // Store user data directly in command (no indirection)
        curr_cmd.user_callback_data = userdata
        curr_cmd.user_callback_data_size = 0
        curr_cmd.user_callback_data_offset = -1
    }
    else {
        // Copy and store user data in a buffer
        assert(userdata != null, "user data to copy")
        assert(userdata_size < (cast[usize](1) << 31), "less than 2GB of user data")
        curr_cmd.user_callback_data = null // Will be resolved during Render()
        curr_cmd.user_callback_data_size = cast[i32](userdata_size)
        offset :: draw_list.callbacks_data_buf.count
        curr_cmd.user_callback_data_offset = cast[i32](offset)
        array_resize(&draw_list.callbacks_data_buf, offset + userdata_size)
        // Bounds: the resize's count is forgotten across the call; userdata_size is more than 0 here
        if offset < draw_list.callbacks_data_buf.count {
            intrinsics.mem_copy(cast[mut rawptr](&draw_list.callbacks_data_buf[offset]), userdata, userdata_size)
        }
    }

    draw_list_add_draw_cmd(draw_list) // Force a new command after us (see comment below)
}

/**
 * The header fields of a command: its clip rectangle, texture and vertex offset, as ImDrawCmdHeader holds them.
 *
 * Upstream reads a command's first fields as an ImDrawCmdHeader through memcmp() and memcpy(); the port copies them.
 */
draw_cmd_header_of :: fn(cmd : ptr[ImDrawCmd]) -> ImDrawCmdHeader {
    return ImDrawCmdHeader.{clip_rect = cmd.clip_rect, tex_ref = cmd.tex_ref, vtx_offset = cmd.vtx_offset}
}

// Compare ClipRect, TexRef and VtxOffset with a single memcmp()
/**
 * ImDrawCmd_HeaderCompare: 0 when two headers' clip rectangle, texture and vertex offset are the same.
 *
 * Upstream gives memcmp()'s result over their bytes; every caller asks only whether it's 0, so this gives 0 or 1. The
 * clip rectangles compare as numbers, where memcmp() compares bits: 0 and -0 are the same here.
 */
im_draw_cmd_header_compare :: fn(lhs : ImDrawCmdHeader, rhs : ImDrawCmdHeader) -> i32 {
    // Upstream memcmp()s the headers' bytes: compared as numbers here (above)
    return if lhs == rhs { 0 } else { 1 }
}

/** ImDrawCmd_HeaderCopy: copy ClipRect, TexRef, VtxOffset into a command. */
im_draw_cmd_header_copy :: fn(cmd_dst : ptr[mut ImDrawCmd], cmd_src #escaping : ImDrawCmdHeader) {
    cmd_dst.clip_rect = cmd_src.clip_rect
    cmd_dst.tex_ref = cmd_src.tex_ref
    cmd_dst.vtx_offset = cmd_src.vtx_offset
}

/** ImDrawCmd_AreSequentialIdxOffset: whether cmd_1's indexes follow straight on from cmd_0's. */
im_draw_cmd_are_sequential_idx_offset :: fn(cmd_0 : ptr[ImDrawCmd], cmd_1 : ptr[ImDrawCmd]) -> bool {
    return cmd_0.idx_offset + cmd_0.elem_count == cmd_1.idx_offset
}

// Try to merge two last draw commands
/** _TryMergeDrawCmds: fold the last command into the one before when they draw alike, in sequence. */
draw_list_try_merge_draw_cmds :: fn(draw_list : ptr[mut ImDrawList]) {
    count :: draw_list.cmd_buffer.count
    // Bounds: upstream reads the command before the last unchecked; there has to be one
    assert(count > 1, "two commands to merge")
    curr_cmd :: &draw_list.cmd_buffer[count - 1]
    prev_cmd :: &draw_list.cmd_buffer[count - 2]
    if im_draw_cmd_header_compare(draw_cmd_header_of(curr_cmd), draw_cmd_header_of(prev_cmd)) == 0
        && im_draw_cmd_are_sequential_idx_offset(prev_cmd, curr_cmd)
        && curr_cmd.user_callback == null
        && prev_cmd.user_callback == null {
        prev_cmd.elem_count += curr_cmd.elem_count
        _ = runtime.pop(&draw_list.cmd_buffer)
    }
}

/*
 * Our scheme may appears a bit unusual, basically we want the most-common calls AddLine AddRect etc. to not have to
 * perform any check so we always have a command ready in the stack.
 * The cost of figuring out if a new command has to be added or if we can merge is paid in those Update** functions
 * only.
 */
/** _OnChangedClipRect: start a command, merge with the one before, or retarget the empty last one. */
draw_list_on_changed_clip_rect :: fn(draw_list : ptr[mut ImDrawList]) {
    // If current command is used with different settings we need to add a new command
    curr_cmd :: current_cmd(draw_list)
    if curr_cmd.elem_count != 0 && curr_cmd.clip_rect != draw_list.cmd_header.clip_rect {
        draw_list_add_draw_cmd(draw_list)
        return void
    }
    assert(curr_cmd.user_callback == null, "the last command isn't a callback")

    // Try to merge with previous command if it matches, else use current command
    count :: draw_list.cmd_buffer.count
    if curr_cmd.elem_count == 0 && count > 1 {
        prev_cmd :: &draw_list.cmd_buffer[count - 2]
        if im_draw_cmd_header_compare(draw_list.cmd_header, draw_cmd_header_of(prev_cmd)) == 0
            && im_draw_cmd_are_sequential_idx_offset(prev_cmd, curr_cmd)
            && prev_cmd.user_callback == null {
            _ = runtime.pop(&draw_list.cmd_buffer)
            return void
        }
    }
    curr_cmd.clip_rect = draw_list.cmd_header.clip_rect
}

/** _OnChangedTexture: as _OnChangedClipRect, for the texture. */
draw_list_on_changed_texture :: fn(draw_list : ptr[mut ImDrawList]) {
    // If current command is used with different settings we need to add a new command
    curr_cmd :: current_cmd(draw_list)
    if curr_cmd.elem_count != 0 && curr_cmd.tex_ref != draw_list.cmd_header.tex_ref {
        draw_list_add_draw_cmd(draw_list)
        return void
    }

    /*
     * Unlike other _OnChangedXXX functions this may be called by im_font_atlas_update_draw_lists_textures() in more
     * locations so we need to handle this case.
     */
    if curr_cmd.user_callback != null {
        return void
    }

    // Try to merge with previous command if it matches, else use current command
    count :: draw_list.cmd_buffer.count
    if curr_cmd.elem_count == 0 && count > 1 {
        prev_cmd :: &draw_list.cmd_buffer[count - 2]
        if im_draw_cmd_header_compare(draw_list.cmd_header, draw_cmd_header_of(prev_cmd)) == 0
            && im_draw_cmd_are_sequential_idx_offset(prev_cmd, curr_cmd)
            && prev_cmd.user_callback == null {
            _ = runtime.pop(&draw_list.cmd_buffer)
            return void
        }
    }
    curr_cmd.tex_ref = draw_list.cmd_header.tex_ref
}

/** _OnChangedVtxOffset: restart vertex indexes from 0 in a new command, or retarget the empty last one. */
draw_list_on_changed_vtx_offset :: fn(draw_list : ptr[mut ImDrawList]) {
    /*
     * We don't need to compare curr_cmd.vtx_offset != cmd_header.vtx_offset because we know it'll be different at the
     * time we call this.
     */
    draw_list.vtx_current_idx = 0
    curr_cmd :: current_cmd(draw_list)
    // IM_ASSERT(curr_cmd.vtx_offset != cmd_header.vtx_offset); // See #3349
    if curr_cmd.elem_count != 0 {
        draw_list_add_draw_cmd(draw_list)
        return void
    }
    assert(curr_cmd.user_callback == null, "the last command isn't a callback")
    curr_cmd.vtx_offset = draw_list.cmd_header.vtx_offset
}

/** _CalcCircleAutoSegmentCount: how many segments a circle of a radius, in pixels, is drawn with. */
draw_list_calc_circle_auto_segment_count :: fn(draw_list : ptr[ImDrawList], radius : f32) -> i32 {
    // Automatic segment count
    data :: draw_list_data(draw_list)
    radius :: radius * draw_list.inv_fringe_scale
    radius_idx :: cast[i32](radius + 0.999) // ceil to never reduce accuracy
    if radius_idx >= 0 && cast[usize](radius_idx) < data.circle_segment_counts.count {
        return cast[i32](data.circle_segment_counts[cast[usize](radius_idx)]) // Use cached value
    }
    else {
        return im_drawlist_circle_auto_segment_calc(radius, data.circle_tessellation_max_error)
    }
}

/*
 * Render-level scissoring. This is passed down to your render function but not used for CPU-side coarse clipping.
 * Prefer using higher-level push_clip_rect() to affect logic (hit-testing and widget culling)
 */
/** PushClipRect: clip what's drawn to a rectangle, within the current one when intersect_with_current_clip_rect. */
draw_list_push_clip_rect :: fn(
    draw_list : ptr[mut ImDrawList],
    cr_min : ImVec2,
    cr_max : ImVec2,
    intersect_with_current_clip_rect : bool = false
) {
    cr := f32.[cr_min.x, cr_min.y, cr_max.x, cr_max.y]
    if intersect_with_current_clip_rect {
        current :: draw_list.cmd_header.clip_rect
        if cr.x < current.x {
            cr.x = current.x // = ClipWith(). Note that passing inverted range wouldn't be fixed here.
        }
        if cr.y < current.y {
            cr.y = current.y
        }
        if cr.z > current.z {
            cr.z = current.z
        }
        if cr.w > current.w {
            cr.w = current.w
        }
    }
    cr.z = max(cr.x, cr.z)
    cr.w = max(cr.y, cr.w)

    array_add(&draw_list.clip_rect_stack, cr)
    draw_list.cmd_header.clip_rect = cr
    draw_list_on_changed_clip_rect(draw_list)
}

/** PushClipRectFullScreen: clip to the shared data's clip_rect_fullscreen. */
draw_list_push_clip_rect_full_screen :: fn(draw_list : ptr[mut ImDrawList]) {
    full :: draw_list_data(draw_list).clip_rect_fullscreen
    draw_list_push_clip_rect(draw_list, f32.[full.x, full.y], f32.[full.z, full.w])
}

/** PopClipRect: back to the clip rectangle before the last push; there has to have been one. */
draw_list_pop_clip_rect :: fn(draw_list : ptr[mut ImDrawList]) {
    _ = runtime.pop(&draw_list.clip_rect_stack)
    count :: draw_list.clip_rect_stack.count
    draw_list.cmd_header.clip_rect = if count == 0 {
        draw_list_data(draw_list).clip_rect_fullscreen
    }
    else {
        draw_list.clip_rect_stack[count - 1]
    }
    draw_list_on_changed_clip_rect(draw_list)
}

/** PushTexture: draw with a texture from now on; one that's being destroyed can't be used. */
draw_list_push_texture :: fn(draw_list : ptr[mut ImDrawList], tex_ref #escaping : ImTextureRef) {
    array_add(&draw_list.texture_stack, tex_ref)
    draw_list.cmd_header.tex_ref = tex_ref
    match tex_ref.tex_data {
        case Some(tex_data) => {
            assert(
                tex_data.status != .WantDestroy && tex_data.status != .Destroyed,
                "a texture that's being destroyed can't be drawn with"
            )
        }
        case None => {}
    }
    draw_list_on_changed_texture(draw_list)
}

/** PopTexture: back to the texture before the last push; there has to have been one. */
draw_list_pop_texture :: fn(draw_list : ptr[mut ImDrawList]) {
    _ = runtime.pop(&draw_list.texture_stack)
    count :: draw_list.texture_stack.count
    draw_list.cmd_header.tex_ref = if count == 0 { ImTextureRef.{} } else { draw_list.texture_stack[count - 1] }
    draw_list_on_changed_texture(draw_list)
}

// IMPORTANT: currently limited to 3 deep
/**
 * PushDrawFlag: turn flags on or off for what's drawn until PopDrawFlag(). [BETA]
 *
 * @param flags Of ImDrawFlags_AllowInPushScope_; a stroke position only ImDrawFlags_StrokeLegacy.
 * @param enabled On or off.
 */
draw_list_push_draw_flag :: fn(draw_list : ptr[mut ImDrawList], flags : ImDrawFlags, enabled : bool) {
    assert((flags & ~ImDrawFlags_AllowInPushScope_) == 0, "flags PushDrawFlag() takes")
    assert(
        (flags & ImDrawFlags_StrokeMask_) == 0 || (flags & ImDrawFlags_StrokeMask_) == ImDrawFlags_StrokeLegacy,
        "the legacy stroke position or none"
    )
    if cast[i32](draw_list.draw_flags_stack.size) >= small_stack_capacity(&draw_list.draw_flags_stack) {
        draw_list_error(draw_list, "PushDrawFlag() has a depth limit. Contact us.")
        return void
    }
    small_stack_push_back(&draw_list.draw_flags_stack, draw_list.flags)
    if enabled {
        draw_list.flags |= flags
    }
    else {
        draw_list.flags &= ~flags
    }
}

/** PopDrawFlag: the flags before the last PushDrawFlag(). */
draw_list_pop_draw_flag :: fn(draw_list : ptr[mut ImDrawList]) {
    if draw_list.draw_flags_stack.size == 0 {
        draw_list_error(draw_list, "Calling PopDrawFlag() too many times!")
        return void
    }
    draw_list.flags = small_stack_back(&draw_list.draw_flags_stack)
    small_stack_pop_back(&draw_list.draw_flags_stack)
}

/*
 * This is used by push_font()/pop_font(). It works because we never use texture_stack[] elsewhere than in
 * draw_list_push_texture()/draw_list_pop_texture().
 */
/** _SetTexture: swap the texture pushed last for another; one has to have been pushed. */
draw_list_set_texture :: fn(draw_list : ptr[mut ImDrawList], tex_ref #escaping : ImTextureRef) {
    if draw_list.cmd_header.tex_ref == tex_ref {
        return void
    }
    draw_list.cmd_header.tex_ref = tex_ref
    count :: draw_list.texture_stack.count
    // ImVector::back()'s assert
    assert(count > 0, "a texture pushed to swap")
    draw_list.texture_stack[count - 1] = tex_ref
    draw_list_on_changed_texture(draw_list)
}

/**
 * _SetPixelDensity: how many framebuffer pixels a unit is, which anti-aliasing fringes and rounding thresholds follow.
 *
 * @param pixel_density More than 0; 1 for a unit a pixel.
 */
draw_list_set_pixel_density :: fn(draw_list : ptr[mut ImDrawList], pixel_density : f32) {
    assert(pixel_density > 0, "a pixel density more than 0")
    draw_list.fringe_scale = 1.0 / pixel_density
    draw_list.inv_fringe_scale = pixel_density
    draw_list.fringe_scale_is_integer = im_is_truncated(draw_list.inv_fringe_scale)
}

/*
 * Reserve space for a number of vertices and indices.
 * You must finish filling your reserved data before calling draw_list_prim_reserve() again, as it may reallocate or
 * submit the intermediate results. PrimUnreserve() can be used to release unused allocations.
 */
/** PrimReserve: room for idx_count indexes and vtx_count vertices, counted into the last command; both at least 0. */
draw_list_prim_reserve :: fn(draw_list : ptr[mut ImDrawList], idx_count : i32, vtx_count : i32) {
    // Large mesh support (when enabled)
    if size_of(ImDrawIdx) == 2
        && (draw_list.vtx_current_idx + cast[u32](vtx_count) >= (1 << 16))
        && (draw_list.flags & ImDrawFlags_UseVtxOffset) != 0 {
        /*
         * FIXME: In theory we should be testing that vtx_count <64k here.
         * In practice, font_render_text() relies on reserving ahead for a worst case scenario so it is currently useful
         * for us to not make that check until we rework the text functions to handle clipping and large horizontal
         * lines better.
         */
        draw_list.cmd_header.vtx_offset = cast[u32](draw_list.vtx_buffer.count)
        draw_list_on_changed_vtx_offset(draw_list)
    }

    draw_cmd :: current_cmd(draw_list)
    draw_cmd.elem_count += cast[u32](idx_count)

    vtx_buffer_old_size :: draw_list.vtx_buffer.count
    grow_to(&draw_list.vtx_buffer, vtx_buffer_old_size + cast[usize](vtx_count))
    draw_list.vtx_write_ptr = vtx_buffer_old_size

    idx_buffer_old_size :: draw_list.idx_buffer.count
    grow_to(&draw_list.idx_buffer, idx_buffer_old_size + cast[usize](idx_count))
    draw_list.idx_write_ptr = idx_buffer_old_size
}

/*
 * Release the number of reserved vertices/indices from the end of the last reservation made with
 * draw_list_prim_reserve().
 */
/** PrimUnreserve: give back what the last draw_list_prim_reserve() didn't use; both at least 0. */
draw_list_prim_unreserve :: fn(draw_list : ptr[mut ImDrawList], idx_count : i32, vtx_count : i32) {
    draw_cmd :: current_cmd(draw_list)
    draw_cmd.elem_count -= cast[u32](idx_count)
    array_resize(&draw_list.vtx_buffer, draw_list.vtx_buffer.count - cast[usize](vtx_count))
    array_resize(&draw_list.idx_buffer, draw_list.idx_buffer.count - cast[usize](idx_count))
}

/*
 * We avoid using the ImVec2 math operators here to reduce cost to a minimum for debug/non-inlined builds.
 * We avoid using the 'do { } while (false)` idiom in those macros as they typically have overhead in debug builds.
 */
/**
 * IM_APPEND_VTX: write a vertex where draw_list_prim_reserve() left room, and count it.
 *
 * Upstream writes through _VtxWritePtr unchecked, trusting PrimReserve's count; the port checks, and a vertex past
 * what was reserved is dropped rather than written.
 */
im_append_vtx :: fn(draw_list : ptr[mut ImDrawList], px : f32, py : f32, uv : ImVec2, col : u32) {
    at :: draw_list.vtx_write_ptr
    // Bounds: PrimReserve reserved it, which its caller knows but this function can't be told
    if at < draw_list.vtx_buffer.count {
        draw_list.vtx_buffer[at] = ImDrawVert.{pos = f32.[px, py], uv = uv, col = col}
    }
    draw_list.vtx_write_ptr = at + 1
    draw_list.vtx_current_idx += 1
}

/**
 * IM_APPEND_TRI: write a triangle's three indexes where draw_list_prim_reserve() left room, checked as im_append_vtx
 * is.
 */
im_append_tri :: fn(draw_list : ptr[mut ImDrawList], a : u32, b : u32, c : u32) {
    at :: draw_list.idx_write_ptr
    indexes : mut ImDrawIdx[] = draw_list.idx_buffer
    // Bounds: PrimReserve reserved them, as im_append_vtx's vertex
    at1 :: at + 1
    at2 :: at + 2
    if at < indexes.count && at1 < indexes.count && at2 < indexes.count {
        indexes[at] = cast[ImDrawIdx](a)
        indexes[at1] = cast[ImDrawIdx](b)
        indexes[at2] = cast[ImDrawIdx](c)
    }
    draw_list.idx_write_ptr = at + 3
}

// Fully unrolled with inline call to keep our debug builds decently fast.
/** PrimRect: an axis aligned rectangle (composed of two triangles), after PrimReserve(6, 4). */
draw_list_prim_rect :: fn(draw_list : ptr[mut ImDrawList], a : ImVec2, c : ImVec2, col : u32) {
    b :: f32.[c.x, a.y]
    d :: f32.[a.x, c.y]
    uv :: draw_list_data(draw_list).tex_uv_white_pixel
    idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
    im_append_tri(draw_list, idx, idx + 1, idx + 2)
    im_append_tri(draw_list, idx, idx + 2, idx + 3)
    im_append_vtx(draw_list, a.x, a.y, uv, col)
    im_append_vtx(draw_list, b.x, b.y, uv, col)
    im_append_vtx(draw_list, c.x, c.y, uv, col)
    im_append_vtx(draw_list, d.x, d.y, uv, col)
}

/** PrimRectUV: a textured axis aligned rectangle, after PrimReserve(6, 4). */
draw_list_prim_rect_uv :: fn(
    draw_list : ptr[mut ImDrawList],
    a : ImVec2,
    c : ImVec2,
    uv_a : ImVec2,
    uv_c : ImVec2,
    col : u32
) {
    b :: f32.[c.x, a.y]
    d :: f32.[a.x, c.y]
    uv_b :: f32.[uv_c.x, uv_a.y]
    uv_d :: f32.[uv_a.x, uv_c.y]
    idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
    im_append_tri(draw_list, idx, idx + 1, idx + 2)
    im_append_tri(draw_list, idx, idx + 2, idx + 3)
    im_append_vtx(draw_list, a.x, a.y, uv_a, col)
    im_append_vtx(draw_list, b.x, b.y, uv_b, col)
    im_append_vtx(draw_list, c.x, c.y, uv_c, col)
    im_append_vtx(draw_list, d.x, d.y, uv_d, col)
}

/** PrimQuadUV: a textured quad, its corners in order, after PrimReserve(6, 4). */
draw_list_prim_quad_uv :: fn(
    draw_list : ptr[mut ImDrawList],
    a : ImVec2,
    b : ImVec2,
    c : ImVec2,
    d : ImVec2,
    uv_a : ImVec2,
    uv_b : ImVec2,
    uv_c : ImVec2,
    uv_d : ImVec2,
    col : u32
) {
    idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
    im_append_tri(draw_list, idx, idx + 1, idx + 2)
    im_append_tri(draw_list, idx, idx + 2, idx + 3)
    im_append_vtx(draw_list, a.x, a.y, uv_a, col)
    im_append_vtx(draw_list, b.x, b.y, uv_b, col)
    im_append_vtx(draw_list, c.x, c.y, uv_c, col)
    im_append_vtx(draw_list, d.x, d.y, uv_d, col)
}

/** _CalculateCenterBiasedOffset: how far ImDrawFlags_StrokeCenterBiased puts a stroke's outer side, in pixels. */
draw_list_calculate_center_biased_offset :: fn(draw_list : ptr[ImDrawList], thickness : f32) -> f32 {
    /*
     * Old jumpy one.
     * return IM_TRUNC(thickness * 0.5f / _FringeScale) * _FringeScale;
     */

    /*
     * Calculate outside offset for stroke position ImDrawFlags_StrokeCenterBiased
     * so that one side of the line is always at a pixel boundary.
     * For integer thicknesses, both sides of the line are on pixel boundaries.
     */
    screen_thickness :: thickness * draw_list.inv_fringe_scale
    s_thickness :: cast[i32](screen_thickness)
    return (cast[f32](s_thickness / 2) + cast[f32](s_thickness & 1) * (screen_thickness - cast[f32](s_thickness)))
        * draw_list.fringe_scale
}

/*
 * Check if R is considered to be worthy rounding. Can be only used within ImDrawList due to use of fringe_scale.
 * FIXME-OPT: Given unused padding space in ImDrawList would it make sense to store 0.25f * fringe_scale?
 */
/** IM_HAS_ROUNDING: whether a radius is worth rounding with. */
im_has_rounding :: fn(draw_list : ptr[ImDrawList], rad : f32) -> bool {
    return rad >= (0.25 * draw_list.fringe_scale)
}

/*
 * On AddPolyline() and AddConvexPolyFilled() we intentionally avoid using ImVec2 and superfluous function calls to
 * optimize debug/non-inlined builds.
 * - Those macros expects l-values and need to be used as their own statement.
 * - Those macros are intentionally not surrounded by the 'do {} while (0)' idiom because even that translates to
 *   runtime with debug compilers.
 */
/** IM_NORMALIZE2F_OVER_ZERO: a vector at length 1, or as it is when it's 0 long. */
im_normalize2f_over_zero :: fn(v : ImVec2) -> ImVec2 {
    d2 :: v.x * v.x + v.y * v.y
    if d2 > 0 {
        inv_len :: im_rsqrt(d2)
        return v * inv_len
    }
    return v
}

/** 500.0f (see #4053, #3366) */
IM_FIXNORMAL2F_MAX_INVLEN2 : f32 : 100.0

/** IM_FIXNORMAL2F: a vector scaled by 1 over its squared length, at most IM_FIXNORMAL2F_MAX_INVLEN2. */
im_fixnormal2f :: fn(v : ImVec2) -> ImVec2 {
    d2 :: v.x * v.x + v.y * v.y
    if d2 > 0.000001 {
        inv_len2 := 1.0 / d2
        if inv_len2 > IM_FIXNORMAL2F_MAX_INVLEN2 {
            inv_len2 = IM_FIXNORMAL2F_MAX_INVLEN2
        }
        return v * inv_len2
    }
    return v
}

/*
 * - The miter limit describes how much the miter cross section can be scaled before we turn it into a bevel instead.
 *   The minimum value of miter limit is 1.0, which translates to 180 (all corners are bevels); the higher the number,
 *   the closer to zero the angle is (never bevel a corner). The miter limit angle can be calculated as:
 *      miter_limit_angle = 2 * acos(1 / miter_limit)
 * - We can use the miter limit angle to figure out the maximum number of beveled corners in a convex polygon,
 *   to prevent having to allocate much extra memory (for a reasonable miter limit).
 *      (n - 2) * 360 > k * miter_limit_angle + (n - k) * 360
 *   Where, n = number of corners in a polygon, k = beveled corners. Solved for k, simplifies to:
 *      k < 360 / (180 - miter_limit_angle)
 *   To find a value strictly less than this:
 *      max_bevels = k = floor(360/(180-miter_limit_angle))
 */
/** Safeguard for miter corner calculation to avoid div by zero. cos(179.5) */
IM_POLYLINE_MITER_ANGLE_LIMIT : f32 : -0.9999619
/** (~29 deg corner) */
IM_POLYLINE_MITER_LIMIT : f32 : 4.0
/** For miter value 4.0 */
IM_POLYLINE_CONVEX_POLY_MAX_BEVELS :: 2

// Upstream picks IM_IS_TRUNCATED4 and IM_IS_TRUNCATED for debug builds' speed; the port calls the helpers.

/** ImAlphaMultiply: a colour with its alpha scaled; alpha_mul from 0 up to, not including, 1. */
im_alpha_multiply :: fn(col : u32, alpha_mul : f32) -> u32 {
    a := (col & IM_COL32_A_MASK) >> IM_COL32_A_SHIFT
    a = cast[u32](cast[f32](a) * alpha_mul) // We don't need to clamp 0..255 because alpha is in 0..1 range.
    return (col & ~IM_COL32_A_MASK) | (a << IM_COL32_A_SHIFT)
}

// Select texture and adjust fringe size for specified line thickness.
/**
 * _SelectLineTexture: the baked line texture for a thickness, and the fringe that scales it to the line.
 *
 * @param screen_thickness In framebuffer pixels; at least 1, as the caller has clamped it.
 * @param out_uv0 Set to the UV of the line's one side.
 * @param out_uv1 Set to the UV of its other side.
 * @param out_fringe Set to how much wider the line is drawn for the texture's anti-aliasing, 0 without.
 * @param flags With ImDrawFlags_AALines for the texture; without, the white pixel and no fringe.
 */
draw_list_select_line_texture :: fn(
    draw_list : ptr[ImDrawList],
    screen_thickness : f32,
    out_uv0 : ptr[mut ImVec2],
    out_uv1 : ptr[mut ImVec2],
    out_fringe : ptr[mut f32],
    flags : ImDrawFlags
) {
    // We assume that the screen_thickness has been clamped to 1.0 by the caller.
    data :: draw_list_data(draw_list)
    if (flags & ImDrawFlags_AALines) != 0 {
        /*
         * Handle the thickness between 1.0 - IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH].
         * We use super sampled textures in this range to make texture changes less noticeable.
         * There are IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT textures, where 0 maps to 1.0 and
         * IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT-1 maps to IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH (4.0).
         */
        texture_idx : i32
        if screen_thickness <= cast[f32](IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH) {
            texture_idx = cast[i32]((screen_thickness - 1.0) * cast[f32](IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT) + 0.5)
                + (IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1)
        }
        else if screen_thickness < cast[f32](IM_DRAWLIST_TEX_LINES_WIDTH_MAX) - 1.5 {
            texture_idx = cast[i32](screen_thickness + 0.5)
        }
        else {
            // Catches large values of screen_thickness (and +inf/NaN) that a ImMin() wouldn't.
            texture_idx = IM_DRAWLIST_TEX_LINES_WIDTH_MAX - 1
        }

        // Scale the fringe so that the texture matches the line thickness.
        tex_uv_lines :: data.tex_uv_lines or_else compute[ptr[ImVec4[DRAWLIST_TEX_LINES_COUNT]]] {
                assert(false, "ImDrawFlags_AALines without the atlas's baked lines")
                intrinsics.trap()
            }
        // Bounds: the branches keep it in range for screen_thickness >= 1, which isn't followed through the casts
        if texture_idx < 0 || cast[usize](texture_idx) >= DRAWLIST_TEX_LINES_COUNT {
            texture_idx = IM_DRAWLIST_TEX_LINES_WIDTH_MAX - 1
        }
        tex_uvs :: tex_uv_lines[cast[usize](texture_idx)]
        out_uv0.x = tex_uvs.x
        out_uv1.x = tex_uvs.y
        out_uv0.y = tex_uvs.z
        out_uv1.y = tex_uvs.z
        out_fringe^ = draw_list.fringe_scale * screen_thickness * tex_uvs.w // tex_uvs.w = 1 / thickness
    }
    else {
        // For no anti-alias we use fully opaque texture, and no fringe expansion.
        out_uv0^ = data.tex_uv_white_pixel
        out_uv1^ = data.tex_uv_white_pixel
        out_fringe^ = 0.0
    }
}

/** _GetStrokePos: the stroke position in flags, or a default when they have none. */
get_stroke_pos :: fn(flags : ImDrawFlags, default_stroke_pos : ImDrawFlags) -> ImDrawFlags {
    return if (flags & ImDrawFlags_StrokeMask_) != 0 { flags & ImDrawFlags_StrokeMask_ } else { default_stroke_pos }
}

/**
 * _AddPolyline: a stroke along points, anti-aliased through the baked line texture, joined by miters or clipped
 * bevels, and capped or closed.
 *
 * @param points The path, in pixels; fewer than 2 draw nothing.
 * @param col Its colour; with no alpha, nothing is drawn.
 * @param thickness In pixels; under one pixel, the line is drawn one pixel wide and fainter.
 * @param flags ImDrawFlags_Closed, a stroke position (the center by default), joins and caps; or'd with the list's.
 * @param max_inner_offset How far inside the path the stroke may reach, FLT_MAX for any; shapes limit it so a thick
 *     border doesn't fold over.
 */
draw_list_add_polyline_internal :: fn(
    draw_list : ptr[mut ImDrawList],
    points : ImVec2[],
    col : u32,
    thickness : f32,
    flags : ImDrawFlags,
    max_inner_offset : f32
) {
    points_count :: points.count
    if points_count < 2 || (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    col := col
    thickness := thickness
    screen_thickness := thickness * draw_list.inv_fringe_scale
    if screen_thickness < 1.0 {
        if screen_thickness < 1.0 / 255.0 {
            return void
        }
        col = im_alpha_multiply(col, screen_thickness)
        screen_thickness = 1.0
        thickness = draw_list.fringe_scale
    }

    /*
     * If this assert triggers on legacy code:
     * - 1.92.8 (2025/05): swapped the order of the last two parameters: flags, thickness --> thickness, flags. This
     *   should normally be caught by compile-time type-checking.
     * - 1.92.8 (2025/05): changed value of ImDrawList_Closed which was previously guaranteed to be == 1. Hardcoded use
     *   of 1 or true should be replaced.
     * Read more details near AddRect() + see "API BREAKING CHANGES" section for 1.82, 1.90 and 1.92.8.
     */
    flags := flags | draw_list.flags
    if (flags & ImDrawFlags_InvalidMask_) != 0 {
        draw_list_error(draw_list, "Incorrect parameter. Did you swap 'thickness' and 'flags'?")
        return void
    }

    // Allocate data for temp buffers
    data :: draw_list_data(draw_list)
    // Upstream keeps the squared lengths in TempBuffer after the normals; the port's are in temp_sqr_lengths
    grow_to(&data.temp_buffer, points_count)
    grow_to(&data.temp_sqr_lengths, points_count)
    normals :: data.temp_buffer[0..<points_count]
    sqr_lengths :: data.temp_sqr_lengths[0..<points_count]

    // Calculate normals for each line segment
    for i in 0..<(points_count - 1) {
        dx :: points[i + 1].x - points[i].x
        dy :: points[i + 1].y - points[i].y
        d2 :: dx * dx + dy * dy
        inv_len :: if d2 > 0.0 { im_rsqrt_precise(d2) } else { 0.0 }
        normals[i].x = -dy * inv_len
        normals[i].y = dx * inv_len
        sqr_lengths[i] = d2
    }
    if (flags & ImDrawFlags_Closed) != 0 {
        dx :: points[0].x - points[points_count - 1].x
        dy :: points[0].y - points[points_count - 1].y
        d2 :: dx * dx + dy * dy
        inv_len :: if d2 > 0.0 { im_rsqrt_precise(d2) } else { 0.0 }
        normals[points_count - 1].x = -dy * inv_len
        normals[points_count - 1].y = dx * inv_len
        sqr_lengths[points_count - 1] = d2
    }
    else {
        normals[points_count - 1] = normals[points_count - 2]
        sqr_lengths[points_count - 1] = 0.0
    }

    uv0 : ImVec2
    uv1 : ImVec2
    fringe : f32
    draw_list_select_line_texture(draw_list, screen_thickness, &uv0, &uv1, &fringe, flags)

    col_trans :: col & ~IM_COL32_A_MASK

    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeCenter)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        flags = (flags | ImDrawFlags_JoinMiter) & ~ImDrawFlags_AALineEnds
    }

    closed :: (flags & ImDrawFlags_Closed) != 0
    miters_only :: (flags & ImDrawFlags_JoinMiter) != 0
    miter_distance_limit_sqr :: IM_POLYLINE_MITER_LIMIT * IM_POLYLINE_MITER_LIMIT

    thickness0 := (thickness + fringe) * 0.5 // Center (or legacy)
    if stroke_pos == ImDrawFlags_StrokeOutside {
        thickness0 = thickness + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        thickness0 = draw_list_calculate_center_biased_offset(draw_list, thickness) + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeInside {
        thickness0 = fringe * 0.5
    }
    thickness1 := (thickness + fringe) - thickness0

    idx_count : i32 = 0
    vtx_count : i32 = 0
    max_verts_per_point : i32 = if miters_only { 2 } else { 4 }
    max_tris_per_point : i32 = if miters_only { 2 } else { 5 }
    count :: cast[i32](points_count)
    if closed {
        vtx_count = /*body*/ count * max_verts_per_point + /*closing*/ 2
        idx_count = (/*body*/ count * max_tris_per_point + /*closing*/ 2) * 3
    }
    else {
        vtx_count = /*body*/ (count - 2) * max_verts_per_point + /*caps*/ (4 * 2)
        idx_count = (/*body*/ (count - 2) * max_tris_per_point + /*last seg*/ 2 + /*caps*/ (2 * 2)) * 3
    }
    draw_list_prim_reserve(draw_list, idx_count, vtx_count)

    /*
     * The points that use uv2 are placed directly on the path (offset = 0), calculate the texture position from stroke
     * offsets.
     */
    ratio :: thickness0 / (thickness0 + thickness1)
    uv2 :: f32.[uv0.x + (uv1.x - uv0.x) * ratio, uv0.y]

    /*
     * Clamp inner offset and adjust texture coordinates to match the change.
     * This is used by some of the convex shape rendering to avoid rendering artifacts when thickness is about to fill
     * the whole shape.
     */
    if thickness1 > max_inner_offset {
        thickness1 = max_inner_offset
        s :: (thickness0 + thickness1) / (thickness + fringe)
        du :: uv1.x - uv0.x
        uv1.x = uv0.x + du * s
    }

    // Used for end caps, does not use "fringe" since end cap AA is not using the texture.
    half_aa :: draw_list.fringe_scale * 0.5
    use_aa_ends :: (flags & (ImDrawFlags_AALines | ImDrawFlags_AALineEnds))
        == (ImDrawFlags_AALines | ImDrawFlags_AALineEnds)

    first_vtx_offset :: draw_list.vtx_write_ptr
    base_idx := draw_list.vtx_current_idx

    pa : ImVec2
    pb : ImVec2
    dir : ImVec2
    p1 : ImVec2
    n1 : ImVec2
    len_sqr1 : f32

    point_idx := cast[usize](0)
    point_end := points_count
    if !closed {
        // Start cap
        point_idx += 1
        point_end -= 1
        p1 = points[0]
        n1 = normals[0]
        len_sqr1 = sqr_lengths[0]

        dir.x = n1.y
        dir.y = -n1.x
        if (flags & ImDrawFlags_CapSquare) != 0 {
            p1.x -= dir.x * thickness * 0.5
            p1.y -= dir.y * thickness * 0.5
        }

        if !use_aa_ends {
            base_idx = draw_list.vtx_current_idx
            im_append_vtx(draw_list, p1.x - n1.x * thickness0, p1.y - n1.y * thickness0, uv0, col)
            im_append_vtx(draw_list, p1.x + n1.x * thickness1, p1.y + n1.y * thickness1, uv1, col)
        }
        else {
            pa.x = p1.x - dir.x * half_aa
            pa.y = p1.y - dir.y * half_aa
            pb.x = p1.x + dir.x * half_aa
            pb.y = p1.y + dir.y * half_aa

            base_idx = draw_list.vtx_current_idx
            im_append_vtx(draw_list, pa.x - n1.x * thickness0, pa.y - n1.y * thickness0, uv0, col_trans)
            im_append_vtx(draw_list, pa.x + n1.x * thickness1, pa.y + n1.y * thickness1, uv1, col_trans)

            next_base_idx :: draw_list.vtx_current_idx
            im_append_vtx(draw_list, pb.x - n1.x * thickness0, pb.y - n1.y * thickness0, uv0, col)
            im_append_vtx(draw_list, pb.x + n1.x * thickness1, pb.y + n1.y * thickness1, uv1, col)

            // AA cap
            im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
            im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
            base_idx = next_base_idx
        }
    }
    else {
        // Wrap around segment
        p1 = points[points_count - 1]
        n1 = normals[points_count - 1]
        len_sqr1 = sqr_lengths[points_count - 1]

        // This will be filled later, allocate space.
        base_idx = draw_list.vtx_current_idx
        im_append_vtx(draw_list, 0, 0, uv0, col)
        im_append_vtx(draw_list, 0, 0, uv1, col)
    }

    if miters_only {
        loop {
            n0 :: n1
            p1 = points[point_idx]
            n1 = normals[point_idx]

            // theta is the angle between two segments
            cos_theta :: n0.x * n1.x + n0.y * n1.y

            // miter offset formula is derived here: https://www.angusj.com/clipper2/Docs/Trigonometry.htm
            cos_theta_clamped :: max(IM_POLYLINE_MITER_ANGLE_LIMIT, cos_theta) // Avoid div by 0.
            miter_scale_factor :: min(cast[f32](1000.0), 1.0 / (1.0 + cos_theta_clamped))
            miter_offset_x :: (n0.x + n1.x) * miter_scale_factor
            miter_offset_y :: (n0.y + n1.y) * miter_scale_factor

            // Miter
            next_base_idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
            im_append_vtx(draw_list, p1.x - miter_offset_x * thickness0, p1.y - miter_offset_y * thickness0, uv0, col) // 2
            im_append_vtx(draw_list, p1.x + miter_offset_x * thickness1, p1.y + miter_offset_y * thickness1, uv1, col) // 3

            // Connect prev to next
            im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
            im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)

            base_idx = next_base_idx

            point_idx += 1
        }
        while point_idx < point_end
    }
    else {
        loop {
            n0 :: n1
            len_sqr0 :: len_sqr1
            p1 = points[point_idx]
            n1 = normals[point_idx]
            len_sqr1 = sqr_lengths[point_idx]

            // theta is the angle between two segments
            cos_theta :: n0.x * n1.x + n0.y * n1.y
            sin_theta :: n0.y * n1.x - n0.x * n1.y

            // miter offset formula is derived here: https://www.angusj.com/clipper2/Docs/Trigonometry.htm
            cos_theta_clamped :: max(IM_POLYLINE_MITER_ANGLE_LIMIT, cos_theta) // Avoid div by 0.
            miter_scale_factor :: min(cast[f32](1000.0), 1.0 / (1.0 + cos_theta_clamped))
            miter_offset_x := (n0.x + n1.x) * miter_scale_factor
            miter_offset_y := (n0.y + n1.y) * miter_scale_factor

            miter_distance_sqr :: miter_offset_x * miter_offset_x + miter_offset_y * miter_offset_y

            if miter_distance_sqr > miter_distance_limit_sqr {
                // Clipped bevel

                // Limit the inner miter offset to avoid overshooting.
                ref_thickness :: if sin_theta < 0.0 { thickness1 } else { thickness0 }
                ref_thickness_sqr :: ref_thickness * ref_thickness
                limit_sqr :: max(max(len_sqr0, len_sqr1), ref_thickness_sqr)
                ref_miter_dist_sqr :: miter_distance_sqr * ref_thickness_sqr
                if ref_miter_dist_sqr > limit_sqr {
                    scale :: intrinsics.square_root(limit_sqr / ref_miter_dist_sqr)
                    miter_offset_x *= scale
                    miter_offset_y *= scale
                }

                bn :: im_normalize2f_over_zero(f32.[n0.x + n1.x, n0.y + n1.y])
                bn_x :: bn.x
                bn_y :: bn.y

                side_offset :: ((n0.x * bn_x + n0.y * bn_y) - 1.0) / (n0.y * bn_x - n0.x * bn_y)
                sd_x :: bn_y * side_offset
                sd_y :: -bn_x * side_offset

                // Bevel
                if sin_theta < 0.0 {
                    im_append_vtx(
                        draw_list,
                        p1.x - (bn_x + sd_x) * thickness0,
                        p1.y - (bn_y + sd_y) * thickness0,
                        uv0,
                        col
                    ) // 2
                    im_append_vtx(draw_list, p1.x, p1.y, uv2, col) // 3
                    next_base_idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
                    im_append_vtx(
                        draw_list,
                        p1.x - (bn_x - sd_x) * thickness0,
                        p1.y - (bn_y - sd_y) * thickness0,
                        uv0,
                        col
                    ) // 4
                    im_append_vtx(
                        draw_list,
                        p1.x + miter_offset_x * thickness1,
                        p1.y + miter_offset_y * thickness1,
                        uv1,
                        col
                    ) // 5

                    // Connect prev to next
                    im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 5)
                    im_append_tri(draw_list, base_idx + 0, base_idx + 5, base_idx + 1)
                    // Bevel
                    im_append_tri(draw_list, base_idx + 3, base_idx + 5, base_idx + 2)
                    im_append_tri(draw_list, base_idx + 3, base_idx + 2, base_idx + 4)
                    im_append_tri(draw_list, base_idx + 3, base_idx + 4, base_idx + 5)
                    base_idx = next_base_idx
                }
                else {
                    im_append_vtx(
                        draw_list,
                        p1.x + (bn_x + sd_x) * thickness1,
                        p1.y + (bn_y + sd_y) * thickness1,
                        uv1,
                        col
                    ) // 2
                    im_append_vtx(draw_list, p1.x, p1.y, uv2, col) // 3
                    next_base_idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
                    im_append_vtx(
                        draw_list,
                        p1.x - miter_offset_x * thickness0,
                        p1.y - miter_offset_y * thickness0,
                        uv0,
                        col
                    ) // 4
                    im_append_vtx(
                        draw_list,
                        p1.x + (bn_x - sd_x) * thickness1,
                        p1.y + (bn_y - sd_y) * thickness1,
                        uv1,
                        col
                    ) // 5

                    // Connect prev to next
                    im_append_tri(draw_list, base_idx + 0, base_idx + 4, base_idx + 2)
                    im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 1)
                    // Bevel
                    im_append_tri(draw_list, base_idx + 3, base_idx + 2, base_idx + 4)
                    im_append_tri(draw_list, base_idx + 3, base_idx + 4, base_idx + 5)
                    im_append_tri(draw_list, base_idx + 3, base_idx + 5, base_idx + 2)
                    base_idx = next_base_idx
                }
            }
            else {
                // Miter
                next_base_idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
                im_append_vtx(
                    draw_list,
                    p1.x - miter_offset_x * thickness0,
                    p1.y - miter_offset_y * thickness0,
                    uv0,
                    col
                ) // 2
                im_append_vtx(
                    draw_list,
                    p1.x + miter_offset_x * thickness1,
                    p1.y + miter_offset_y * thickness1,
                    uv1,
                    col
                ) // 3

                // Connect prev to next
                im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
                im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
                base_idx = next_base_idx
            }

            point_idx += 1
        }
        while point_idx < point_end
    }

    // End cap
    if !closed {
        p1 = points[points_count - 1]
        n1 = normals[points_count - 1]

        // End cap
        dir.x = n1.y
        dir.y = -n1.x
        if (flags & ImDrawFlags_CapSquare) != 0 {
            p1.x += dir.x * thickness * 0.5
            p1.y += dir.y * thickness * 0.5
        }

        if !use_aa_ends {
            im_append_vtx(draw_list, p1.x - n1.x * thickness0, p1.y - n1.y * thickness0, uv0, col)
            im_append_vtx(draw_list, p1.x + n1.x * thickness1, p1.y + n1.y * thickness1, uv1, col)

            // Connect
            im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
            im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
        }
        else {
            pa.x = p1.x - dir.x * half_aa
            pa.y = p1.y - dir.y * half_aa
            pb.x = p1.x + dir.x * half_aa
            pb.y = p1.y + dir.y * half_aa

            next_base_idx :: draw_list.vtx_current_idx
            im_append_vtx(draw_list, pa.x - n1.x * thickness0, pa.y - n1.y * thickness0, uv0, col)
            im_append_vtx(draw_list, pa.x + n1.x * thickness1, pa.y + n1.y * thickness1, uv1, col)

            im_append_vtx(draw_list, pb.x - n1.x * thickness0, pb.y - n1.y * thickness0, uv0, col_trans)
            im_append_vtx(draw_list, pb.x + n1.x * thickness1, pb.y + n1.y * thickness1, uv1, col_trans)

            // Connect
            im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
            im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
            base_idx = next_base_idx

            // AA cap
            im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
            im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
        }
    }
    else {
        // Connect the path.
        source :: cast[usize](draw_list.cmd_header.vtx_offset) + cast[usize](base_idx)
        vtx : mut ImDrawVert[] = draw_list.vtx_buffer
        // Bounds: both pairs were written above, which the checks can't follow
        for k in 0..<cast[usize](2) {
            if first_vtx_offset + k < vtx.count && source + k < vtx.count {
                vtx[first_vtx_offset + k] = vtx[source + k]
            }
        }
    }

    // Restore unused memory
    cur_idx_offset :: draw_list.idx_write_ptr
    cur_vtx_offset :: draw_list.vtx_write_ptr
    remaining_idx_count :: cast[i32](draw_list.idx_buffer.count) - cast[i32](cur_idx_offset)
    remaining_vtx_count :: cast[i32](draw_list.vtx_buffer.count) - cast[i32](cur_vtx_offset)
    draw_list_prim_unreserve(draw_list, remaining_idx_count, remaining_vtx_count)
}

/*
 * - We intentionally avoid using ImVec2 and its math operators here to reduce cost to a minimum for debug/non-inlined
 *   builds.
 * - Filled shapes must always use clockwise winding order. The anti-aliasing fringe depends on it. Counter-clockwise
 *   shapes will have "inward" anti-aliasing.
 */
/**
 * AddConvexPolyFilled: a convex polygon, filled, with an anti-aliased fringe when ImDrawFlags_AAFill is on.
 *
 * @param points Its corners, clockwise; fewer than 3 draw nothing.
 * @param flags ImDrawFlags_JoinMiter for miters only at the fringe's corners; or'd with the list's.
 */
draw_list_add_convex_poly_filled :: fn(
    draw_list : ptr[mut ImDrawList],
    points : ImVec2[],
    col : u32,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    points_count :: points.count
    if points_count < 3 || (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    data :: draw_list_data(draw_list)
    uv :: data.tex_uv_white_pixel
    flags :: flags | draw_list.flags
    count :: cast[i32](points_count)
    if (flags & ImDrawFlags_AAFill) != 0 {
        half_aa :: draw_list.fringe_scale * 0.5
        col_trans :: col & ~IM_COL32_A_MASK
        miters_only :: (flags & ImDrawFlags_JoinMiter) != 0
        miter_distance_limit_sqr :: IM_POLYLINE_MITER_LIMIT * IM_POLYLINE_MITER_LIMIT

        idx_count :: ((count - 2) + count * 2 + IM_POLYLINE_CONVEX_POLY_MAX_BEVELS) * 3
        vtx_count :: count * 2 + IM_POLYLINE_CONVEX_POLY_MAX_BEVELS
        draw_list_prim_reserve(draw_list, idx_count, vtx_count)
        start_vtx_ptr :: draw_list.vtx_write_ptr
        start_idx_ptr :: draw_list.idx_write_ptr

        /*
         * Compute normals and segment lengths
         * Upstream keeps the squared lengths in TempBuffer after the normals; the port's are in temp_sqr_lengths
         */
        grow_to(&data.temp_buffer, points_count)
        grow_to(&data.temp_sqr_lengths, points_count)
        temp_normals :: data.temp_buffer[0..<points_count]
        temp_sqr_lengths :: data.temp_sqr_lengths[0..<points_count]
        i0 := points_count - 1
        for i1 in 0..<points_count {
            p0 :: points[i0]
            p1 :: points[i1]
            dx := p1.x - p0.x
            dy := p1.y - p0.y
            d2 :: dx * dx + dy * dy
            if d2 > 0.0 {
                inv_len :: im_rsqrt_precise(d2)
                dx *= inv_len
                dy *= inv_len
            }
            temp_normals[i0].x = dy
            temp_normals[i0].y = -dx
            temp_sqr_lengths[i0] = d2
            i0 = i1
        }

        vtx_inner_idx :: draw_list.vtx_current_idx
        inner_vtx_ptr := draw_list.vtx_write_ptr
        draw_list.vtx_write_ptr += points_count
        draw_list.vtx_current_idx += cast[u32](points_count)

        /*
         * This should be the index of the last vertex, but we don't know it yet. Will need to patch once we're done.
         */
        prev_outer_idx := cast[u32](0)
        if miters_only {
            i0 = points_count - 1
            for i1 in 0..<points_count {
                p1 :: points[i1]
                n0 :: temp_normals[i0]
                n1 :: temp_normals[i1]

                // theta is the angle between two segments
                cos_theta :: n0.x * n1.x + n0.y * n1.y
                // miter offset formula is derived here: https://www.angusj.com/clipper2/Docs/Trigonometry.htm
                cos_theta_clamped :: max(IM_POLYLINE_MITER_ANGLE_LIMIT, cos_theta) // Avoid div by 0.
                miter_scale_factor :: min(cast[f32](1000.0), 1.0 / (1.0 + cos_theta_clamped))
                miter_offset_x :: (n0.x + n1.x) * miter_scale_factor * half_aa
                miter_offset_y :: (n0.y + n1.y) * miter_scale_factor * half_aa

                // Inner
                write_inner_vtx(draw_list, inner_vtx_ptr, p1.x - miter_offset_x, p1.y - miter_offset_y, uv, col)
                inner_vtx_ptr += 1

                prev_inner_idx :: vtx_inner_idx + cast[u32](i0)
                inner_idx :: vtx_inner_idx + cast[u32](i1)
                outer_idx :: draw_list.vtx_current_idx

                // Outer
                im_append_vtx(draw_list, p1.x + miter_offset_x, p1.y + miter_offset_y, uv, col_trans)
                // Connect with previous
                im_append_tri(draw_list, prev_outer_idx, outer_idx, inner_idx)
                im_append_tri(draw_list, prev_outer_idx, inner_idx, prev_inner_idx)

                prev_outer_idx = outer_idx
                i0 = i1
            }
        }
        else {
            bevel_count := 0
            i0 = points_count - 1
            for i1 in 0..<points_count {
                p1 :: points[i1]
                n0 :: temp_normals[i0]
                n1 :: temp_normals[i1]

                // theta is the angle between two segments
                cos_theta :: n0.x * n1.x + n0.y * n1.y
                // miter offset formula is derived here: https://www.angusj.com/clipper2/Docs/Trigonometry.htm
                cos_theta_clamped :: max(IM_POLYLINE_MITER_ANGLE_LIMIT, cos_theta) // Avoid div by 0.
                miter_scale_factor :: min(cast[f32](1000.0), 1.0 / (1.0 + cos_theta_clamped))
                miter_offset_x := (n0.x + n1.x) * miter_scale_factor
                miter_offset_y := (n0.y + n1.y) * miter_scale_factor

                miter_distance_sqr :: miter_offset_x * miter_offset_x + miter_offset_y * miter_offset_y
                bevel :: miter_distance_sqr > miter_distance_limit_sqr
                if bevel {
                    /*
                     * Limit inner bevel so that it is does not shoot out outside the polygon.
                     * (using ImMax is intentional: using min limited too much in Mikko's tests when you have short
                     * edge next to long one. The idea of that check is to keep that worst case overshoot no bigger
                     * than the polygon)
                     */
                    ref_thickness_sqr :: half_aa * half_aa
                    limit_sqr :: max(temp_sqr_lengths[i0], temp_sqr_lengths[i1])
                    ref_miter_dist_sqr :: miter_distance_sqr * ref_thickness_sqr
                    if ref_miter_dist_sqr > limit_sqr {
                        scale :: intrinsics.square_root(limit_sqr / ref_miter_dist_sqr)
                        miter_offset_x *= scale
                        miter_offset_y *= scale
                    }
                }

                miter_offset_x *= half_aa
                miter_offset_y *= half_aa

                // Inner
                write_inner_vtx(draw_list, inner_vtx_ptr, p1.x - miter_offset_x, p1.y - miter_offset_y, uv, col)
                inner_vtx_ptr += 1

                prev_inner_idx :: vtx_inner_idx + cast[u32](i0)
                inner_idx :: vtx_inner_idx + cast[u32](i1)
                outer_idx := draw_list.vtx_current_idx

                // Outer
                if bevel && bevel_count < IM_POLYLINE_CONVEX_POLY_MAX_BEVELS {
                    /*
                     * Because the polygon is convex, we know the maximum number of bevel corners we can hit (which is
                     * very small number). We keep track of them just in case the calculations disagree.
                     */
                    bevel_count += 1

                    im_append_vtx(draw_list, p1.x + n0.x * half_aa, p1.y + n0.y * half_aa, uv, col_trans)
                    im_append_vtx(draw_list, p1.x + n1.x * half_aa, p1.y + n1.y * half_aa, uv, col_trans)
                    // Connect with previous
                    im_append_tri(draw_list, prev_outer_idx, outer_idx, inner_idx)
                    im_append_tri(draw_list, prev_outer_idx, inner_idx, prev_inner_idx)
                    // Fill bevel
                    im_append_tri(draw_list, outer_idx, outer_idx + 1, inner_idx)
                    outer_idx += 1
                }
                else {
                    im_append_vtx(draw_list, p1.x + miter_offset_x, p1.y + miter_offset_y, uv, col_trans)
                    // Connect with previous
                    im_append_tri(draw_list, prev_outer_idx, outer_idx, inner_idx)
                    im_append_tri(draw_list, prev_outer_idx, inner_idx, prev_inner_idx)
                }

                prev_outer_idx = outer_idx
                i0 = i1
            }
        }

        // Patch first segment to wrap around
        indexes : mut ImDrawIdx[] = draw_list.idx_buffer
        // Bounds: the first triangles were written above, which the checks can't follow
        if start_idx_ptr < indexes.count {
            indexes[start_idx_ptr] = cast[ImDrawIdx](prev_outer_idx)
        }
        start_idx_ptr_3 :: start_idx_ptr + 3
        if start_idx_ptr_3 < indexes.count {
            indexes[start_idx_ptr_3] = cast[ImDrawIdx](prev_outer_idx)
        }

        // Add indices for fill
        for i in cast[u32](2)..<cast[u32](points_count) {
            im_append_tri(draw_list, vtx_inner_idx, vtx_inner_idx + i - 1, vtx_inner_idx + i)
        }

        idx_used :: cast[i32](draw_list.idx_write_ptr - start_idx_ptr)
        vtx_used :: cast[i32](draw_list.vtx_write_ptr - start_vtx_ptr)
        assert(idx_used <= idx_count && vtx_used <= vtx_count, "no more written than reserved")
        if idx_used < idx_count || vtx_used < vtx_count {
            draw_list_prim_unreserve(draw_list, idx_count - idx_used, vtx_count - vtx_used)
        }
    }
    else {
        // Non Anti-aliased Fill
        idx_count :: (count - 2) * 3
        vtx_count :: count
        draw_list_prim_reserve(draw_list, idx_count, vtx_count)
        base_idx :: draw_list.vtx_current_idx
        for i in 0..<points_count {
            im_append_vtx(draw_list, points[i].x, points[i].y, uv, col)
        }
        for i in cast[u32](2)..<cast[u32](points_count) {
            im_append_tri(draw_list, base_idx, base_idx + i - 1, base_idx + i)
        }
    }
}

/**
 * Write an inner vertex of AddConvexPolyFilled's fringe at a reserved index, without counting it: upstream writes
 * through inner_vtx_ptr, which runs behind _VtxWritePtr. Checked as im_append_vtx is.
 */
write_inner_vtx :: fn(draw_list : ptr[mut ImDrawList], at : usize, px : f32, py : f32, uv : ImVec2, col : u32) {
    // Bounds: PrimReserve reserved it, which its caller knows but this function can't be told
    if at < draw_list.vtx_buffer.count {
        draw_list.vtx_buffer[at] = ImDrawVert.{pos = f32.[px, py], uv = uv, col = col}
    }
}

/*
 * Calculates arc step and step count for 90 degree arc. The calculated arc step will complete a 90 degree arc when
 * stepped arc_step_count times.
 */
/**
 * CalcCornerArcStepAndCount: the step through the arc table for a circle's segment count, and how many make a
 * quarter circle.
 *
 * @param segment_count The circle's segments; more than 0.
 * @param arc_step Set to the step, 1 to a quarter of the table.
 * @param arc_step_count Set to how many steps make a quarter circle.
 */
calc_corner_arc_step_and_count :: fn(segment_count : i32, arc_step : ptr[mut i32], arc_step_count : ptr[mut i32]) {
    arc_step^ = clamp(IM_DRAWLIST_ARCFAST_SAMPLE_MAX / segment_count, 1, IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4)
    arc_step_count^ = (IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4) / arc_step^
    // Make sure that the arc step can iterate 90 degree arc.
    if (arc_step^ * arc_step_count^) != (IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4) {
        arc_step^ = (IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4) / arc_step_count^
    }
}

/**
 * _PathArcToFastEx: an arc into the path from the arc table, from sample a_min_sample to a_max_sample, either way
 * round.
 *
 * @param radius In pixels; too small to round, the center alone is added.
 * @param a_min_sample Where it starts, in samples of the table, IM_DRAWLIST_ARCFAST_SAMPLE_MAX a turn; any whole
 *     number, wrapped.
 * @param a_max_sample Where it ends, likewise.
 * @param a_step The samples between points, at most a quarter turn; 0 or less for the radius's own.
 */
draw_list_path_arc_to_fast_ex :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    a_min_sample : i32,
    a_max_sample : i32,
    a_step : i32
) {
    if !im_has_rounding(draw_list, radius) {
        array_add(&draw_list.path, center)
        return void
    }

    // Calculate arc auto segment step size
    a_step := a_step
    if a_step <= 0 {
        // Calculate step size using the common function. No need to clamp, the step is already in range.
        auto_seg_count :: draw_list_calc_circle_auto_segment_count(draw_list, radius)
        arc_step_count : i32
        calc_corner_arc_step_and_count(auto_seg_count, &a_step, &arc_step_count)
    }
    else {
        // Make sure we never do steps larger than one quarter of the circle
        a_step = clamp(a_step, 1, IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4)
    }

    sample_range :: abs(a_max_sample - a_min_sample)
    a_next_step :: a_step

    samples := sample_range + 1
    extra_max_sample := false
    if a_step > 1 {
        samples = sample_range / a_step + 1
        overstep :: sample_range % a_step

        if overstep > 0 {
            extra_max_sample = true
            samples += 1

            /*
             * When we have overstep to avoid awkwardly looking one long line and one tiny one at the end,
             * distribute first step range evenly between them by reducing first step size.
             */
            if sample_range > 0 {
                a_step -= (a_step - overstep) / 2
            }
        }
    }

    old_size :: draw_list.path.count
    array_resize(&draw_list.path, old_size + cast[usize](samples))
    out_ptr := old_size

    data :: draw_list_data(draw_list)
    sample_index := a_min_sample
    if sample_index < 0 || sample_index >= IM_DRAWLIST_ARCFAST_SAMPLE_MAX {
        sample_index = sample_index % IM_DRAWLIST_ARCFAST_SAMPLE_MAX
        if sample_index < 0 {
            sample_index += IM_DRAWLIST_ARCFAST_SAMPLE_MAX
        }
    }

    if a_max_sample >= a_min_sample {
        a := a_min_sample
        loop {
            /*
             * a_step is clamped to IM_DRAWLIST_ARCFAST_SAMPLE_MAX, so we have guaranteed that it will not wrap over
             * range twice or more
             */
            if sample_index >= IM_DRAWLIST_ARCFAST_SAMPLE_MAX {
                sample_index -= IM_DRAWLIST_ARCFAST_SAMPLE_MAX
            }

            s :: arc_fast_vtx(data, sample_index)
            write_path_point(draw_list, out_ptr, f32.[center.x + s.x * radius, center.y + s.y * radius])
            out_ptr += 1
            a += a_step
            sample_index += a_step
            a_step = a_next_step
        }
        while a <= a_max_sample
    }
    else {
        a := a_min_sample
        loop {
            /*
             * a_step is clamped to IM_DRAWLIST_ARCFAST_SAMPLE_MAX, so we have guaranteed that it will not wrap over
             * range twice or more
             */
            if sample_index < 0 {
                sample_index += IM_DRAWLIST_ARCFAST_SAMPLE_MAX
            }

            s :: arc_fast_vtx(data, sample_index)
            write_path_point(draw_list, out_ptr, f32.[center.x + s.x * radius, center.y + s.y * radius])
            out_ptr += 1
            a -= a_step
            sample_index -= a_step
            a_step = a_next_step
        }
        while a >= a_max_sample
    }

    if extra_max_sample {
        normalized_max_sample := a_max_sample % IM_DRAWLIST_ARCFAST_SAMPLE_MAX
        if normalized_max_sample < 0 {
            normalized_max_sample += IM_DRAWLIST_ARCFAST_SAMPLE_MAX
        }

        s :: arc_fast_vtx(data, normalized_max_sample)
        write_path_point(draw_list, out_ptr, f32.[center.x + s.x * radius, center.y + s.y * radius])
        out_ptr += 1
    }

    assert(draw_list.path.count == out_ptr, "every sample written")
}

/** The arc table's sample at an index, which is in the table. */
arc_fast_vtx :: fn(data : ptr[ImDrawListSharedData], sample_index : i32) -> ImVec2 {
    // Bounds: the caller wraps it into the table, which the checks can't follow
    if sample_index < 0 || cast[usize](sample_index) >= data.arc_fast_vtx.count {
        assert(false, "a sample in the arc table")
        return f32.[0, 0]
    }
    return data.arc_fast_vtx[cast[usize](sample_index)]
}

/**
 * Write a point of the path that _PathArcToFastEx() resized it for: upstream writes through out_ptr unchecked. Checked
 * as im_append_vtx is.
 */
write_path_point :: fn(draw_list : ptr[mut ImDrawList], at : usize, point : ImVec2) {
    // Bounds: the path was resized for it, which the caller knows but this function can't be told
    if at < draw_list.path.count {
        draw_list.path[at] = point
    }
}

/**
 * _PathArcToN: an arc into the path, num_segments segments from a_min to a_max, a point at both ends.
 *
 * @param a_min Where it starts, in radians from east, clockwise.
 * @param a_max Where it ends.
 * @param num_segments More than 0.
 */
draw_list_path_arc_to_n :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    a_min : f32,
    a_max : f32,
    num_segments : i32
) {
    if !im_has_rounding(draw_list, radius) {
        array_add(&draw_list.path, center)
        return void
    }

    /*
     * Note that we are adding a point at both a_min and a_max.
     * If you are trying to draw a full closed circle you don't want the overlapping points!
     */
    array_reserve(&draw_list.path, draw_list.path.count + cast[usize](num_segments + 1))
    for i in 0..=num_segments {
        a :: a_min + (cast[f32](i) / cast[f32](num_segments)) * (a_max - a_min)
        array_add(&draw_list.path, f32.[center.x + math.cos(a) * radius, center.y + math.sin(a) * radius])
    }
}

// 0: East, 3: South, 6: West, 9: North, 12: East
/** PathArcToFast: an arc into the path in twelfths of a circle, from the arc table. */
draw_list_path_arc_to_fast :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    a_min_of_12 : i32,
    a_max_of_12 : i32
) {
    if !im_has_rounding(draw_list, radius) {
        array_add(&draw_list.path, center)
        return void
    }
    draw_list_path_arc_to_fast_ex(
        draw_list,
        center,
        radius,
        a_min_of_12 * IM_DRAWLIST_ARCFAST_SAMPLE_MAX / 12,
        a_max_of_12 * IM_DRAWLIST_ARCFAST_SAMPLE_MAX / 12,
        0
    )
}

/**
 * PathArcTo: an arc into the path from a_min to a_max, either way round.
 *
 * @param a_min Where it starts, in radians from east, clockwise.
 * @param a_max Where it ends.
 * @param num_segments 0 for the radius's own count, from the arc table where it can be.
 */
draw_list_path_arc_to :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    a_min : f32,
    a_max : f32,
    num_segments : i32 = 0
) {
    if !im_has_rounding(draw_list, radius) {
        array_add(&draw_list.path, center)
        return void
    }

    if num_segments > 0 {
        draw_list_path_arc_to_n(draw_list, center, radius, a_min, a_max, num_segments)
        return void
    }

    // Automatic segment count
    if radius <= draw_list_data(draw_list).arc_fast_radius_cutoff {
        a_is_reverse :: a_max < a_min

        /*
         * Calculate number of segments per circle.
         * First we calculate the step count as usual, then match to the precomputed directions.
         * This will give us the spacing between the samples (step), and how many segments to use in total for a full
         * circle.
         */
        auto_seg_count :: draw_list_calc_circle_auto_segment_count(draw_list, radius)
        arc_step : i32
        arc_step_count : i32
        calc_corner_arc_step_and_count(auto_seg_count, &arc_step, &arc_step_count)
        arc_seg_count :: arc_step_count * 4 // Seg count for full circle.

        /*
         * We are going to use precomputed values for mid samples.
         * Determine first and last sample in lookup table that belong to the arc.
         * In the first step we use the coarser segment count, and after rounding, convert back to the precomputed array
         * index.
         */
        a_min_sample_f :: cast[f32](arc_seg_count) * a_min / (IM_PI * 2.0)
        a_max_sample_f :: cast[f32](arc_seg_count) * a_max / (IM_PI * 2.0)

        a_min_sample :: (if a_is_reverse {
            cast[i32](im_floor(a_min_sample_f))
        }
        else {
            cast[i32](intrinsics.ceil(a_min_sample_f))
        })
            * arc_step
        a_max_sample :: (if a_is_reverse {
            cast[i32](intrinsics.ceil(a_max_sample_f))
        }
        else {
            cast[i32](im_floor(a_max_sample_f))
        })
            * arc_step
        a_mid_samples :: if a_is_reverse {
            max(a_min_sample - a_max_sample, 0)
        }
        else {
            max(a_max_sample - a_min_sample, 0)
        }

        a_min_segment_angle :: cast[f32](a_min_sample) * IM_PI * 2.0 / cast[f32](IM_DRAWLIST_ARCFAST_SAMPLE_MAX)
        a_max_segment_angle :: cast[f32](a_max_sample) * IM_PI * 2.0 / cast[f32](IM_DRAWLIST_ARCFAST_SAMPLE_MAX)
        a_emit_start :: abs(a_min_segment_angle - a_min) >= 1e-5
        a_emit_end :: abs(a_max - a_max_segment_angle) >= 1e-5

        array_reserve(
            &draw_list.path,
            draw_list.path.count
                + cast[usize](a_mid_samples + 1 + (if a_emit_start { 1 } else { 0 }) + (if a_emit_end { 1 } else { 0 }))
        )
        if a_emit_start {
            array_add(&draw_list.path, f32.[center.x + math.cos(a_min) * radius, center.y + math.sin(a_min) * radius])
        }
        if a_mid_samples > 0 {
            draw_list_path_arc_to_fast_ex(draw_list, center, radius, a_min_sample, a_max_sample, arc_step)
        }
        if a_emit_end {
            array_add(&draw_list.path, f32.[center.x + math.cos(a_max) * radius, center.y + math.sin(a_max) * radius])
        }
    }
    else {
        arc_length :: abs(a_max - a_min)
        circle_segment_count :: draw_list_calc_circle_auto_segment_count(draw_list, radius)
        arc_segment_count :: max(
            cast[i32](intrinsics.ceil(cast[f32](circle_segment_count) * arc_length / (IM_PI * 2.0))),
            1
        )
        draw_list_path_arc_to_n(draw_list, center, radius, a_min, a_max, arc_segment_count)
    }
}

/**
 * PathEllipticalArcTo: an arc of an ellipse into the path, a point at both ends.
 *
 * @param radius Its radii along its own x and y.
 * @param rot How it's turned, in radians.
 * @param a_min Where it starts, in radians, before turning.
 * @param a_max Where it ends.
 * @param num_segments 0 for the larger radius's own count.
 */
draw_list_path_elliptical_arc_to :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : ImVec2,
    rot : f32,
    a_min : f32,
    a_max : f32,
    num_segments : i32 = 0
) {
    num_segments := num_segments
    if num_segments <= 0 {
        // A bit pessimistic, maybe there's a better computation to do here.
        num_segments = draw_list_calc_circle_auto_segment_count(draw_list, max(radius.x, radius.y))
    }

    array_reserve(&draw_list.path, draw_list.path.count + cast[usize](num_segments + 1))

    cos_rot :: math.cos(rot)
    sin_rot :: math.sin(rot)
    for i in 0..=num_segments {
        a :: a_min + (cast[f32](i) / cast[f32](num_segments)) * (a_max - a_min)
        point := f32.[math.cos(a) * radius.x, math.sin(a) * radius.y]
        rel :: f32.[(point.x * cos_rot) - (point.y * sin_rot), (point.x * sin_rot) + (point.y * cos_rot)]
        point.x = rel.x + center.x
        point.y = rel.y + center.y
        array_add(&draw_list.path, point)
    }
}

/** ImBezierCubicCalc: the point a fraction t along a cubic Bezier curve. */
im_bezier_cubic_calc :: fn(p1 : ImVec2, p2 : ImVec2, p3 : ImVec2, p4 : ImVec2, t : f32) -> ImVec2 {
    u :: 1.0 - t
    w1 :: u * u * u
    w2 :: 3 * u * u * t
    w3 :: 3 * u * t * t
    w4 :: t * t * t
    return f32.[w1 * p1.x + w2 * p2.x + w3 * p3.x + w4 * p4.x, w1 * p1.y + w2 * p2.y + w3 * p3.y + w4 * p4.y]
}

/** ImBezierQuadraticCalc: the point a fraction t along a quadratic Bezier curve. */
im_bezier_quadratic_calc :: fn(p1 : ImVec2, p2 : ImVec2, p3 : ImVec2, t : f32) -> ImVec2 {
    u :: 1.0 - t
    w1 :: u * u
    w2 :: 2 * u * t
    w3 :: t * t
    return f32.[w1 * p1.x + w2 * p2.x + w3 * p3.x, w1 * p1.y + w2 * p2.y + w3 * p3.y]
}

// Closely mimics ImBezierCubicClosestPointCasteljau() in imgui.cpp
/** PathBezierCubicCurveToCasteljau: a cubic Bezier into a path, split until flat within the error. */
path_bezier_cubic_curve_to_casteljau :: fn(
    path : ptr[mut ImVec2[..]],
    x1 : f32,
    y1 : f32,
    x2 : f32,
    y2 : f32,
    x3 : f32,
    y3 : f32,
    x4 : f32,
    y4 : f32,
    max_error_sqr : f32,
    level : i32
) {
    dx :: x4 - x1
    dy :: y4 - y1
    d2 := (x2 - x4) * dy - (y2 - y4) * dx
    d3 := (x3 - x4) * dy - (y3 - y4) * dx
    d2 = if d2 >= 0 { d2 } else { -d2 }
    d3 = if d3 >= 0 { d3 } else { -d3 }
    if (d2 + d3) * (d2 + d3) < max_error_sqr * (dx * dx + dy * dy) {
        array_add(path, f32.[x4, y4])
    }
    else if level < 10 {
        x12 :: (x1 + x2) * 0.5
        y12 :: (y1 + y2) * 0.5
        x23 :: (x2 + x3) * 0.5
        y23 :: (y2 + y3) * 0.5
        x34 :: (x3 + x4) * 0.5
        y34 :: (y3 + y4) * 0.5
        x123 :: (x12 + x23) * 0.5
        y123 :: (y12 + y23) * 0.5
        x234 :: (x23 + x34) * 0.5
        y234 :: (y23 + y34) * 0.5
        x1234 :: (x123 + x234) * 0.5
        y1234 :: (y123 + y234) * 0.5
        path_bezier_cubic_curve_to_casteljau(path, x1, y1, x12, y12, x123, y123, x1234, y1234, max_error_sqr, level + 1)
        path_bezier_cubic_curve_to_casteljau(path, x1234, y1234, x234, y234, x34, y34, x4, y4, max_error_sqr, level + 1)
    }
}

/** PathBezierQuadraticCurveToCasteljau: a quadratic Bezier into a path, split until flat within the error. */
path_bezier_quadratic_curve_to_casteljau :: fn(
    path : ptr[mut ImVec2[..]],
    x1 : f32,
    y1 : f32,
    x2 : f32,
    y2 : f32,
    x3 : f32,
    y3 : f32,
    max_error_sqr : f32,
    level : i32
) {
    dx :: x3 - x1
    dy :: y3 - y1
    det :: (x2 - x3) * dy - (y2 - y3) * dx
    if det * det * 4.0 < max_error_sqr * (dx * dx + dy * dy) {
        array_add(path, f32.[x3, y3])
    }
    else if level < 10 {
        x12 :: (x1 + x2) * 0.5
        y12 :: (y1 + y2) * 0.5
        x23 :: (x2 + x3) * 0.5
        y23 :: (y2 + y3) * 0.5
        x123 :: (x12 + x23) * 0.5
        y123 :: (y12 + y23) * 0.5
        path_bezier_quadratic_curve_to_casteljau(path, x1, y1, x12, y12, x123, y123, max_error_sqr, level + 1)
        path_bezier_quadratic_curve_to_casteljau(path, x123, y123, x23, y23, x3, y3, max_error_sqr, level + 1)
    }
}

/**
 * PathBezierCubicCurveTo: a cubic Bezier into the path, from its last point; there has to be one.
 *
 * @param num_segments 0 to split it as finely as the shared data's curve_tessellation_max_error asks.
 */
draw_list_path_bezier_cubic_curve_to :: fn(
    draw_list : ptr[mut ImDrawList],
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    num_segments : i32 = 0
) {
    p1 :: runtime.peek(draw_list.path)
    if num_segments == 0 {
        data :: draw_list_data(draw_list)
        assert(data.curve_tessellation_max_error > 0.0, "a curve tessellation error more than 0")
        max_error_sqr :: (data.curve_tessellation_max_error * draw_list.fringe_scale)
            * (data.curve_tessellation_max_error * draw_list.fringe_scale)
        // Auto-tessellated
        path_bezier_cubic_curve_to_casteljau(
            &draw_list.path,
            p1.x,
            p1.y,
            p2.x,
            p2.y,
            p3.x,
            p3.y,
            p4.x,
            p4.y,
            max_error_sqr,
            0
        )
    }
    else {
        t_step :: 1.0 / cast[f32](num_segments)
        for i_step in 1..=num_segments {
            array_add(&draw_list.path, im_bezier_cubic_calc(p1, p2, p3, p4, t_step * cast[f32](i_step)))
        }
    }
}

/**
 * PathBezierQuadraticCurveTo: a quadratic Bezier into the path, from its last point; there has to be one.
 *
 * @param num_segments 0 to split it as finely as the shared data's curve_tessellation_max_error asks.
 */
draw_list_path_bezier_quadratic_curve_to :: fn(
    draw_list : ptr[mut ImDrawList],
    p2 : ImVec2,
    p3 : ImVec2,
    num_segments : i32 = 0
) {
    p1 :: runtime.peek(draw_list.path)
    if num_segments == 0 {
        data :: draw_list_data(draw_list)
        assert(data.curve_tessellation_max_error > 0.0, "a curve tessellation error more than 0")
        max_error_sqr :: (data.curve_tessellation_max_error * draw_list.fringe_scale)
            * (data.curve_tessellation_max_error * draw_list.fringe_scale)
        // Auto-tessellated
        path_bezier_quadratic_curve_to_casteljau(&draw_list.path, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y, max_error_sqr, 0)
    }
    else {
        t_step :: 1.0 / cast[f32](num_segments)
        for i_step in 1..=num_segments {
            array_add(&draw_list.path, im_bezier_quadratic_calc(p1, p2, p3, t_step * cast[f32](i_step)))
        }
    }
}

/**
 * PathRect: a rectangle's outline into the path, clockwise, its corners rounded as flags say.
 *
 * @param rounding In pixels; kept within the rectangle.
 * @param flags ImDrawFlags_Round* for the corners to round; none means all.
 */
draw_list_path_rect :: fn(
    draw_list : ptr[mut ImDrawList],
    a : ImVec2,
    b : ImVec2,
    rounding : f32 = 0.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    rounding := rounding
    flags := flags
    has_rounding :: im_has_rounding(draw_list, rounding)
    if has_rounding {
        if (flags & ImDrawFlags_RoundMask_) == 0 {
            flags |= ImDrawFlags_RoundAll
        }

        rounding = constrain_rounding(rounding, b.x - a.x, b.y - a.y, flags)
    }
    if !has_rounding || (flags & ImDrawFlags_RoundMask_) == ImDrawFlags_RoundNone {
        draw_list_path_line_to(draw_list, a)
        draw_list_path_line_to(draw_list, f32.[b.x, a.y])
        draw_list_path_line_to(draw_list, b)
        draw_list_path_line_to(draw_list, f32.[a.x, b.y])
    }
    else {
        rounding_tl :: if (flags & ImDrawFlags_RoundTopLeft) != 0 { rounding } else { 0.0 }
        rounding_tr :: if (flags & ImDrawFlags_RoundTopRight) != 0 { rounding } else { 0.0 }
        rounding_br :: if (flags & ImDrawFlags_RoundBottomRight) != 0 { rounding } else { 0.0 }
        rounding_bl :: if (flags & ImDrawFlags_RoundBottomLeft) != 0 { rounding } else { 0.0 }
        draw_list_path_arc_to_fast(draw_list, f32.[a.x + rounding_tl, a.y + rounding_tl], rounding_tl, 6, 9)
        draw_list_path_arc_to_fast(draw_list, f32.[b.x - rounding_tr, a.y + rounding_tr], rounding_tr, 9, 12)
        draw_list_path_arc_to_fast(draw_list, f32.[b.x - rounding_br, b.y - rounding_br], rounding_br, 0, 3)
        draw_list_path_arc_to_fast(draw_list, f32.[a.x + rounding_bl, b.y - rounding_bl], rounding_bl, 3, 6)
    }
}

/**
 * The rounding a rectangle's corners can have: upstream's two ImMin() lines, kept to half a side where two rounded
 * corners share it, and less a pixel.
 */
constrain_rounding :: fn(rounding : f32, width : f32, height : f32, flags : ImDrawFlags) -> f32 {
    r := min(
        rounding,
        abs(width)
            * (if ((flags & ImDrawFlags_RoundTop) == ImDrawFlags_RoundTop)
                || ((flags & ImDrawFlags_RoundBottom) == ImDrawFlags_RoundBottom) {
                0.5
            }
            else {
                1.0
            })
            - 1.0
    )
    r = min(
        r,
        abs(height)
            * (if ((flags & ImDrawFlags_RoundLeft) == ImDrawFlags_RoundLeft)
                || ((flags & ImDrawFlags_RoundRight) == ImDrawFlags_RoundRight) {
                0.5
            }
            else {
                1.0
            })
            - 1.0
    )
    return r
}

/**
 * _AddLine: one segment, as its own quad, anti-aliased through the line texture.
 *
 * @param thickness In pixels; under one pixel, it's drawn one pixel wide and fainter.
 * @param flags A stroke position (the center by default) and caps; or'd with the list's.
 */
draw_list_add_line_internal :: fn(
    draw_list : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    col : u32,
    thickness : f32,
    flags : ImDrawFlags
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    col := col
    thickness := thickness
    screen_thickness := thickness * draw_list.inv_fringe_scale
    if screen_thickness < 1.0 {
        if screen_thickness < 1.0 / 255.0 {
            return void
        }
        col = im_alpha_multiply(col, screen_thickness)
        screen_thickness = 1.0
        thickness = draw_list.fringe_scale
    }

    flags := flags | draw_list.flags
    uv0 : ImVec2
    uv1 : ImVec2
    fringe : f32
    draw_list_select_line_texture(draw_list, screen_thickness, &uv0, &uv1, &fringe, flags)

    dir_x := p2.x - p1.x
    dir_y := p2.y - p1.y
    d2 :: dir_x * dir_x + dir_y * dir_y
    inv_len :: if d2 > 0.0 { im_rsqrt_precise(d2) } else { 0.0 }
    dir_x *= inv_len
    dir_y *= inv_len
    norm_x :: -dir_y
    norm_y :: dir_x

    col_trans :: col & ~IM_COL32_A_MASK

    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeCenter)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        flags = (flags | ImDrawFlags_JoinMiter) & ~ImDrawFlags_AALineEnds
    }

    thickness0 := (thickness + fringe) * 0.5 // Center (or legacy)
    if stroke_pos == ImDrawFlags_StrokeOutside {
        thickness0 = thickness + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        thickness0 = draw_list_calculate_center_biased_offset(draw_list, thickness) + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeInside {
        thickness0 = fringe * 0.5
    }
    thickness1 :: (thickness + fringe) - thickness0

    // The points using uv2 are placed on the path, calculate the position from stroke offsets.
    ratio :: thickness0 / (thickness0 + thickness1)
    uv2 :: f32.[uv0.x + (uv1.x - uv0.x) * ratio, uv0.y]
    _ = uv2

    // Used for end caps, does not use "fringe" since end cap AA is not using the texture.
    half_aa :: draw_list.fringe_scale * 0.5
    use_aa_ends :: (flags & (ImDrawFlags_AALines | ImDrawFlags_AALineEnds))
        == (ImDrawFlags_AALines | ImDrawFlags_AALineEnds)

    if !use_aa_ends {
        draw_list_prim_reserve(draw_list, 2 * 3, 4)
    }
    else {
        draw_list_prim_reserve(draw_list, 6 * 3, 8)
    }

    base_idx := draw_list.vtx_current_idx

    p1_x := p1.x
    p1_y := p1.y
    p2_x := p2.x
    p2_y := p2.y
    if (flags & ImDrawFlags_CapSquare) != 0 {
        half_thickness :: thickness * 0.5
        p1_x -= dir_x * half_thickness
        p1_y -= dir_y * half_thickness
        p2_x += dir_x * half_thickness
        p2_y += dir_y * half_thickness
    }

    // Start cap
    if !use_aa_ends {
        base_idx = draw_list.vtx_current_idx
        im_append_vtx(draw_list, p1_x - norm_x * thickness0, p1_y - norm_y * thickness0, uv0, col)
        im_append_vtx(draw_list, p1_x + norm_x * thickness1, p1_y + norm_y * thickness1, uv1, col)
        im_append_vtx(draw_list, p2_x - norm_x * thickness0, p2_y - norm_y * thickness0, uv0, col)
        im_append_vtx(draw_list, p2_x + norm_x * thickness1, p2_y + norm_y * thickness1, uv1, col)

        // Connect
        im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
        im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
    }
    else {
        // Start
        pa_x := p1_x - dir_x * half_aa
        pa_y := p1_y - dir_y * half_aa
        pb_x := p1_x + dir_x * half_aa
        pb_y := p1_y + dir_y * half_aa

        base_idx = draw_list.vtx_current_idx
        im_append_vtx(draw_list, pa_x - norm_x * thickness0, pa_y - norm_y * thickness0, uv0, col_trans)
        im_append_vtx(draw_list, pa_x + norm_x * thickness1, pa_y + norm_y * thickness1, uv1, col_trans)

        next_base_idx := draw_list.vtx_current_idx
        im_append_vtx(draw_list, pb_x - norm_x * thickness0, pb_y - norm_y * thickness0, uv0, col)
        im_append_vtx(draw_list, pb_x + norm_x * thickness1, pb_y + norm_y * thickness1, uv1, col)

        // AA cap
        im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
        im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
        base_idx = next_base_idx

        // End
        pa_x = p2_x - dir_x * half_aa
        pa_y = p2_y - dir_y * half_aa
        pb_x = p2_x + dir_x * half_aa
        pb_y = p2_y + dir_y * half_aa

        next_base_idx = draw_list.vtx_current_idx
        im_append_vtx(draw_list, pa_x - norm_x * thickness0, pa_y - norm_y * thickness0, uv0, col)
        im_append_vtx(draw_list, pa_x + norm_x * thickness1, pa_y + norm_y * thickness1, uv1, col)
        im_append_vtx(draw_list, pb_x - norm_x * thickness0, pb_y - norm_y * thickness0, uv0, col_trans)
        im_append_vtx(draw_list, pb_x + norm_x * thickness1, pb_y + norm_y * thickness1, uv1, col_trans)

        // Connect
        im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
        im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
        base_idx = next_base_idx

        // AA cap
        im_append_tri(draw_list, base_idx + 0, base_idx + 2, base_idx + 3)
        im_append_tri(draw_list, base_idx + 0, base_idx + 3, base_idx + 1)
    }
}

/**
 * AddLine: a line between two points.
 *
 * @param thickness In pixels.
 * @param flags A stroke position (the center by default) and caps; or'd with the list's.
 */
draw_list_add_line :: fn(
    draw_list : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    col : u32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    flags :: flags | draw_list.flags
    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeCenter)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        draw_list_add_line_internal(
            draw_list,
            f32.[p1.x + 0.5, p1.y + 0.5],
            f32.[p2.x + 0.5, p2.y + 0.5],
            col,
            thickness,
            flags
        )
        return void
    }

    draw_list_add_line_internal(draw_list, p1, p2, col, thickness, flags)
}

/*
 * AddLineH(10, 20, 5, col, 1.0f) == AddLine( {10,5.5}, {20,5.5}, col, 1.0f)
 *                                == AddLine( {10,5}, {20,5}, col, 1.0f, ImDrawFlags_StrokeLegacy); // or before 1.93.0
 * Thickness extend inside/bottom by default. Faster than equivalent AddLine() call.
 */
/** AddLineH: a horizontal line from min_x to max_x at y, inside (below) it by default. */
draw_list_add_line_h :: fn(
    draw_list : ptr[mut ImDrawList],
    min_x : f32,
    max_x : f32,
    y : f32,
    col : u32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    col := col
    thickness := thickness
    flags := flags | draw_list.flags
    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        draw_list_add_line_internal(
            draw_list,
            f32.[min_x + 0.5, y + 0.5],
            f32.[max_x + 0.5, y + 0.5],
            col,
            thickness,
            flags
        )
        return void
    }

    top_y := y // Inside
    if stroke_pos == ImDrawFlags_StrokeCenter {
        top_y -= thickness * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        top_y -= draw_list_calculate_center_biased_offset(draw_list, thickness)
    }
    else if stroke_pos == ImDrawFlags_StrokeOutside {
        top_y -= thickness
    }

    is_truncated :: im_is_truncated4(min_x, max_x, top_y, thickness)
    if draw_list.fringe_scale_is_integer && is_truncated && (flags & ImDrawFlags_CapSquare) == 0 {
        if thickness < draw_list.fringe_scale {
            if thickness < (1.0 / 255.0) * draw_list.fringe_scale {
                return void
            }
            col = im_alpha_multiply(col, thickness * draw_list.inv_fringe_scale)
            thickness = draw_list.fringe_scale
        }

        // For pixel aligned case, use simple rectangle.
        draw_list_prim_reserve(draw_list, 6, 4)
        draw_list_prim_rect(draw_list, f32.[min_x, top_y], f32.[max_x, top_y + thickness], col)
    }
    else {
        // Replace stroke pos with the already calculated one, as AddPolyline() default is different.
        flags = (flags & ~ImDrawFlags_StrokeMask_) | stroke_pos

        // For generic case use line, since it needs less triangles than AA rectangle.
        draw_list_add_line_internal(draw_list, f32.[min_x, y], f32.[max_x, y], col, thickness, flags)
    }
}

/*
 * AddLineV(5, 10, 20, col, 1.0f) == AddLine( {5.5,10}, {5.5,20}, col, 1.0f)
 *                                == AddLine( {5,10}, {5,20}, col, 1.0f, ImDrawFlags_StrokeLegacy); // or before 1.93.0
 * Thickness extend inside/right by default. Faster than equivalent AddLine() call.
 */
/** AddLineV: a vertical line from min_y to max_y at x, inside (right of) it by default. */
draw_list_add_line_v :: fn(
    draw_list : ptr[mut ImDrawList],
    x : f32,
    min_y : f32,
    max_y : f32,
    col : u32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    col := col
    thickness := thickness
    flags := flags | draw_list.flags
    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        draw_list_add_line_internal(
            draw_list,
            f32.[x + 0.5, min_y + 0.5],
            f32.[x + 0.5, max_y + 0.5],
            col,
            thickness,
            flags
        )
        return void
    }

    left_x := x // Inside
    if stroke_pos == ImDrawFlags_StrokeCenter {
        left_x -= thickness * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        left_x -= draw_list_calculate_center_biased_offset(draw_list, thickness)
    }
    else if stroke_pos == ImDrawFlags_StrokeOutside {
        left_x -= thickness
    }

    is_truncated :: im_is_truncated4(left_x, min_y, max_y, thickness)
    if draw_list.fringe_scale_is_integer && is_truncated && (flags & ImDrawFlags_CapSquare) == 0 {
        if thickness < draw_list.fringe_scale {
            if thickness < (1.0 / 255.0) * draw_list.fringe_scale {
                return void
            }
            col = im_alpha_multiply(col, thickness * draw_list.inv_fringe_scale)
            thickness = draw_list.fringe_scale
        }

        // For pixel aligned case, use simple rectangle.
        draw_list_prim_reserve(draw_list, 6, 4)
        draw_list_prim_rect(draw_list, f32.[left_x, min_y], f32.[left_x + thickness, max_y], col)
    }
    else {
        // Replace stroke pos with the already calculated one, as AddPolyline() default is different.
        flags = (flags & ~ImDrawFlags_StrokeMask_) | stroke_pos

        /*
         * For generic case use line, since it needs less triangles than AA rectangle.
         * Drawing for bottom to top, so that the inside stroke pos expands to right.
         */
        draw_list_add_line_internal(draw_list, f32.[x, max_y], f32.[x, min_y], col, thickness, flags)
    }
}

/**
 * _AddRectBaked: a pixel aligned rectangle's border with round corners from the atlas's baked corner textures.
 *
 * @param r The corners' size, in pixels.
 * @param t The border's thickness, in pixels.
 * @param tex_uvs The baked corner's UV rectangle.
 * @param flags ImDrawFlags_Round* for the corners to round.
 */
draw_list_add_rect_baked :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    r : f32,
    t : f32,
    tex_uvs : ImVec4,
    flags : ImDrawFlags
) {
    uv_tl :: f32.[tex_uvs.x, tex_uvs.y]
    uv_tr :: f32.[tex_uvs.z, tex_uvs.y]
    uv_br :: f32.[tex_uvs.z, tex_uvs.w]
    uv_bl :: f32.[tex_uvs.x, tex_uvs.w]

    idx_allocated :: 8 * 2 * 3
    vtx_allocated :: 8 * 4
    draw_list_prim_reserve(draw_list, idx_allocated, vtx_allocated)
    start_vtx_ptr :: draw_list.vtx_write_ptr
    start_idx_ptr :: draw_list.idx_write_ptr

    if (flags & ImDrawFlags_RoundTopLeft) != 0 {
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        im_append_vtx(draw_list, p_min.x, p_min.y, uv_tl, col)
        im_append_vtx(draw_list, p_min.x + r, p_min.y, uv_tr, col)
        im_append_vtx(draw_list, p_min.x + r, p_min.y + r, uv_br, col)
        im_append_vtx(draw_list, p_min.x, p_min.y + r, uv_bl, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }

    if (flags & ImDrawFlags_RoundTopRight) != 0 {
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        im_append_vtx(draw_list, p_max.x - r, p_min.y, uv_tr, col)
        im_append_vtx(draw_list, p_max.x, p_min.y, uv_tl, col)
        im_append_vtx(draw_list, p_max.x, p_min.y + r, uv_bl, col)
        im_append_vtx(draw_list, p_max.x - r, p_min.y + r, uv_br, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }

    if (flags & ImDrawFlags_RoundBottomRight) != 0 {
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        im_append_vtx(draw_list, p_max.x - r, p_max.y - r, uv_br, col)
        im_append_vtx(draw_list, p_max.x, p_max.y - r, uv_bl, col)
        im_append_vtx(draw_list, p_max.x, p_max.y, uv_tl, col)
        im_append_vtx(draw_list, p_max.x - r, p_max.y, uv_tr, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }

    if (flags & ImDrawFlags_RoundBottomLeft) != 0 {
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        im_append_vtx(draw_list, p_min.x, p_max.y - r, uv_bl, col)
        im_append_vtx(draw_list, p_min.x + r, p_max.y - r, uv_br, col)
        im_append_vtx(draw_list, p_min.x + r, p_max.y, uv_tr, col)
        im_append_vtx(draw_list, p_min.x, p_max.y, uv_tl, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }

    r_tl :: if (flags & ImDrawFlags_RoundTopLeft) != 0 { r } else { 0.0 }
    r_tr :: if (flags & ImDrawFlags_RoundTopRight) != 0 { r } else { 0.0 }
    r_br :: if (flags & ImDrawFlags_RoundBottomRight) != 0 { r } else { 0.0 }
    r_bl :: if (flags & ImDrawFlags_RoundBottomLeft) != 0 { r } else { 0.0 }
    opaque_uv :: draw_list_data(draw_list).tex_uv_white_pixel

    {
        // Top
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        x0 :: p_min.x + r_tl
        x1 :: p_max.x - r_tr
        im_append_vtx(draw_list, x0, p_min.y, opaque_uv, col)
        im_append_vtx(draw_list, x1, p_min.y, opaque_uv, col)
        im_append_vtx(draw_list, x1, p_min.y + t, opaque_uv, col)
        im_append_vtx(draw_list, x0, p_min.y + t, opaque_uv, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }
    {
        // Left
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        y0 :: p_min.y + max(r_tl, t)
        y1 :: p_max.y - max(r_bl, t)
        im_append_vtx(draw_list, p_min.x, y0, opaque_uv, col)
        im_append_vtx(draw_list, p_min.x + t, y0, opaque_uv, col)
        im_append_vtx(draw_list, p_min.x + t, y1, opaque_uv, col)
        im_append_vtx(draw_list, p_min.x, y1, opaque_uv, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }
    {
        // Right
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        y0 :: p_min.y + max(r_tr, t)
        y1 :: p_max.y - max(r_br, t)
        im_append_vtx(draw_list, p_max.x - t, y0, opaque_uv, col)
        im_append_vtx(draw_list, p_max.x, y0, opaque_uv, col)
        im_append_vtx(draw_list, p_max.x, y1, opaque_uv, col)
        im_append_vtx(draw_list, p_max.x - t, y1, opaque_uv, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }
    {
        // Bottom
        idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
        x0 :: p_min.x + r_bl
        x1 :: p_max.x - r_br
        im_append_vtx(draw_list, x0, p_max.y - t, opaque_uv, col)
        im_append_vtx(draw_list, x1, p_max.y - t, opaque_uv, col)
        im_append_vtx(draw_list, x1, p_max.y, opaque_uv, col)
        im_append_vtx(draw_list, x0, p_max.y, opaque_uv, col)
        im_append_tri(draw_list, idx + 0, idx + 1, idx + 2)
        im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)
    }

    idx_used :: cast[i32](draw_list.idx_write_ptr - start_idx_ptr)
    vtx_used :: cast[i32](draw_list.vtx_write_ptr - start_vtx_ptr)
    if idx_used < idx_allocated || vtx_used < vtx_allocated {
        draw_list_prim_unreserve(draw_list, idx_allocated - idx_used, vtx_allocated - vtx_used)
    }
}

/*
 * Draws rounded rectangle where thickness > rounding. If rendered using the regular polyline, the stroke will fold and
 * leave artifacts on the corners if rendered with transparency.
 * The stroke is positioned inside the rectangle.
 */
/**
 * _AddRectTinyRounding: a rectangle's border, inside it, whose rounding is about its thickness or less.
 *
 * @param rounding In pixels.
 * @param thickness In pixels; under one pixel, it's drawn one pixel wide and fainter.
 * @param flags ImDrawFlags_Round* for the corners to round; or'd with the list's.
 */
draw_list_add_rect_tiny_rounding :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    rounding : f32,
    thickness : f32,
    flags : ImDrawFlags
) {
    col := col
    rounding := rounding
    thickness := thickness
    screen_thickness := thickness * draw_list.inv_fringe_scale
    if screen_thickness < 1.0 {
        if screen_thickness < 1.0 / 255.0 {
            return void
        }
        col = im_alpha_multiply(col, screen_thickness)
        screen_thickness = 1.0
        thickness = draw_list.fringe_scale
    }

    flags :: flags | draw_list.flags
    outer_uv : ImVec2
    inner_uv : ImVec2
    fringe : f32
    draw_list_select_line_texture(draw_list, screen_thickness, &outer_uv, &inner_uv, &fringe, flags)

    auto_seg_count :: draw_list_calc_circle_auto_segment_count(draw_list, rounding)
    arc_step : i32
    arc_step_count : i32
    calc_corner_arc_step_and_count(auto_seg_count, &arc_step, &arc_step_count)
    arc_point_count :: arc_step_count + 1

    vtx_count :: (2 + arc_point_count) * 4 + 3
    idx_count :: (4 + arc_point_count - 1) * 4 * 3

    draw_list_prim_reserve(draw_list, idx_count, vtx_count)
    start_vtx_ptr :: draw_list.vtx_write_ptr
    start_idx_ptr :: draw_list.idx_write_ptr

    corner_offset :: ImVec2.[f32.[1, 1], f32.[-1, 1], f32.[-1, -1], f32.[1, -1]]
    corner_flags :: ImDrawFlags.[
        ImDrawFlags_RoundTopLeft,
        ImDrawFlags_RoundTopRight,
        ImDrawFlags_RoundBottomRight,
        ImDrawFlags_RoundBottomLeft
    ]
    half_fringe :: fringe * 0.5
    corner_pos :: ImVec2.[
        f32.[p_min.x - half_fringe, p_min.y - half_fringe],
        f32.[p_max.x + half_fringe, p_min.y - half_fringe],
        f32.[p_max.x + half_fringe, p_max.y + half_fringe],
        f32.[p_min.x - half_fringe, p_max.y + half_fringe]
    ]
    thickness += fringe
    rounding += half_fringe

    /*
     * The function might get called with rounding slightly bigger than thickness, which is ok, but we should keep the
     * stem inside the shape.
     */
    stem_offset :: min(rounding, thickness)
    ratio :: stem_offset / thickness
    stem_uv :: f32.[outer_uv.x + (inner_uv.x - outer_uv.x) * ratio, outer_uv.y]

    // Previous vertices, copied from the last vertices.
    base_idx := draw_list.vtx_current_idx
    im_append_vtx(draw_list, 0, 0, inner_uv, col)
    im_append_vtx(draw_list, 0, 0, stem_uv, col)
    im_append_vtx(draw_list, 0, 0, outer_uv, col)

    data :: draw_list_data(draw_list)
    for corner in 0..<4 {
        outer_x :: corner_pos[corner].x
        outer_y :: corner_pos[corner].y
        stem_x :: outer_x + corner_offset[corner].x * stem_offset
        stem_y :: outer_y + corner_offset[corner].y * stem_offset
        inner_x :: outer_x + corner_offset[corner].x * thickness
        inner_y :: outer_y + corner_offset[corner].y * thickness
        is_rounded :: (flags & corner_flags[corner]) != 0

        arc_idx :: draw_list.vtx_current_idx
        if is_rounded {
            center_x :: outer_x + corner_offset[corner].x * rounding
            center_y :: outer_y + corner_offset[corner].y * rounding
            a := (IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4) * cast[i32](corner)
            for i in 0..<arc_point_count {
                s :: arc_fast_vtx(data, a)
                im_append_vtx(draw_list, center_x - s.x * rounding, center_y - s.y * rounding, outer_uv, col)
                a = (a + arc_step) % IM_DRAWLIST_ARCFAST_TABLE_SIZE
            }
        }
        else {
            im_append_vtx(draw_list, outer_x, outer_y, outer_uv, col)
        }

        // Upstream works around an MSVC x64 /O2 bug (#9651) here by computing stem_idx; the port needs no workaround
        stem_idx :: draw_list.vtx_current_idx
        im_append_vtx(draw_list, stem_x, stem_y, stem_uv, col)
        inner_idx :: draw_list.vtx_current_idx
        im_append_vtx(draw_list, inner_x, inner_y, inner_uv, col)

        // Arc
        if is_rounded {
            for i in 0..<(arc_point_count - 1) {
                im_append_tri(draw_list, stem_idx, arc_idx + cast[u32](i), arc_idx + cast[u32](i) + 1)
            }
        }

        // Connect with previous
        im_append_tri(draw_list, base_idx + 0, arc_idx, stem_idx)
        im_append_tri(draw_list, base_idx + 0, stem_idx, base_idx + 1)
        im_append_tri(draw_list, base_idx + 1, stem_idx, inner_idx)
        im_append_tri(draw_list, base_idx + 1, inner_idx, base_idx + 2)

        base_idx = stem_idx - 1
    }

    // Close
    source :: cast[usize](draw_list.cmd_header.vtx_offset) + cast[usize](base_idx)
    vtx : mut ImDrawVert[] = draw_list.vtx_buffer
    // Bounds: all of them were written above, which the checks can't follow
    for k in 0..<cast[usize](3) {
        if start_vtx_ptr + k < vtx.count && source + k < vtx.count {
            vtx[start_vtx_ptr + k] = vtx[source + k]
        }
    }

    idx_used :: cast[i32](draw_list.idx_write_ptr - start_idx_ptr)
    vtx_used :: cast[i32](draw_list.vtx_write_ptr - start_vtx_ptr)
    if idx_used < idx_count || vtx_used < vtx_count {
        draw_list_prim_unreserve(draw_list, idx_count - idx_used, vtx_count - vtx_used)
    }
}

// p_min = upper-left, p_max = lower-right
/**
 * AddRect: a rectangle's border, inside its edges by default.
 *
 * @param p_min Its upper-left corner, in pixels.
 * @param p_max Its lower-right corner.
 * @param rounding The corners' radius, in pixels; kept within the rectangle.
 * @param thickness The border's, in pixels.
 * @param flags ImDrawFlags_Round* for the corners to round (none means all), and a stroke position; or'd with the
 *     list's. Legacy hard-coded corner values are a user error.
 */
draw_list_add_rect :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    rounding : f32 = 0.0,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    /*
     * If this assert triggers on legacy code:
     * - 1.92.8 (2025/05): swapped the order of the last two parameters: flags, thickness --> thickness, flags. This
     *   should normally be caught by compile-time type-checking.
     * - 1.92.8 (2025/05): changed value of ImDrawList_Closed which was previously guaranteed to be == 1. Hardcoded use
     *   of 1 or true should be replaced.
     * - 1.82.0 (2021/03): changed ImDrawCornerFlags to ImDrawFlags_RoundXXX values.
     *   If you used hard-coded 1 to 15 or ~0 in flags to configure corner rounding use the new flags!
     *   - Hard coded support for ~0 == ImDrawFlags_RoundAll.
     *   - Hard coded support for values 0x01 to 0x0F (matching 15 out of 16 old flags combinations) --> see
     *     FixRectCornerFlags() in <1.90 code.
     *   - Hard coded 0x00 with 'float rounding > 0.0f' --> replace with ImDrawFlags_RoundNone or use 'float rounding =
     *     0.0f'.
     *   See "API BREAKING CHANGES" section for 1.82, 1.90 and 1.92.8.
     */
    if (flags & ImDrawFlags_InvalidMask_) != 0 {
        // Or misuse of legacy hard-coded ImDrawCornerFlags values
        draw_list_error(draw_list, "Incorrect parameter. Did you swap 'thickness' and 'flags'?")
        return void
    }

    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    flags := flags | draw_list.flags
    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        if (flags & ImDrawFlags_AALines) != 0 {
            draw_list_path_rect(
                draw_list,
                f32.[p_min.x + 0.50, p_min.y + 0.50],
                f32.[p_max.x - 0.50, p_max.y - 0.50],
                rounding,
                flags
            )
        }
        else {
            // Better looking lower-right corner and rounded non-AA shapes.
            draw_list_path_rect(
                draw_list,
                f32.[p_min.x + 0.50, p_min.y + 0.50],
                f32.[p_max.x - 0.49, p_max.y - 0.49],
                rounding,
                flags
            )
        }
        draw_list_path_stroke(
            draw_list,
            col,
            thickness,
            ImDrawFlags_Closed | ImDrawFlags_JoinMiter | ImDrawFlags_StrokeCenter | (flags & ~ImDrawFlags_StrokeMask_)
        )
        return void
    }

    has_rounding :: im_has_rounding(draw_list, rounding)

    // Calculate the outer boundary of the rectangle based on the stroke position.
    outer_min := p_min
    outer_max := p_max
    outer_rounding := rounding

    offset := cast[f32](0.0) // Inside
    if stroke_pos == ImDrawFlags_StrokeCenter {
        offset = thickness * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        offset = draw_list_calculate_center_biased_offset(draw_list, thickness)
    }
    else if stroke_pos == ImDrawFlags_StrokeOutside {
        offset = thickness
    }
    outer_min.x -= offset
    outer_min.y -= offset
    outer_max.x += offset
    outer_max.y += offset
    outer_rounding += if has_rounding { offset } else { 0.0 }

    width :: outer_max.x - outer_min.x
    height :: outer_max.y - outer_min.y
    half_min_dim :: min(width, height) * 0.5
    if half_min_dim <= thickness {
        // Rectangle has collapsed into filled rectangle.
        draw_list_add_rect_filled(draw_list, outer_min, outer_max, col, outer_rounding, flags)
        return void
    }

    if (flags & ImDrawFlags_RoundMask_) == 0 {
        flags |= ImDrawFlags_RoundAll
    }
    if has_rounding {
        // Constrain rounding to rect dimensions
        outer_rounding = constrain_rounding(outer_rounding, width, height, flags)
    }

    is_truncated :: im_is_truncated4(outer_min.x, outer_min.y, outer_max.x, outer_max.y)
        && im_is_truncated4(outer_rounding, thickness, 0.0, 0.0)
    if draw_list.fringe_scale_is_integer && is_truncated {
        s_rounding :: cast[i32](outer_rounding * draw_list.inv_fringe_scale)
        s_thickness :: cast[i32](thickness * draw_list.inv_fringe_scale)
        if s_thickness <= 0 {
            return void
        }

        if s_rounding <= 0 || (flags & ImDrawFlags_RoundMask_) == ImDrawFlags_RoundNone {
            // Pixel aligned non-rounded rect.
            opaque_uv :: draw_list_data(draw_list).tex_uv_white_pixel
            t :: cast[f32](s_thickness) * draw_list.fringe_scale

            draw_list_prim_reserve(draw_list, 8 * 3, 8)
            idx :: cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
            im_append_vtx(draw_list, outer_min.x, outer_min.y, opaque_uv, col)
            im_append_vtx(draw_list, outer_min.x + t, outer_min.y + t, opaque_uv, col)
            im_append_vtx(draw_list, outer_max.x, outer_min.y, opaque_uv, col)
            im_append_vtx(draw_list, outer_max.x - t, outer_min.y + t, opaque_uv, col)
            im_append_vtx(draw_list, outer_max.x, outer_max.y, opaque_uv, col)
            im_append_vtx(draw_list, outer_max.x - t, outer_max.y - t, opaque_uv, col)
            im_append_vtx(draw_list, outer_min.x, outer_max.y, opaque_uv, col)
            im_append_vtx(draw_list, outer_min.x + t, outer_max.y - t, opaque_uv, col)

            im_append_tri(draw_list, idx + 0, idx + 3, idx + 1)
            im_append_tri(draw_list, idx + 0, idx + 2, idx + 3)

            im_append_tri(draw_list, idx + 2, idx + 5, idx + 3)
            im_append_tri(draw_list, idx + 2, idx + 4, idx + 5)

            im_append_tri(draw_list, idx + 4, idx + 7, idx + 5)
            im_append_tri(draw_list, idx + 4, idx + 6, idx + 7)

            im_append_tri(draw_list, idx + 6, idx + 1, idx + 7)
            im_append_tri(draw_list, idx + 6, idx + 0, idx + 1)

            return void
        }
        // Textured corners are baked with AA, do not use them if no-AA is requested.
        allow_tex_corners :: (flags
            & (ImDrawFlags_AALines | ImDrawFlags_UseTexForRoundCorners | ImDrawFlags_AllowTexForRoundCorners_))
            == (ImDrawFlags_AALines | ImDrawFlags_UseTexForRoundCorners | ImDrawFlags_AllowTexForRoundCorners_)
        if allow_tex_corners
            && s_thickness < IM_DRAWLIST_TEX_CORNERS_THICKNESS_MAX
            && s_rounding <= IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX {
            // Pixel aligned rect with round corners rendered using baked textures.
            size :: max(s_rounding, s_thickness) // This is matching the baking calculations.
            idx :: (s_thickness * IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX) + s_rounding - 1
            draw_list_add_rect_baked(
                draw_list,
                outer_min,
                outer_max,
                col,
                cast[f32](size) * draw_list.fringe_scale,
                thickness,
                tex_uv_corner(draw_list, idx),
                flags
            )
            return void
        }
    }

    if !has_rounding || (flags & ImDrawFlags_RoundMask_) == ImDrawFlags_RoundNone {
        points :: ImVec2.[outer_min, f32.[outer_max.x, outer_min.y], outer_max, f32.[outer_min.x, outer_max.y]]
        draw_list_add_polyline_internal(
            draw_list,
            points,
            col,
            thickness,
            ImDrawFlags_Closed | ImDrawFlags_JoinMiter | ImDrawFlags_StrokeInside,
            half_min_dim
        )
        array_reset(&draw_list.path)
    }
    else {
        // Switch to specialized rendering a bit early to avoid overdraw visible in transparent shapes.
        if thickness + (0.75 * draw_list.fringe_scale) > outer_rounding {
            /*
             * Special case rendering to avoid rendering artifacts at the corners.
             * If rendered using the regular polyline, the stroke will fold and leave artifacts on the corners if
             * rendered with transparency.
             */
            draw_list_add_rect_tiny_rounding(draw_list, outer_min, outer_max, col, outer_rounding, thickness, flags)
            return void
        }
        rounding_tl :: if (flags & ImDrawFlags_RoundTopLeft) != 0 { outer_rounding } else { 0.0 }
        rounding_tr :: if (flags & ImDrawFlags_RoundTopRight) != 0 { outer_rounding } else { 0.0 }
        rounding_br :: if (flags & ImDrawFlags_RoundBottomRight) != 0 { outer_rounding } else { 0.0 }
        rounding_bl :: if (flags & ImDrawFlags_RoundBottomLeft) != 0 { outer_rounding } else { 0.0 }
        draw_list_path_arc_to_fast(
            draw_list,
            f32.[outer_min.x + rounding_tl, outer_min.y + rounding_tl],
            rounding_tl,
            6,
            9
        )
        draw_list_path_arc_to_fast(
            draw_list,
            f32.[outer_max.x - rounding_tr, outer_min.y + rounding_tr],
            rounding_tr,
            9,
            12
        )
        draw_list_path_arc_to_fast(
            draw_list,
            f32.[outer_max.x - rounding_br, outer_max.y - rounding_br],
            rounding_br,
            0,
            3
        )
        draw_list_path_arc_to_fast(
            draw_list,
            f32.[outer_min.x + rounding_bl, outer_max.y - rounding_bl],
            rounding_bl,
            3,
            6
        )

        draw_list_add_polyline_internal(
            draw_list,
            draw_list.path,
            col,
            thickness,
            ImDrawFlags_Closed | ImDrawFlags_JoinMiter | ImDrawFlags_StrokeInside | (flags & ~ImDrawFlags_StrokeMask_),
            half_min_dim
        )
        array_reset(&draw_list.path)
    }
}

/** A baked corner's UVs from the shared data's tex_uv_corners, which the atlas has to have baked. */
tex_uv_corner :: fn(draw_list : ptr[ImDrawList], idx : i32) -> ImVec4 {
    tex_uv_corners :: draw_list_data(draw_list).tex_uv_corners
        or_else compute[ptr[ImVec4[DRAWLIST_TEX_CORNERS_COUNT]]] {
            assert(false, "ImDrawFlags_UseTexForRoundCorners without the atlas's baked corners")
            intrinsics.trap()
        }
    // Bounds: the caller's checks keep it in range, which isn't followed through the arithmetic
    if idx < 0 || cast[usize](idx) >= DRAWLIST_TEX_CORNERS_COUNT {
        assert(false, "a baked corner")
        return f32.[0, 0, 0, 0]
    }
    return tex_uv_corners[cast[usize](idx)]
}

/**
 * _AddRectFilledBaked: a pixel aligned filled rectangle with round corners from the atlas's baked corner textures,
 * as a 9-slice.
 *
 * @param r The corners' size, in pixels.
 * @param tex_uvs The baked corner's UV rectangle.
 * @param flags ImDrawFlags_Round* for the corners to round.
 */
draw_list_add_rect_filled_baked :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    r : f32,
    tex_uvs : ImVec4,
    flags : ImDrawFlags
) {
    // 9-slice with corner mirroring
    uv_tl :: f32.[tex_uvs.x, tex_uvs.y]
    uv_tr :: f32.[tex_uvs.z, tex_uvs.y]
    uv_br :: f32.[tex_uvs.z, tex_uvs.w]
    uv_bl :: f32.[tex_uvs.x, tex_uvs.w]

    draw_list_prim_reserve(draw_list, 9 * 2 * 3, 4 * 4)

    r_tl :: if (flags & ImDrawFlags_RoundTopLeft) != 0 { r } else { 0.0 }
    r_tr :: if (flags & ImDrawFlags_RoundTopRight) != 0 { r } else { 0.0 }
    r_br :: if (flags & ImDrawFlags_RoundBottomRight) != 0 { r } else { 0.0 }
    r_bl :: if (flags & ImDrawFlags_RoundBottomLeft) != 0 { r } else { 0.0 }

    idx := cast[u32](cast[ImDrawIdx](draw_list.vtx_current_idx))
    im_append_vtx(draw_list, p_min.x, p_min.y, uv_tl, col)
    im_append_vtx(draw_list, p_min.x + r_tl, p_min.y, uv_tr, col)
    im_append_vtx(draw_list, p_max.x - r_tr, p_min.y, uv_tr, col)
    im_append_vtx(draw_list, p_max.x, p_min.y, uv_tl, col)

    im_append_vtx(draw_list, p_min.x, p_min.y + r_tl, uv_bl, col)
    im_append_vtx(draw_list, p_min.x + r_tl, p_min.y + r_tl, uv_br, col)
    im_append_vtx(draw_list, p_max.x - r_tr, p_min.y + r_tr, uv_br, col)
    im_append_vtx(draw_list, p_max.x, p_min.y + r_tr, uv_bl, col)

    im_append_vtx(draw_list, p_min.x, p_max.y - r_bl, uv_bl, col)
    im_append_vtx(draw_list, p_min.x + r_bl, p_max.y - r_bl, uv_br, col)
    im_append_vtx(draw_list, p_max.x - r_br, p_max.y - r_br, uv_br, col)
    im_append_vtx(draw_list, p_max.x, p_max.y - r_br, uv_bl, col)

    im_append_vtx(draw_list, p_min.x, p_max.y, uv_tl, col)
    im_append_vtx(draw_list, p_min.x + r_bl, p_max.y, uv_tr, col)
    im_append_vtx(draw_list, p_max.x - r_br, p_max.y, uv_tr, col)
    im_append_vtx(draw_list, p_max.x, p_max.y, uv_tl, col)

    for i in 0..<3 {
        for j in 0..<3 {
            im_append_tri(draw_list, idx + 4, idx + 0, idx + 1)
            im_append_tri(draw_list, idx + 4, idx + 1, idx + 5)
            idx += 1
        }
        idx += 1
    }
}

/**
 * AddRectFilled: a filled rectangle, its corners rounded as flags say.
 *
 * @param p_min Its upper-left corner, in pixels.
 * @param p_max Its lower-right corner.
 * @param rounding The corners' radius, in pixels; kept within the rectangle.
 * @param flags ImDrawFlags_Round* for the corners to round, none meaning all; or'd with the list's.
 */
draw_list_add_rect_filled :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    rounding : f32 = 0.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    col := col
    rounding := rounding
    width := p_max.x - p_min.x
    height := p_max.y - p_min.y
    min_dim :: min(width, height)
    flags := flags | draw_list.flags

    if (flags & ImDrawFlags_StrokeMask_) == ImDrawFlags_StrokeLegacy && rounding < 0.5 {
        draw_list_prim_reserve(draw_list, 6, 4)
        draw_list_prim_rect(draw_list, p_min, p_max, col)
        return void
    }

    // The rect is smaller than pixel in one dimension.
    if min_dim < draw_list.fringe_scale {
        if min_dim < (1.0 / 255.0) * draw_list.fringe_scale {
            return void
        }
        if width < draw_list.fringe_scale {
            col = im_alpha_multiply(col, width * draw_list.inv_fringe_scale)
            width = draw_list.fringe_scale
        }
        if height < draw_list.fringe_scale {
            col = im_alpha_multiply(col, height * draw_list.inv_fringe_scale)
            height = draw_list.fringe_scale
        }
        points :: ImVec2.[
            p_min,
            f32.[p_min.x + width, p_min.y],
            f32.[p_min.x + width, p_min.y + height],
            f32.[p_min.x, p_min.y + height]
        ]
        draw_list_add_convex_poly_filled(draw_list, points, col, ImDrawFlags_JoinMiter)
        return void
    }

    /*
     * When rounding non-integer and under threshold, has_rounding may be false but still affect is_truncated. Likely
     * not worth catering for.
     */
    has_rounding :: (flags & ImDrawFlags_RoundMask_) != ImDrawFlags_RoundNone && im_has_rounding(draw_list, rounding)
    is_truncated :: im_is_truncated4(p_min.x, p_min.y, p_max.x, p_max.y) && im_is_truncated(rounding)

    if draw_list.fringe_scale_is_integer && is_truncated {
        // Fast path for the non-AA non-rounded rect.
        if !has_rounding {
            draw_list_prim_reserve(draw_list, 6, 4)
            draw_list_prim_rect(draw_list, p_min, p_max, col)
            return void
        }

        if (flags & ImDrawFlags_RoundMask_) == 0 {
            flags |= ImDrawFlags_RoundAll
        }

        rounding = constrain_rounding(rounding, width, height, flags)

        s_rounding :: cast[i32](rounding * draw_list.inv_fringe_scale)
        if s_rounding <= 0 {
            draw_list_prim_reserve(draw_list, 6, 4)
            draw_list_prim_rect(draw_list, p_min, p_max, col)
            return void
        }
        // Textured corners are baked with AA, do not use them if no-AA is requested.
        allow_tex_corners :: (flags
            & (ImDrawFlags_AAFill | ImDrawFlags_UseTexForRoundCorners | ImDrawFlags_AllowTexForRoundCorners_))
            == (ImDrawFlags_AAFill | ImDrawFlags_UseTexForRoundCorners | ImDrawFlags_AllowTexForRoundCorners_)
        if allow_tex_corners && s_rounding <= IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX {
            /*
             * This is matching the baking calculations. The rounding clamping above makes sure that there's enough
             * space for the extra pixel.
             */
            corner_size :: s_rounding + 1
            /*
             * Check that the baked corners do not overlap (this could be made more accurate if tested for x and y
             * separately).
             */
            if cast[f32](corner_size) * 2.0 * draw_list.fringe_scale < min_dim {
                idx :: (s_rounding - 1)
                draw_list_add_rect_filled_baked(
                    draw_list,
                    p_min,
                    p_max,
                    col,
                    cast[f32](corner_size) * draw_list.fringe_scale,
                    tex_uv_corner(draw_list, idx),
                    flags
                )
                return void
            }
        }
    }

    if !has_rounding {
        points :: ImVec2.[p_min, f32.[p_max.x, p_min.y], p_max, f32.[p_min.x, p_max.y]]
        draw_list_add_convex_poly_filled(draw_list, points, col, ImDrawFlags_JoinMiter)
    }
    else {
        draw_list_path_rect(draw_list, p_min, p_max, rounding, flags)
        draw_list_path_fill_convex(draw_list, col, ImDrawFlags_JoinMiter)
    }
}

/*
 * p_min = upper-left, p_max = lower-right
 * Note: this does not support anti-aliasing when provided non-integer vertices.
 */
/** AddRectFilledMultiColor: a filled rectangle, each corner's colour blended across it. */
draw_list_add_rect_filled_multi_color :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col_upr_left : u32,
    col_upr_right : u32,
    col_bot_right : u32,
    col_bot_left : u32
) {
    if ((col_upr_left | col_upr_right | col_bot_right | col_bot_left) & IM_COL32_A_MASK) == 0 {
        return void
    }

    uv :: draw_list_data(draw_list).tex_uv_white_pixel
    draw_list_prim_reserve(draw_list, 6, 4)
    draw_list_prim_write_idx(draw_list, cast[ImDrawIdx](draw_list.vtx_current_idx))
    draw_list_prim_write_idx(draw_list, cast[ImDrawIdx](draw_list.vtx_current_idx + 1))
    draw_list_prim_write_idx(draw_list, cast[ImDrawIdx](draw_list.vtx_current_idx + 2))
    draw_list_prim_write_idx(draw_list, cast[ImDrawIdx](draw_list.vtx_current_idx))
    draw_list_prim_write_idx(draw_list, cast[ImDrawIdx](draw_list.vtx_current_idx + 2))
    draw_list_prim_write_idx(draw_list, cast[ImDrawIdx](draw_list.vtx_current_idx + 3))
    draw_list_prim_write_vtx(draw_list, p_min, uv, col_upr_left)
    draw_list_prim_write_vtx(draw_list, f32.[p_max.x, p_min.y], uv, col_upr_right)
    draw_list_prim_write_vtx(draw_list, p_max, uv, col_bot_right)
    draw_list_prim_write_vtx(draw_list, f32.[p_min.x, p_max.y], uv, col_bot_left)
}

/**
 * AddQuad: a quad's outline, inside it by default.
 *
 * @param thickness In pixels.
 * @param flags A stroke position, joins and caps.
 */
draw_list_add_quad :: fn(
    draw_list : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    col : u32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    // flags |= Flags; // Not needed.
    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    flags :: (flags & ~ImDrawFlags_StrokeMask_) | stroke_pos // As AddPolyline() default is different

    points :: ImVec2.[p1, p2, p3, p4]
    draw_list_add_polyline_internal(draw_list, points, col, thickness, flags | ImDrawFlags_Closed, FLT_MAX)
}

/** AddQuadFilled: a convex quad, its corners clockwise, filled. */
draw_list_add_quad_filled :: fn(
    draw_list : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    col : u32
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    points :: ImVec2.[p1, p2, p3, p4]
    draw_list_add_convex_poly_filled(draw_list, points, col)
}

/**
 * AddTriangle: a triangle's outline, inside it by default.
 *
 * @param thickness In pixels.
 * @param flags A stroke position, joins and caps.
 */
draw_list_add_triangle :: fn(
    draw_list : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    col : u32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    // flags |= Flags; // Not needed.
    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    flags :: (flags & ~ImDrawFlags_StrokeMask_) | stroke_pos // As AddPolyline() default is different

    points :: ImVec2.[p1, p2, p3]
    draw_list_add_polyline_internal(draw_list, points, col, thickness, flags | ImDrawFlags_Closed, FLT_MAX)
}

/** AddTriangleFilled: a triangle, its corners clockwise, filled. */
draw_list_add_triangle_filled :: fn(draw_list : ptr[mut ImDrawList], p1 : ImVec2, p2 : ImVec2, p3 : ImVec2, col : u32) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    points :: ImVec2.[p1, p2, p3]
    draw_list_add_convex_poly_filled(draw_list, points, col)
}

/**
 * ApproxApothem: within 0.001%, the distance from a regular polygon's center to its edges, cos(pi / n), its corners 1
 * from the center.
 *
 * @param num_segments Its sides; at least 3.
 */
approx_apothem :: fn(num_segments : i32) -> f32 {
    /*
     * Calculates approximation (within 0.001%) distance from the center of the circumscribed circle to the edge of the
     * polygon, cos(pi / n)
     */
    u :: 1.0 / cast[f32](num_segments)
    return ((4.058712 * u * u) - 4.934802) * u * u + 1.0
}

/**
 * AddCircle: a circle's outline, inside it by default.
 *
 * @param radius In pixels.
 * @param num_segments 0 for the radius's own count; otherwise clamped from 3 to IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX.
 * @param thickness In pixels.
 * @param flags A stroke position; or'd with the list's.
 */
draw_list_add_circle :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    col : u32,
    num_segments : i32 = 0,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    radius := radius
    num_segments := num_segments
    flags :: flags | draw_list.flags
    stroke_pos := get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        radius -= 0.5
        stroke_pos = ImDrawFlags_StrokeCenter
    }
    radius = max(cast[f32](0.01), radius)

    outer_radius := radius
    if stroke_pos == ImDrawFlags_StrokeCenter {
        outer_radius = radius + thickness * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        outer_radius = radius + draw_list_calculate_center_biased_offset(draw_list, thickness)
    }
    else if stroke_pos == ImDrawFlags_StrokeInside {
        outer_radius = radius
    }
    else if stroke_pos == ImDrawFlags_StrokeOutside {
        outer_radius = radius + thickness
    }

    if outer_radius <= thickness {
        // The circle has collapsed into a filled circle.
        draw_list_add_circle_filled(draw_list, center, outer_radius, col, num_segments)
        return void
    }

    if num_segments <= 0 && outer_radius <= draw_list_data(draw_list).arc_fast_radius_cutoff {
        /*
         * Use arc with automatic segment count
         * Use outer_radius for segment count to be consistent with rounded rect.
         */
        a_step :: IM_DRAWLIST_ARCFAST_SAMPLE_MAX / draw_list_calc_circle_auto_segment_count(draw_list, outer_radius)
        draw_list_path_arc_to_fast_ex(draw_list, center, radius, 0, IM_DRAWLIST_ARCFAST_SAMPLE_MAX, a_step)
        _ = runtime.pop(&draw_list.path)
    }
    else {
        // Explicit segment count or above fast arc cutoff (still clamp to avoid drawing insanely tessellated shapes)
        if num_segments <= 0 {
            num_segments = draw_list_calc_circle_auto_segment_count(draw_list, outer_radius)
        }
        num_segments = clamp(num_segments, 3, IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX)

        // Because we are filling a closed shape we remove 1 from the count of segments/points
        a_max :: (IM_PI * 2.0) * (cast[f32](num_segments) - 1.0) / cast[f32](num_segments)
        draw_list_path_arc_to(draw_list, center, radius, 0.0, a_max, num_segments - 1)
    }

    if draw_list.path.count >= 3 {
        /*
         * Calculate distance to the edge of the polygon describing the circle.
         * This will be used by draw_list_add_polyline_internal() to clamp the inner stroke expansion, to avoid creating
         * rendering artifacts.
         */
        unit_apothem :: approx_apothem(cast[i32](draw_list.path.count))
        edge_dist :: radius * unit_apothem
        draw_list_add_polyline_internal(
            draw_list,
            draw_list.path,
            col,
            thickness,
            ImDrawFlags_Closed | ImDrawFlags_JoinMiter | stroke_pos,
            edge_dist
        )
    }
    array_reset(&draw_list.path)
}

/**
 * AddCircleFilled: a filled circle.
 *
 * @param radius In pixels; under half a pixel's diagonal, drawn that size and fainter.
 * @param num_segments 0 for the radius's own count; otherwise clamped from 3 to IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX.
 */
draw_list_add_circle_filled :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    col : u32,
    num_segments : i32 = 0
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    col := col
    radius := radius
    num_segments := num_segments

    // Minimum radius, before the edge-AA will overlap.
    min_radius :: draw_list.fringe_scale * 1.41421356 * 0.5
    if radius < min_radius {
        if radius < (1.0 / 255.0) * min_radius {
            return void
        }
        col = im_alpha_multiply(col, radius / min_radius)
        radius = min_radius
    }

    if num_segments <= 0 && radius <= draw_list_data(draw_list).arc_fast_radius_cutoff {
        // Use arc with automatic segment count
        draw_list_path_arc_to_fast_ex(draw_list, center, radius, 0, IM_DRAWLIST_ARCFAST_SAMPLE_MAX, 0)
        _ = runtime.pop(&draw_list.path)
    }
    else {
        // Explicit segment count or above cutoff (still clamp to avoid drawing insanely tessellated shapes)
        if num_segments <= 0 {
            num_segments = draw_list_calc_circle_auto_segment_count(draw_list, radius)
        }
        num_segments = clamp(num_segments, 3, IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX)

        // Because we are filling a closed shape we remove 1 from the count of segments/points
        a_max :: (IM_PI * 2.0) * (cast[f32](num_segments) - 1.0) / cast[f32](num_segments)
        draw_list_path_arc_to(draw_list, center, radius, 0.0, a_max, num_segments - 1)
    }

    draw_list_path_fill_convex(draw_list, col, ImDrawFlags_JoinMiter)
}

// Guaranteed to honor 'num_segments'
/**
 * AddNgon: a regular polygon's outline, inside it by default, a corner east of its center.
 *
 * @param radius To its corners, in pixels.
 * @param num_segments Its sides; 2 or fewer draw nothing.
 * @param thickness In pixels.
 * @param flags A stroke position; or'd with the list's.
 */
draw_list_add_ngon :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    col : u32,
    num_segments : i32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 || num_segments <= 2 {
        return void
    }

    radius := radius
    flags :: flags | draw_list.flags
    stroke_pos := get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        radius -= 0.5
        stroke_pos = ImDrawFlags_StrokeCenter
    }
    radius = max(cast[f32](0.01), radius)

    /*
     * Calculate distance to the edge of the polygon describing the circle.
     * This will be used by draw_list_add_polyline_internal() to clamp the inner stroke expansion, to avoid creating
     * rendering artifacts.
     */
    unit_apothem :: approx_apothem(num_segments)
    edge_dist :: radius * unit_apothem

    // Check overestimate first before testing details.
    if radius < thickness * 2.0 {
        outer_radius := radius
        if stroke_pos == ImDrawFlags_StrokeCenter {
            outer_radius = radius + thickness * 0.5
        }
        else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
            outer_radius = radius + draw_list_calculate_center_biased_offset(draw_list, thickness)
        }
        else if stroke_pos == ImDrawFlags_StrokeInside {
            outer_radius = radius
        }
        else if stroke_pos == ImDrawFlags_StrokeOutside {
            outer_radius = radius + thickness
        }
        if outer_radius * unit_apothem <= thickness {
            // The polygon has collapsed into a filled polygon.
            draw_list_add_ngon_filled(draw_list, center, outer_radius, col, num_segments)
            return void
        }
    }

    // Because we are filling a closed shape we remove 1 from the count of segments/points
    a_max :: (IM_PI * 2.0) * (cast[f32](num_segments) - 1.0) / cast[f32](num_segments)
    draw_list_path_arc_to(draw_list, center, radius, 0.0, a_max, num_segments - 1)
    draw_list_add_polyline_internal(
        draw_list,
        draw_list.path,
        col,
        thickness,
        ImDrawFlags_Closed | ImDrawFlags_JoinMiter | stroke_pos,
        edge_dist
    )
    array_reset(&draw_list.path)
}

// Guaranteed to honor 'num_segments'
/**
 * AddNgonFilled: a filled regular polygon, a corner east of its center.
 *
 * @param radius To its corners, in pixels; under half a pixel, drawn that size and fainter.
 * @param num_segments Its sides; 2 or fewer draw nothing.
 */
draw_list_add_ngon_filled :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    col : u32,
    num_segments : i32
) {
    if (col & IM_COL32_A_MASK) == 0 || num_segments <= 2 {
        return void
    }

    col := col
    radius := radius
    diameter :: radius * 2.0
    if diameter < draw_list.fringe_scale {
        if diameter < (1.0 / 255.0) * draw_list.fringe_scale {
            return void
        }
        col = im_alpha_multiply(col, diameter * draw_list.inv_fringe_scale)
        radius = draw_list.fringe_scale * 0.5
    }

    // Because we are filling a closed shape we remove 1 from the count of segments/points
    a_max :: (IM_PI * 2.0) * (cast[f32](num_segments) - 1.0) / cast[f32](num_segments)
    draw_list_path_arc_to(draw_list, center, radius, 0.0, a_max, num_segments - 1)
    draw_list_path_fill_convex(draw_list, col, ImDrawFlags_JoinMiter)
}

// Ellipse
/**
 * AddEllipse: an ellipse's outline, inside it by default.
 *
 * @param radius Its radii along its own x and y, in pixels.
 * @param rot How it's turned, in radians.
 * @param num_segments 0 for the larger radius's own count.
 * @param thickness In pixels.
 * @param flags A stroke position.
 */
draw_list_add_ellipse :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : ImVec2,
    col : u32,
    rot : f32 = 0.0,
    num_segments : i32 = 0,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    stroke_pos := get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        stroke_pos = ImDrawFlags_StrokeCenter
    }

    rad := radius
    rad.x = max(cast[f32](0.01), rad.x)
    rad.y = max(cast[f32](0.01), rad.y)

    num_segments := num_segments
    if num_segments <= 0 {
        // A bit pessimistic, maybe there's a better computation to do here.
        num_segments = draw_list_calc_circle_auto_segment_count(draw_list, max(rad.x, rad.y))
    }

    array_reserve(&draw_list.path, draw_list.path.count + cast[usize](num_segments + 1))

    // Because we are filling a closed shape we remove 1 from the count of segments/points
    a_max :: IM_PI * 2.0 * (cast[f32](num_segments) - 1.0) / cast[f32](num_segments)
    draw_list_path_elliptical_arc_to(draw_list, center, rad, rot, 0.0, a_max, num_segments - 1)

    // Prevent the inside part of the stroke to be expanded too much to prevent some rendering artifacts.
    max_inner_offset :: min(rad.x, rad.y)
    draw_list_add_polyline_internal(
        draw_list,
        draw_list.path,
        col,
        thickness,
        ImDrawFlags_Closed | ImDrawFlags_JoinMiter | stroke_pos,
        max_inner_offset
    )
    array_reset(&draw_list.path)
}

/**
 * AddEllipseFilled: a filled ellipse.
 *
 * @param radius Its radii along its own x and y, in pixels.
 * @param rot How it's turned, in radians.
 * @param num_segments 0 for the larger radius's own count.
 */
draw_list_add_ellipse_filled :: fn(
    draw_list : ptr[mut ImDrawList],
    center : ImVec2,
    radius : ImVec2,
    col : u32,
    rot : f32 = 0.0,
    num_segments : i32 = 0
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    col := col
    rad := radius
    diameter_x :: rad.x * 2.0
    diameter_y :: rad.y * 2.0
    min_dim :: min(diameter_x, diameter_y)

    // The ellipse is smaller than pixel in one dimension.
    if min_dim < draw_list.fringe_scale {
        if min_dim < (1.0 / 255.0) * draw_list.fringe_scale {
            return void
        }
        if diameter_x < draw_list.fringe_scale {
            col = im_alpha_multiply(col, diameter_x * draw_list.inv_fringe_scale)
            rad.x = draw_list.fringe_scale * 0.5
        }
        if diameter_y < draw_list.fringe_scale {
            col = im_alpha_multiply(col, diameter_y * draw_list.inv_fringe_scale)
            rad.y = draw_list.fringe_scale * 0.5
        }
    }

    num_segments := num_segments
    if num_segments <= 0 {
        // A bit pessimistic, maybe there's a better computation to do here.
        num_segments = draw_list_calc_circle_auto_segment_count(draw_list, max(radius.x, radius.y))
    }

    // Because we are filling a closed shape we remove 1 from the count of segments/points
    a_max :: IM_PI * 2.0 * (cast[f32](num_segments) - 1.0) / cast[f32](num_segments)
    // radius, not the widened rad, as upstream has it
    draw_list_path_elliptical_arc_to(draw_list, center, radius, rot, 0.0, a_max, num_segments - 1)
    draw_list_path_fill_convex(draw_list, col)
}

// Cubic Bezier takes 4 controls points
/**
 * AddBezierCubic: a cubic Bezier curve (4 control points), stroked.
 *
 * @param thickness In pixels.
 * @param num_segments 0 to tessellate as the shared data's curve_tessellation_max_error asks.
 * @param flags A stroke position, joins and caps.
 */
draw_list_add_bezier_cubic :: fn(
    draw_list : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    col : u32,
    thickness : f32,
    num_segments : i32 = 0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    draw_list_path_line_to(draw_list, p1)
    draw_list_path_bezier_cubic_curve_to(draw_list, p2, p3, p4, num_segments)
    draw_list_path_stroke(draw_list, col, thickness, flags)
}

// Quadratic Bezier takes 3 controls points
/**
 * AddBezierQuadratic: a quadratic Bezier curve (3 control points), stroked.
 *
 * @param thickness In pixels.
 * @param num_segments 0 to tessellate as the shared data's curve_tessellation_max_error asks.
 * @param flags A stroke position, joins and caps.
 */
draw_list_add_bezier_quadratic :: fn(
    draw_list : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    col : u32,
    thickness : f32,
    num_segments : i32 = 0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    draw_list_path_line_to(draw_list, p1)
    draw_list_path_bezier_quadratic_curve_to(draw_list, p2, p3, num_segments)
    draw_list_path_stroke(draw_list, col, thickness, flags)
}

/**
 * AddText: text in a font at a size, its top left at a point, clipped to the list's clip rectangle.
 *
 * @param font_in The font; null for the shared data's.
 * @param font_size_in In pixels; 0 for the shared data's.
 * @param text UTF-8.
 * @param wrap_width In pixels; 0 doesn't wrap.
 * @param cpu_fine_clip_rect x1, y1, x2, y2: glyphs across it are cut on the CPU; null for none.
 */
draw_list_add_text_font :: fn(
    draw_list : ptr[mut ImDrawList],
    font_in : ptr[mut ImFont]?,
    font_size_in : f32,
    pos : ImVec2,
    col : u32,
    text : string,
    wrap_width : f32 = 0.0,
    cpu_fine_clip_rect : ptr[ImVec4]? = null
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    // Accept null ranges
    if text.count == 0 || im_text_byte_at(text, 0) == 0 {
        return void
    }
    // No need to strlen() here: font_render_text() will do it and may early out.

    // Pull default font/size from the shared ImDrawListSharedData instance
    data :: draw_list_data(draw_list)
    font :: font_in or_else data.font or_else compute[ptr[mut ImFont]] {
                assert(false, "ImDrawList::AddText: no font given, and none in the shared data")
                intrinsics.trap()
            }
    font_size :: if font_size_in == 0.0 { data.font_size } else { font_size_in }

    clip_rect := draw_list.cmd_header.clip_rect
    match cpu_fine_clip_rect {
        case Some(fine) => {
            clip_rect.x = max(clip_rect.x, fine.x)
            clip_rect.y = max(clip_rect.y, fine.y)
            clip_rect.z = min(clip_rect.z, fine.z)
            clip_rect.w = min(clip_rect.w, fine.w)
        }
        case None => {}
    }
    flags :: if cpu_fine_clip_rect is_some { ImDrawTextFlags_CpuFineClip } else { ImDrawTextFlags_None }
    font_render_text(font, draw_list, font_size, pos, col, clip_rect, text, wrap_width, flags)
}

/**
 * AddText: text in the shared data's font and size, its top left at a point, clipped to the list's clip rectangle.
 *
 * @param text UTF-8.
 */
draw_list_add_text :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2, col : u32, text : string) {
    data :: draw_list_data(draw_list)
    draw_list_add_text_font(draw_list, data.font, data.font_size, pos, col, text)
}

/**
 * AddImage: a texture's rectangle of UVs drawn into a rectangle.
 *
 * @param tex_ref The texture; pushed for the image when it isn't the current one.
 * @param uv_min The UV at p_min.
 * @param uv_max The UV at p_max.
 * @param col Multiplies the texture's colours.
 */
draw_list_add_image :: fn(
    draw_list : ptr[mut ImDrawList],
    tex_ref #escaping : ImTextureRef,
    p_min : ImVec2,
    p_max : ImVec2,
    uv_min : ImVec2 = f32.[0, 0],
    uv_max : ImVec2 = f32.[1, 1],
    col : u32 = IM_COL32_WHITE
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    push_texture_id :: tex_ref != draw_list.cmd_header.tex_ref
    if push_texture_id {
        draw_list_push_texture(draw_list, tex_ref)
    }

    draw_list_prim_reserve(draw_list, 6, 4)
    draw_list_prim_rect_uv(draw_list, p_min, p_max, uv_min, uv_max, col)

    if push_texture_id {
        draw_list_pop_texture(draw_list)
    }
}

/** AddImageQuad: a texture drawn into a quad, each corner its own UV. */
draw_list_add_image_quad :: fn(
    draw_list : ptr[mut ImDrawList],
    tex_ref #escaping : ImTextureRef,
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    uv1 : ImVec2 = f32.[0, 0],
    uv2 : ImVec2 = f32.[1, 0],
    uv3 : ImVec2 = f32.[1, 1],
    uv4 : ImVec2 = f32.[0, 1],
    col : u32 = IM_COL32_WHITE
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    push_texture_id :: tex_ref != draw_list.cmd_header.tex_ref
    if push_texture_id {
        draw_list_push_texture(draw_list, tex_ref)
    }

    draw_list_prim_reserve(draw_list, 6, 4)
    draw_list_prim_quad_uv(draw_list, p1, p2, p3, p4, uv1, uv2, uv3, uv4, col)

    if push_texture_id {
        draw_list_pop_texture(draw_list)
    }
}

/**
 * AddImageRounded: AddImage with rounded corners.
 *
 * @param rounding In pixels; under 0.5, a plain AddImage.
 * @param flags ImDrawFlags_Round* for the corners to round, none meaning all; legacy values 1 to 15 are a fault.
 */
draw_list_add_image_rounded :: fn(
    draw_list : ptr[mut ImDrawList],
    tex_ref #escaping : ImTextureRef,
    p_min : ImVec2,
    p_max : ImVec2,
    uv_min : ImVec2,
    uv_max : ImVec2,
    col : u32,
    rounding : f32,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    // If this assert triggers on legacy code: see comments in ImDrawList::PathRect().
    assert((flags & 0x0F) == 0, "Misuse of legacy hardcoded ImDrawCornerFlags values!")
    flags := flags
    if (flags & ImDrawFlags_RoundMask_) == 0 {
        flags |= ImDrawFlags_RoundAll
    }

    if rounding < 0.5 || (flags & ImDrawFlags_RoundMask_) == ImDrawFlags_RoundNone {
        draw_list_add_image(draw_list, tex_ref, p_min, p_max, uv_min, uv_max, col)
        return void
    }

    push_texture_id :: tex_ref != draw_list.cmd_header.tex_ref
    if push_texture_id {
        draw_list_push_texture(draw_list, tex_ref)
    }

    vert_start_idx :: cast[i32](draw_list.vtx_buffer.count)
    draw_list_path_rect(draw_list, p_min, p_max, rounding, flags)
    draw_list_path_fill_convex(draw_list, col, ImDrawFlags_JoinMiter)
    vert_end_idx :: cast[i32](draw_list.vtx_buffer.count)
    shade_verts_linear_uv(draw_list, vert_start_idx, vert_end_idx, p_min, p_max, uv_min, uv_max, true)

    if push_texture_id {
        draw_list_pop_texture(draw_list)
    }
}

/*
 * The port's own helpers for this section.
 */

/**
 * A draw list's shared data. Upstream reads _Data and trusts it's set, as it is for any list that draws; an optional
 * says so here, and drawing without it is a fault in the caller.
 */
draw_list_data :: fn(draw_list : ptr[ImDrawList]) -> ptr[mut ImDrawListSharedData] {
    return draw_list.data or_else compute[ptr[mut ImDrawListSharedData]] {
            assert(false, "ImDrawList: drawing without shared data")
            intrinsics.trap()
        }
}

/**
 * The last command, which shapes are added to.
 *
 * Upstream reads CmdBuffer.Data[CmdBuffer.Size - 1] and relies on there always being one; that's the list's
 * invariant, which the bounds checks can't see, so it's asserted.
 */
current_cmd :: fn(draw_list : ptr[mut ImDrawList]) -> ptr[mut ImDrawCmd] {
    count :: draw_list.cmd_buffer.count
    // Bounds: a draw list always has a command, which is the list's invariant, not something the checks can see
    assert(count > 0, "a draw list always has a command")
    return &draw_list.cmd_buffer[count - 1]
}

/**
 * IM_ASSERT_USER_ERROR's report, for the _RET form the draw list uses: ErrorLog() through the shared data's context,
 * then an assert if the context's error handling asks for one. The caller returns after it.
 *
 * Upstream's ErrorLog() reads GImGui; a draw list reaches its context through its shared data's context_ instead, as
 * upstream's ImDrawListSharedData::Context is there for. Without one, the error is logged and asserted, as upstream's
 * default handling is.
 */
draw_list_error :: fn(draw_list : ptr[ImDrawList], msg : string) {
    match draw_list_data(draw_list).context_ {
        case Some(ctx) => {
            if error_log(ctx, msg) {
                assert(false, msg)
            }
            return void
        }
        case None => {}
    }
    log_error(msg)
    assert(false, msg)
}

/**
 * ImVector::resize's growth: to a count, the capacity growing by half again when it has to, as _grow_capacity does.
 * array_resize alone grows to exactly what's asked, which would copy the whole buffer on every shape.
 */
grow_to :: fn[T](array : ptr[mut T[..]], count : usize) {
    capacity :: array.capacity
    if count > capacity {
        grown :: if capacity > 0 { capacity + capacity / 2 } else { 8 }
        array_reserve(array, max(grown, count))
    }
    array_resize(array, count)
}
