package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's sections ImDrawListSplitter and ImDrawData
 * : their functions.
 */

/** Whether all of these sections are ported, so the suite's tests that need them run. */
DRAW_DRAW_DATA_PORTED :: true

// [SECTION] ImDrawListSplitter

/*
 * FIXME: This may be a little confusing, trying to be a little too low-level/optimal instead of just doing vector
 * swap..
 */

/** ClearFreeMemory: give back every channel's memory, leaving one channel. */
draw_list_splitter_clear_free_memory :: fn(draw_list_splitter : ptr[mut ImDrawListSplitter]) {
    current :: draw_list_splitter.current
    for &channel, i in draw_list_splitter.channels {
        if cast[i32](i) == current {
            // Current channel is a copy of CmdBuffer/IdxBuffer, don't destruct again
            channel^ = ImDrawChannel.{}
        }
        array_free(&channel.cmd_buffer)
        array_free(&channel.idx_buffer)
    }
    draw_list_splitter.current = 0
    draw_list_splitter.count = 1
    array_free(&draw_list_splitter.channels)
}

/**
 * Split: draw into channels_count channels, the first current; nested splitting isn't supported.
 *
 * @param draw_list The list drawn into, which isn't changed until a channel is set.
 * @param channels_count How many, at least 1.
 */
draw_list_splitter_split :: fn(
    draw_list_splitter : ptr[mut ImDrawListSplitter],
    draw_list : ptr[mut ImDrawList],
    channels_count : i32
) {
    assert(
        draw_list_splitter.current == 0 && draw_list_splitter.count <= 1,
        "Nested channel splitting is not supported. Please use separate instances of ImDrawListSplitter."
    )
    old_channels_count :: cast[i32](draw_list_splitter.channels.count)
    if old_channels_count < channels_count {
        // Avoid over reserving since this is likely to stay stable
        array_reserve(&draw_list_splitter.channels, cast[usize](channels_count))
        array_resize(&draw_list_splitter.channels, cast[usize](channels_count))
    }
    draw_list_splitter.count = channels_count

    /*
     * Channels[] (24/32 bytes each) hold storage that we'll swap with draw_list.cmd_buffer/idx_buffer
     * The content of Channels[0] at this point doesn't matter. We clear it to make state tidy in a debugger but we
     * don't strictly need to.
     * When we switch to the next channel, we'll copy draw_list.cmd_buffer/idx_buffer into Channels[0] and then
     * Channels[1] into draw_list.cmd_buffer/idx_buffer
     */
    for &channel, i in draw_list_splitter.channels {
        if i == 0 {
            channel^ = ImDrawChannel.{}
        }
        else if cast[i32](i) < channels_count {
            if cast[i32](i) >= old_channels_count {
                channel^ = ImDrawChannel.{}
            }
            else {
                array_reset(&channel.cmd_buffer)
                array_reset(&channel.idx_buffer)
            }
        }
    }
}

