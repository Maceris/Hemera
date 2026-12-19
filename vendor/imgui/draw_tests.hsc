package imgui

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of the draw list, the fonts and the atlas against what upstream does, for what the wave 2 review fixed: text
 * that loads glyphs into a texture that grows while it's drawn, rectangle IDs that wrap, and memory given back.
 */

/** A draw list on an atlas's shared data, as a context's windows are, with no context. */
AtlasDrawList :: struct {
    data : ImDrawListSharedData,
    dl : ImDrawList,
}

/** An AtlasDrawList on the heap, registered with the atlas, its font the atlas's first, a frame begun. */
new_atlas_draw_list :: fn(
    atlas #escaping : ptr[mut ImFontAtlas],
    font #escaping : ptr[mut ImFont]
) -> ptr[mut AtlasDrawList] {
    made :: new(AtlasDrawList)
    made.data = make_draw_list_shared_data()
    made.data.clip_rect_fullscreen = f32.[0, 0, 4096, 4096]
    made.data.font_atlas = atlas
    made.data.font = font
    made.data.font_size = 16
    im_font_atlas_add_draw_list_shared_data(atlas, &made.data)
    im_font_atlas_update_draw_lists_shared_data(atlas)
    make_draw_list(&made.dl, &made.data)
    draw_list_reset_for_new_frame(&made.dl)
    draw_list_set_pixel_density(&made.dl, 1)
    draw_list_push_clip_rect_full_screen(&made.dl)
    draw_list_push_texture(&made.dl, atlas.tex_ref)
    return made
}

free_atlas_draw_list :: fn(atlas : ptr[mut ImFontAtlas], made : ptr[mut AtlasDrawList]) {
    free_draw_list(&made.dl)
    im_font_atlas_remove_draw_list_shared_data(atlas, &made.data)
    free_draw_list_shared_data(&made.data)
    free(made)
}

/** Whether each index, past its command's vertex offset, is one of the list's vertices. */
indexes_are_in_range :: fn(dl : ptr[ImDrawList]) -> bool {
    for cmd in dl.cmd_buffer {
        first :: cast[usize](cmd.idx_offset)
        for i in first..<(first + cast[usize](cmd.elem_count)) {
            if i >= dl.idx_buffer.count {
                return false
            }
            if cast[usize](dl.idx_buffer[i]) + cast[usize](cmd.vtx_offset) >= dl.vtx_buffer.count {
                return false
            }
        }
    }
    return true
}

draws_text_whose_glyphs_grow_the_texture #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    atlas, font_or_none :: new_atlas()
    defer free_atlas(atlas)
    font :: font_or_none or_else compute[ptr[mut ImFont]] {
            return testing.require(t, false, "Noto Sans loads")
        }
    first_tex :: im_font_atlas_get_tex_data(atlas)
    made :: new_atlas_draw_list(atlas, font)
    defer free_atlas_draw_list(atlas, made)
    dl :: &made.dl

    /*
     * Glyphs this big don't fit the first texture: loading them while the text is drawn grows it, which moves the list
     * to a new command, and font_render_text() starts over, as upstream's goto begin does
     */
    draw_list_add_text_font(dl, font, 160, f32.[0, 0], IM_COL32_WHITE, "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    testing.expect(t, im_font_atlas_get_tex_data(atlas) != first_tex, "the texture grew while the text was drawn")
    testing.expect_eq(t, dl.vtx_current_idx, cast[u32](dl.vtx_buffer.count), "the next index is the next vertex")
    testing.expect(t, indexes_are_in_range(dl), "every index is a vertex the list has")
    testing.expect_eq(t, dl.vtx_buffer.count, 26 * 4, "a quad for each letter")
    return .Ok
}