/** Merge: put the channels back into the draw list in order, merging commands that draw alike; then one channel. */
draw_list_splitter_merge :: fn(draw_list_splitter : ptr[mut ImDrawListSplitter], draw_list : ptr[mut ImDrawList]) {
    /*
     * Note that we never use or rely on channels.count because it is merely a buffer that we never shrink back to 0 to
     * keep all sub-buffers ready for use.
     */
    if draw_list_splitter.count <= 1 {
        return void
    }

    draw_list_splitter_set_current_channel(draw_list_splitter, draw_list, 0)
    draw_list_pop_unused_draw_cmd(draw_list)

    // Calculate our final buffer sizes. Also fix the incorrect IdxOffset values in each command.
    new_cmd_buffer_count := cast[usize](0)
    new_idx_buffer_count := cast[usize](0)
    /*
     * Upstream keeps a pointer to the last command, in the draw list or a channel; the port keeps a copy of it and
     * where it lives (channel 0 being the draw list's own buffer), and writes changes back there.
     */
    last_cmd_channel : i32 = 0
    has_last_cmd := draw_list_splitter.count > 0 && draw_list.cmd_buffer.count > 0
    idx_offset := if has_last_cmd {
        last :: runtime.peek(draw_list.cmd_buffer)
        last.idx_offset + last.elem_count
    }
    else {
        cast[u32](0)
    }
    for i in 1..<draw_list_splitter.count {
        ch :: channel_of(draw_list_splitter, i)
        if ch.cmd_buffer.count > 0 {
            back :: runtime.peek(ch.cmd_buffer)
            if back.elem_count == 0 && back.user_callback == null {
                // Equivalent of PopUnusedDrawCmd()
                _ = runtime.pop(&ch.cmd_buffer)
            }
        }

        if ch.cmd_buffer.count > 0 && has_last_cmd {
            /*
             * Do not include im_draw_cmd_are_sequential_idx_offset() in the compare as we rebuild IdxOffset values
             * ourselves.
             * Manipulating IdxOffset (e.g. by reordering draw commands like done by
             * render_dimmed_background_behind_window()) is not supported within a splitter.
             */
            last_cmd :: splitter_last_cmd(draw_list_splitter, draw_list, last_cmd_channel)
            next_cmd :: &ch.cmd_buffer[0]
            if im_draw_cmd_header_compare(draw_cmd_header_of(last_cmd), draw_cmd_header_of(next_cmd)) == 0
                && last_cmd.user_callback == null
                && next_cmd.user_callback == null {
                // Merge previous channel last draw command with current channel first draw command if matching.
                last_cmd.elem_count += next_cmd.elem_count
                idx_offset += next_cmd.elem_count
                runtime.array_remove(&ch.cmd_buffer, 0) // FIXME-OPT: Improve for multiple merges.
            }
        }
        if ch.cmd_buffer.count > 0 {
            has_last_cmd = true
            last_cmd_channel = i
        }
        new_cmd_buffer_count += ch.cmd_buffer.count
        new_idx_buffer_count += ch.idx_buffer.count
        for &cmd in ch.cmd_buffer {
            cmd.idx_offset = idx_offset
            idx_offset += cmd.elem_count
        }
    }
    cmd_write := draw_list.cmd_buffer.count
    idx_write := draw_list.idx_buffer.count
    array_resize(&draw_list.cmd_buffer, draw_list.cmd_buffer.count + new_cmd_buffer_count)
    array_resize(&draw_list.idx_buffer, draw_list.idx_buffer.count + new_idx_buffer_count)

    // Write commands and indices in order (they are fairly small structures, we don't copy vertices only indices)
    for i in 1..<draw_list_splitter.count {
        ch :: channel_of(draw_list_splitter, i)
        for cmd in ch.cmd_buffer {
            // Bounds: the buffer was resized for every channel's commands, which the checks can't follow
            if cmd_write < draw_list.cmd_buffer.count {
                draw_list.cmd_buffer[cmd_write] = cmd
            }
            cmd_write += 1
        }
        for idx in ch.idx_buffer {
            // Bounds: as the commands
            if idx_write < draw_list.idx_buffer.count {
                draw_list.idx_buffer[idx_write] = idx
            }
            idx_write += 1
        }
    }
    draw_list.idx_write_ptr = idx_write

    // Ensure there's always a non-callback draw command trailing the command-buffer
    if draw_list.cmd_buffer.count == 0 || runtime.peek(draw_list.cmd_buffer).user_callback != null {
        draw_list_add_draw_cmd(draw_list)
    }

    // If current command is used with different settings we need to add a new command
    curr_cmd :: current_cmd(draw_list)
    if curr_cmd.elem_count == 0 {
        im_draw_cmd_header_copy(curr_cmd, draw_list.cmd_header) // Copy ClipRect, TexRef, VtxOffset
    }
    else if im_draw_cmd_header_compare(draw_cmd_header_of(curr_cmd), draw_list.cmd_header) != 0 {
        draw_list_add_draw_cmd(draw_list)
    }

    draw_list_splitter.count = 1
}

/**
 * The last command of a channel during Merge: channel 0's is the draw list's own, the channels' buffers swapped in.
 */
splitter_last_cmd :: fn(
    draw_list_splitter : ptr[mut ImDrawListSplitter],
    draw_list : ptr[mut ImDrawList],
    channel : i32
) -> ptr[mut ImDrawCmd] {
    if channel == 0 {
        return current_cmd(draw_list)
    }
    ch :: channel_of(draw_list_splitter, channel)
    count :: ch.cmd_buffer.count
    // Bounds: Merge only keeps a channel as the last that has commands
    assert(count > 0, "a channel with commands")
    return &ch.cmd_buffer[count - 1]
}

/**
 * SetCurrentChannel: draw into channel idx from now on.
 *
 * @param idx From 0 to below the split's count.
 */
draw_list_splitter_set_current_channel :: fn(
    draw_list_splitter : ptr[mut ImDrawListSplitter],
    draw_list : ptr[mut ImDrawList],
    idx : i32
) {
    assert(idx >= 0 && idx < draw_list_splitter.count, "a channel of the split")
    if draw_list_splitter.current == idx {
        return void
    }

    // Overwrite ImVector (12/16 bytes), four times. This is merely a silly optimization instead of doing .swap()
    current :: channel_of(draw_list_splitter, draw_list_splitter.current)
    current.cmd_buffer = draw_list.cmd_buffer
    current.idx_buffer = draw_list.idx_buffer
    draw_list_splitter.current = idx
    next :: channel_of(draw_list_splitter, idx)
    draw_list.cmd_buffer = next.cmd_buffer
    draw_list.idx_buffer = next.idx_buffer
    draw_list.idx_write_ptr = draw_list.idx_buffer.count

    // If current command is used with different settings we need to add a new command
    if draw_list.cmd_buffer.count == 0 {
        draw_list_add_draw_cmd(draw_list)
    }
    else {
        curr_cmd :: current_cmd(draw_list)
        if curr_cmd.elem_count == 0 {
            im_draw_cmd_header_copy(curr_cmd, draw_list.cmd_header) // Copy ClipRect, TexRef, VtxOffset
        }
        else if im_draw_cmd_header_compare(draw_cmd_header_of(curr_cmd), draw_list.cmd_header) != 0 {
            draw_list_add_draw_cmd(draw_list)
        }
    }
}

/** A channel of the splitter, by its number, which is one of the channels'. */
channel_of :: fn(draw_list_splitter : ptr[mut ImDrawListSplitter], idx : i32) -> ptr[mut ImDrawChannel] {
    // Bounds: Split() made the channels, which the checks can't follow
    if idx < 0 || cast[usize](idx) >= draw_list_splitter.channels.count {
        assert(false, "a channel of the splitter")
        intrinsics.trap()
    }
    return &draw_list_splitter.channels[cast[usize](idx)]
}

// [SECTION] ImDrawData

/** Clear: no lists, counts or display; the lists themselves are kept, as they aren't the draw data's. */
draw_data_clear :: fn(draw_data : ptr[mut ImDrawData]) {
    draw_data.valid = false
    draw_data.frame_count = 0
    draw_data.total_idx_count = 0
    draw_data.total_vtx_count = 0
    // The ImDrawList are NOT owned by ImDrawData but e.g. by ImGuiContext, so we don't clear them.
    array_reset(&draw_data.cmd_lists)
    draw_data.display_pos = f32.[0.0, 0.0]
    draw_data.display_size = f32.[0.0, 0.0]
    draw_data.framebuffer_scale = f32.[0.0, 0.0]
    draw_data.owner_viewport = null
    draw_data.textures = null
}

/*
 * Important: 'out_list' is generally going to be draw_data->CmdLists, but may be another temporary list
 * as long at it is expected that the result will be later merged into draw_data->CmdLists[].
 */
/**
 * AddDrawListToDrawDataEx: add a draw list to out_list, counting it into the draw data; an empty list isn't added.
 *
 * @param out_list draw_data's cmd_lists, or a list to be merged into it later.
 * @param draw_list The list; its commands' copied callback data is pointed at.
 */
add_draw_list_to_draw_data_ex :: fn(
    draw_data : ptr[mut ImDrawData],
    out_list : ptr[mut ptr[mut ImDrawList][..]],
    draw_list #escaping : ptr[mut ImDrawList]
) {
    if draw_list.cmd_buffer.count == 0 {
        return void
    }
    if draw_list.cmd_buffer.count == 1
        && draw_list.cmd_buffer[0].elem_count == 0
        && draw_list.cmd_buffer[0].user_callback == null {
        return void
    }

    /*
     * Draw list sanity check. Detect mismatch between draw_list_prim_reserve() calls and incrementing vtx_current_idx,
     * vtx_write_ptr etc. May trigger for you if you are using PrimXXX functions incorrectly.
     */
    assert(
        draw_list.vtx_buffer.count == 0 || draw_list.vtx_write_ptr == draw_list.vtx_buffer.count,
        "every reserved vertex written"
    )
    assert(
        draw_list.idx_buffer.count == 0 || draw_list.idx_write_ptr == draw_list.idx_buffer.count,
        "every reserved index written"
    )
    if (draw_list.flags & ImDrawFlags_UseVtxOffset) == 0 {
        assert(cast[usize](draw_list.vtx_current_idx) == draw_list.vtx_buffer.count, "every vertex counted")
    }

    /*
     * Check that draw_list doesn't use more vertices than indexable (default ImDrawIdx = unsigned short = 2 bytes = 64K
     * vertices per ImDrawList = per window)
     * If this assert triggers because you are drawing lots of stuff manually:
     * - First, make sure you are coarse clipping yourself and not trying to draw many things outside visible bounds.
     *   Be mindful that the lower-level ImDrawList API doesn't filter vertices. Use the Metrics/Debugger window to
     *   inspect draw list contents.
     * - If you want large meshes with more than 64K vertices, you can either:
     *   (A) Handle the ImDrawCmd::VtxOffset value in your renderer backend, and set 'io.BackendFlags |=
     *       ImGuiBackendFlags_RendererHasVtxOffset'.
     *       Most example backends already support this from 1.71. Pre-1.71 backends won't.
     *       Some graphics APIs such as GL ES 1/2 don't have a way to offset the starting vertex so it is not supported
     *       for them.
     *   (B) Or handle 32-bit indices in your renderer backend, and uncomment '#define ImDrawIdx unsigned int' line in
     *       imconfig.h.
     *       Most example backends already support this. For example, the OpenGL example code detects index size at
     *       compile-time:
     *         glDrawElements(GL_TRIANGLES, (GLsizei)pcmd->ElemCount, sizeof(ImDrawIdx) == 2 ? GL_UNSIGNED_SHORT :
     *         GL_UNSIGNED_INT, idx_buffer_offset);
     *       Your own engine or render API may use different parameters or function calls to specify index sizes.
     *       2- and 4-byte indices are generally supported by most graphics APIs.
     * - If for some reason neither of those solutions works for you, a workaround is to call BeginChild()/EndChild()
     *   before reaching the 64K limit to split your draw commands in multiple draw lists.
     */
    if size_of(ImDrawIdx) == 2 {
        assert(
            draw_list.vtx_current_idx < (1 << 16),
            "Too many vertices in ImDrawList using 16-bit indices. Read comment above"
        )
    }

    // Resolve callback data pointers
    if draw_list.callbacks_data_buf.count > 0 {
        for i in 0..<draw_list.cmd_buffer.count {
            cmd :: &draw_list.cmd_buffer[i]
            if cmd.user_callback != null && cmd.user_callback_data_offset != -1 && cmd.user_callback_data_size > 0 {
                offset :: cast[usize](cmd.user_callback_data_offset)
                // Bounds: AddCallback copied the data there, which the checks can't follow
                if offset < draw_list.callbacks_data_buf.count {
                    cmd.user_callback_data = cast[rawptr](&draw_list.callbacks_data_buf[offset])
                }
            }
        }
    }

    // Add to output list + records state in ImDrawData
    array_add(out_list, draw_list)
    draw_data.total_vtx_count += cast[i32](draw_list.vtx_buffer.count)
    draw_data.total_idx_count += cast[i32](draw_list.idx_buffer.count)
}