wraps_rect_ids_generations_at_10_bits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    atlas, _ :: new_atlas()
    defer free_atlas(atlas)
    // Each removal frees the same index entry for the next: its generation goes up by one each time
    last : ImFontAtlasRectId = ImFontAtlasRectId_Invalid
    for n in 0..<1100 {
        id :: font_atlas_add_custom_rect(atlas, 4, 4)
        testing.expect(t, id != ImFontAtlasRectId_Invalid, "the rectangle is added")
        last = id
        font_atlas_remove_custom_rect(atlas, id)
    }
    generation :: im_font_atlas_rect_id_get_generation(last)
    testing.expect(t, generation > 0 && generation < 1024, "the generation wrapped within 10 bits, skipping 0")
    kept :: font_atlas_add_custom_rect(atlas, 4, 4)
    testing.expect(t, font_atlas_get_custom_rect(atlas, kept, null), "and the ID made after it is found")
    return .Ok
}

/** An allocator that passes requests on, counting the blocks given out and not freed. */
CountingAllocator :: struct {
    inner : runtime.Allocator,
    live : i64,
}

counting_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    counting :: cast[ptr[mut CountingAllocator]](allocator_data)
    result, error :: counting.inner.function(counting.inner.data, size, alignment, old_memory, old_size, location)
    if error == null {
        if old_memory == null && size > 0 {
            counting.live += 1
        }
        else if old_memory != null && size == 0 {
            counting.live -= 1
        }
    }
    return result, error
}

/** A context's life, the backend's part played as a backend with RendererHasTextures plays it. */
run_a_context :: fn(font_data_owned_by_atlas : bool) {
    ui :: new_ui()
    g :: ui.g
    atlas :: g.io.fonts or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "the context has an atlas")
            return void
        }
    // A second font, its data the atlas's to free, as upstream's AddFontFromMemoryTTF() with FontDataOwnedByAtlas
    cfg := ImFontConfig.{}
    cfg.font_data_owned_by_atlas = font_data_owned_by_atlas
    data, error :: runtime.new_array(u8, SANS.count)
    assert(error == null, "memory for the font's data")
    for i in 0..<min(SANS.count, data.count) {
        data[i] = SANS[i]
    }
    _ = font_atlas_add_font_from_memory_ttf(atlas, data, 24, &cfg)
    next_id := cast[ImTextureID](1)
    for frame in 0..<4 {
        _ = run_frame(g, f32.[600, 400], frame == 2)
        // The backend: textures made, updated and let go of as asked
        for tex in g.platform_io.textures {
            if tex.status == .WantCreate {
                texture_data_set_tex_id(tex, next_id)
                next_id += 1
                texture_data_set_status(tex, .OK)
            }
            else if tex.status == .WantUpdates {
                texture_data_set_status(tex, .OK)
            }
            else if tex.status == .WantDestroy {
                texture_data_set_tex_id(tex, ImTextureID_Invalid)
                texture_data_set_status(tex, .Destroyed)
            }
        }
        // Text at another size bakes again, and grows the texture
        if frame == 1 {
            im_font_atlas_texture_grow(atlas)
        }
    }
    free_ui(ui)
    if !font_data_owned_by_atlas {
        runtime.free_array(data)
    }
}

gives_back_all_a_context_took #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for owned in bool.[false, true] {
        // On the heap, as an allocator's state has to be
        counting :: new(CountingAllocator)
        defer free(counting)
        counting.inner = context.allocator
        push_context counted (allocator = runtime.Allocator.{counting_function, cast[rawptr](counting)}) {
            run_a_context(owned)
        }
        testing.expect_eq(t, counting.live, 0, "every block made and freed")
    }
    return .Ok
}

registers_the_foreground_draw_list_with_the_shared_data #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = run_frame(g, f32.[600, 400], false)
    new_frame(g)
    viewport :: get_main_viewport(g)
    fg :: get_foreground_draw_list(g, viewport) or_else compute[ptr[mut ImDrawList]] {
            return testing.require(t, false, "the viewport has a foreground draw list")
        }
    // As upstream's ImDrawList(&g.DrawListSharedData) does, so the atlas retargets its texture when it changes
    testing.expect(
        t,
        runtime.array_find(g.draw_list_shared_data.draw_lists, fg) is_some,
        "it's in the shared data's list"
    )
    render(g)
    return .Ok
}