/** AddDrawList: helper to add an external draw list into an existing ImDrawData. */
draw_data_add_draw_list :: fn(draw_data : ptr[mut ImDrawData], draw_list #escaping : ptr[mut ImDrawList]) {
    draw_list_pop_unused_draw_cmd(draw_list)
    add_draw_list_to_draw_data_ex(draw_data, &draw_data.cmd_lists, draw_list)
}

/*
 * For backward compatibility: convert all buffers from indexed to de-indexed, in case you cannot render indexed. Note:
 * this is slow and most likely a waste of resources. Always prefer indexed rendering!
 */
/**
 * DeIndexAllBuffers: each list's vertices written out in index order, with no indexes; vertex counts recounted.
 */
draw_data_de_index_all_buffers :: fn(draw_data : ptr[mut ImDrawData]) {
    new_vtx_buffer : ImDrawVert[..]
    defer array_free(&new_vtx_buffer)
    draw_data.total_vtx_count = 0
    draw_data.total_idx_count = 0
    for draw_list in draw_data.cmd_lists {
        if draw_list.idx_buffer.count == 0 {
            continue
        }
        array_resize(&new_vtx_buffer, draw_list.idx_buffer.count)
        for idx, j in draw_list.idx_buffer {
            vtx :: cast[usize](idx)
            // Bounds: a list's indexes are of its vertices, which the checks can't know
            if j < new_vtx_buffer.count && vtx < draw_list.vtx_buffer.count {
                new_vtx_buffer[j] = draw_list.vtx_buffer[vtx]
            }
        }
        swapped :: draw_list.vtx_buffer
        draw_list.vtx_buffer = new_vtx_buffer
        new_vtx_buffer = swapped
        array_reset(&draw_list.idx_buffer)
        draw_data.total_vtx_count += cast[i32](draw_list.vtx_buffer.count)
    }
}

/*
 * Helper to scale the ClipRect field of each ImDrawCmd.
 * Use if your final output buffer is at a different scale than draw_data->DisplaySize,
 * or if there is a difference between your window resolution and framebuffer resolution.
 */
/** ScaleClipRects: each command's clip rectangle scaled by fb_scale. */
draw_data_scale_clip_rects :: fn(draw_data : ptr[mut ImDrawData], fb_scale : ImVec2) {
    for draw_list in draw_data.cmd_lists {
        for i in 0..<draw_list.cmd_buffer.count {
            cmd :: &draw_list.cmd_buffer[i]
            cmd.clip_rect = f32.[
                cmd.clip_rect.x * fb_scale.x,
                cmd.clip_rect.y * fb_scale.y,
                cmd.clip_rect.z * fb_scale.x,
                cmd.clip_rect.w * fb_scale.y
            ]
        }
    }
}
