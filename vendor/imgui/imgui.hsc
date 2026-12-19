package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp, the parts Begin, End, Text, Button and SameLine use: the context, its style, windows and their layout
 * cursor, item IDs, hovering and activation, and ImDrawData. What isn't ported yet: navigation, docking, tables,
 * scrolling, resizing grips, the collapse and close buttons (a double click on the title bar still collapses), child
 * windows, and the input queue (ImGuiIO's mouse fields are set directly).
 */

// [SECTION] USER FACING STRUCTURES (ImGuiStyle, ImGuiIO, ImGuiPlatformIO)

/** ImGuiStyle(): upstream's sizes, its fields' defaults, and the dark colours. */
make_style :: fn() -> ImGuiStyle {
    style := ImGuiStyle.{}
    style_colors_dark(&style)
    return style
}

// [SECTION] MISC HELPERS/UTILITIES (String, Format, Hash functions)

/** GCrc32LookupTable: CRC32c, as SSE 4.2's crc32 instructions compute it, so IDs match upstream's. */
GCrc32LookupTable :: u32.[
    0x00000000, 0xF26B8303, 0xE13B70F7, 0x1350F3F4, 0xC79A971F, 0x35F1141C, 0x26A1E7E8, 0xD4CA64EB,
    0x8AD958CF, 0x78B2DBCC, 0x6BE22838, 0x9989AB3B, 0x4D43CFD0, 0xBF284CD3, 0xAC78BF27, 0x5E133C24,
    0x105EC76F, 0xE235446C, 0xF165B798, 0x030E349B, 0xD7C45070, 0x25AFD373, 0x36FF2087, 0xC494A384,
    0x9A879FA0, 0x68EC1CA3, 0x7BBCEF57, 0x89D76C54, 0x5D1D08BF, 0xAF768BBC, 0xBC267848, 0x4E4DFB4B,
    0x20BD8EDE, 0xD2D60DDD, 0xC186FE29, 0x33ED7D2A, 0xE72719C1, 0x154C9AC2, 0x061C6936, 0xF477EA35,
    0xAA64D611, 0x580F5512, 0x4B5FA6E6, 0xB93425E5, 0x6DFE410E, 0x9F95C20D, 0x8CC531F9, 0x7EAEB2FA,
    0x30E349B1, 0xC288CAB2, 0xD1D83946, 0x23B3BA45, 0xF779DEAE, 0x05125DAD, 0x1642AE59, 0xE4292D5A,
    0xBA3A117E, 0x4851927D, 0x5B016189, 0xA96AE28A, 0x7DA08661, 0x8FCB0562, 0x9C9BF696, 0x6EF07595,
    0x417B1DBC, 0xB3109EBF, 0xA0406D4B, 0x522BEE48, 0x86E18AA3, 0x748A09A0, 0x67DAFA54, 0x95B17957,
    0xCBA24573, 0x39C9C670, 0x2A993584, 0xD8F2B687, 0x0C38D26C, 0xFE53516F, 0xED03A29B, 0x1F682198,
    0x5125DAD3, 0xA34E59D0, 0xB01EAA24, 0x42752927, 0x96BF4DCC, 0x64D4CECF, 0x77843D3B, 0x85EFBE38,
    0xDBFC821C, 0x2997011F, 0x3AC7F2EB, 0xC8AC71E8, 0x1C661503, 0xEE0D9600, 0xFD5D65F4, 0x0F36E6F7,
    0x61C69362, 0x93AD1061, 0x80FDE395, 0x72966096, 0xA65C047D, 0x5437877E, 0x4767748A, 0xB50CF789,
    0xEB1FCBAD, 0x197448AE, 0x0A24BB5A, 0xF84F3859, 0x2C855CB2, 0xDEEEDFB1, 0xCDBE2C45, 0x3FD5AF46,
    0x7198540D, 0x83F3D70E, 0x90A324FA, 0x62C8A7F9, 0xB602C312, 0x44694011, 0x5739B3E5, 0xA55230E6,
    0xFB410CC2, 0x092A8FC1, 0x1A7A7C35, 0xE811FF36, 0x3CDB9BDD, 0xCEB018DE, 0xDDE0EB2A, 0x2F8B6829,
    0x82F63B78, 0x709DB87B, 0x63CD4B8F, 0x91A6C88C, 0x456CAC67, 0xB7072F64, 0xA457DC90, 0x563C5F93,
    0x082F63B7, 0xFA44E0B4, 0xE9141340, 0x1B7F9043, 0xCFB5F4A8, 0x3DDE77AB, 0x2E8E845F, 0xDCE5075C,
    0x92A8FC17, 0x60C37F14, 0x73938CE0, 0x81F80FE3, 0x55326B08, 0xA759E80B, 0xB4091BFF, 0x466298FC,
    0x1871A4D8, 0xEA1A27DB, 0xF94AD42F, 0x0B21572C, 0xDFEB33C7, 0x2D80B0C4, 0x3ED04330, 0xCCBBC033,
    0xA24BB5A6, 0x502036A5, 0x4370C551, 0xB11B4652, 0x65D122B9, 0x97BAA1BA, 0x84EA524E, 0x7681D14D,
    0x2892ED69, 0xDAF96E6A, 0xC9A99D9E, 0x3BC21E9D, 0xEF087A76, 0x1D63F975, 0x0E330A81, 0xFC588982,
    0xB21572C9, 0x407EF1CA, 0x532E023E, 0xA145813D, 0x758FE5D6, 0x87E466D5, 0x94B49521, 0x66DF1622,
    0x38CC2A06, 0xCAA7A905, 0xD9F75AF1, 0x2B9CD9F2, 0xFF56BD19, 0x0D3D3E1A, 0x1E6DCDEE, 0xEC064EED,
    0xC38D26C4, 0x31E6A5C7, 0x22B65633, 0xD0DDD530, 0x0417B1DB, 0xF67C32D8, 0xE52CC12C, 0x1747422F,
    0x49547E0B, 0xBB3FFD08, 0xA86F0EFC, 0x5A048DFF, 0x8ECEE914, 0x7CA56A17, 0x6FF599E3, 0x9D9E1AE0,
    0xD3D3E1AB, 0x21B862A8, 0x32E8915C, 0xC083125F, 0x144976B4, 0xE622F5B7, 0xF5720643, 0x07198540,
    0x590AB964, 0xAB613A67, 0xB831C993, 0x4A5A4A90, 0x9E902E7B, 0x6CFBAD78, 0x7FAB5E8C, 0x8DC0DD8F,
    0xE330A81A, 0x115B2B19, 0x020BD8ED, 0xF0605BEE, 0x24AA3F05, 0xD6C1BC06, 0xC5914FF2, 0x37FACCF1,
    0x69E9F0D5, 0x9B8273D6, 0x88D28022, 0x7AB90321, 0xAE7367CA, 0x5C18E4C9, 0x4F48173D, 0xBD23943E,
    0xF36E6F75, 0x0105EC76, 0x12551F82, 0xE03E9C81, 0x34F4F86A, 0xC69F7B69, 0xD5CF889D, 0x27A40B9E,
    0x79B737BA, 0x8BDCB4B9, 0x988C474D, 0x6AE7C44E, 0xBE2DA0A5, 0x4C4623A6, 0x5F16D052, 0xAD7D5351
]

/** One byte into a running CRC. */
crc32_step :: fn(crc : u32, byte : u8) -> u32 {
    // Upstream's (crc & 0xFF) ^ c: two values at most 255 give one at most 255
    return (crc >> 8) ~ GCrc32LookupTable[(crc & 0xFF) ~ cast[u32](byte)]
}

/**
 * ImHashData: bytes of known length, mixed into a seed; "###" isn't special.
 *
 * @param data The bytes.
 * @param seed The ID they're inside of, 0 for none.
 * @return The ID.
 */
im_hash_data :: fn(data : u8[], seed : ImGuiID) -> ImGuiID {
    crc := ~seed
    for byte in data {
        crc = crc32_step(crc, byte)
    }
    return ~crc
}

/**
 * ImHashStr: a label mixed into a seed; "###" restarts from the seed, so "Label###id" and "Other###id" are one ID.
 *
 * @param label The label, UTF-8; a Hemera string knows its length, so upstream's zero-terminated form isn't needed.
 * @param seed The ID it's inside of, 0 for none.
 * @return The ID.
 */
im_hash_str :: fn(label : string, seed : ImGuiID) -> ImGuiID {
    text :: string_bytes(label)
    start :: ~seed
    crc := start
    at := cast[usize](0)
    loop {
        c :: text[at]
        at += 1
        if c == '#' && at + 1 < text.count && text[at] == '#' && text[at + 1] == '#' {
            crc = start
            at += 2
            continue
        }
        crc = crc32_step(crc, c)
    }
    while at < text.count
    return ~crc
}

/** ImHashData over an int's four bytes, as GetID(int) and PushID(int) hash, little-endian as upstream's targets are. */
hash_int :: fn(n : i32, seed : ImGuiID) -> ImGuiID {
    bits :: bit_cast[u32](n)
    bytes :: u8.[
        cast[u8](bits & 0xFF),
        cast[u8]((bits >> 8) & 0xFF),
        cast[u8]((bits >> 16) & 0xFF),
        cast[u8](bits >> 24)
    ]
    return im_hash_data(bytes, seed)
}

// [SECTION] MISC HELPERS/UTILITIES (Color functions)

/** ImGui::ColorConvertFloat4ToU32: each channel from 0 to 1, saturated, then rounded. */
color_convert_float4_to_u32 :: fn(c : ImVec4) -> u32 {
    return im_col32(im_f32_to_int8_sat(c.r), im_f32_to_int8_sat(c.g), im_f32_to_int8_sat(c.b), im_f32_to_int8_sat(c.a))
}

// [SECTION] STYLING

/** GetColorU32: a style colour, faded by the style's alpha. */
get_color_u32 :: fn(g : ptr[ImGuiContext], col : ImGuiCol, alpha_mul : f32 = 1.0) -> u32 {
    c := g.style.colors[cast[usize](col)]
    c.w *= g.style.alpha * alpha_mul
    return color_convert_float4_to_u32(c)
}

// [SECTION] RENDER HELPERS

/** FindRenderedTextEnd: a label up to its "##", which is hidden. */
find_rendered_text_end :: fn(text : u8[]) -> usize {
    at := cast[usize](0)
    loop {
        if text[at] == '#' && at + 1 < text.count && text[at + 1] == '#' {
            return at
        }
        at += 1
    }
    while at < text.count
    return text.count
}

/** RenderText: text in the current window, its "##" part hidden. */
render_text :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, text : string) {
    bytes :: string_bytes(text)
    end :: find_rendered_text_end(bytes)
    if end == 0 {
        return void
    }
    draw_list_add_text_font(
        &get_current_window(g).draw_list,
        g.atlas,
        g.font_size,
        pos,
        get_color_u32(g, .Text),
        bytes[0..<end]
    )
}

/**
 * RenderTextClipped: text aligned within a rectangle, cut to it or to a clip rectangle when it doesn't fit.
 *
 * @param align 0 to 1 across and down: 0 at the left or top, 0.5 in the middle.
 * @param clip_rect Where it's cut, or null for the rectangle it's in.
 */
render_text_clipped :: fn(
    g : ptr[mut ImGuiContext],
    pos_min : ImVec2,
    pos_max : ImVec2,
    text : string,
    align : ImVec2,
    clip_rect : ImRect?
) {
    bytes :: string_bytes(text)
    end :: find_rendered_text_end(bytes)
    if end == 0 {
        return void
    }
    shown :: bytes[0..<end]
    pos := pos_min
    measured :: font_calc_text_size_a(g.atlas, g.font_size, shown)
    text_size :: f32.[im_trunc(measured.x + 0.99999), measured.y]
    clip :: clip_rect or_else ImRect.{pos_min, pos_max}
    need_clipping := pos.x + text_size.x >= clip.max.x || pos.y + text_size.y >= clip.max.y
    if clip_rect != null {
        need_clipping = need_clipping || pos.x < clip.min.x || pos.y < clip.min.y
    }
    if align.x > 0 {
        pos.x = max(pos.x, pos.x + (pos_max.x - pos.x - text_size.x) * align.x)
    }
    if align.y > 0 {
        pos.y = max(pos.y, pos.y + (pos_max.y - pos.y - text_size.y) * align.y)
    }
    dl :: &get_current_window(g).draw_list
    col :: get_color_u32(g, .Text)
    if need_clipping {
        font_render_text(
            dl,
            g.atlas,
            g.font_size,
            pos,
            col,
            f32.[clip.min.x, clip.min.y, clip.max.x, clip.max.y],
            shown,
            true
        )
    }
    else {
        draw_list_add_text_font(dl, g.atlas, g.font_size, pos, col, shown)
    }
}

/** RenderFrame: a filled frame, with a border when the style has one. */
render_frame :: fn(
    g : ptr[mut ImGuiContext],
    p_min : ImVec2,
    p_max : ImVec2,
    fill_col : u32,
    borders : bool = true,
    rounding : f32 = 0
) {
    dl :: &get_current_window(g).draw_list
    draw_list_add_rect_filled(dl, p_min, p_max, fill_col, rounding)
    border_size :: g.style.frame_border_size
    if borders && border_size > 0 {
        draw_list_add_rect(dl, p_min + 1, p_max + 1, get_color_u32(g, .BorderShadow), rounding, border_size)
        draw_list_add_rect(dl, p_min, p_max, get_color_u32(g, .Border), rounding, border_size)
    }
}

// [SECTION] INITIALIZATION, SHUTDOWN

/**
 * CreateContext, on the heap: its style dark, its font the atlas's.
 *
 * @param atlas Built by font_atlas_build; the caller keeps it for as long as the context is used.
 * @return The context; destroy_context gives it back.
 */
create_context :: fn(atlas #escaping : ptr[ImFontAtlas]) -> ptr[mut ImGuiContext] {
    g :: new(ImGuiContext)
    g.atlas = atlas
    g.font_size = atlas.font_size
    g.style = make_style()
    g.draw_list_shared_data = new(ImDrawListSharedData)
    g.draw_list_shared_data^ = make_draw_list_shared_data()
    return g
}

/** DestroyContext: its windows and their lists, then it. */
destroy_context :: fn(g : ptr[mut ImGuiContext]) {
    for window in g.windows {
        free_draw_list(&window.draw_list)
        runtime.array_free(&window.id_stack)
        free(window)
    }
    runtime.array_free(&g.windows)
    runtime.array_free(&g.window_stack)
    runtime.array_free(&g.draw_data.cmd_lists)
    free_draw_list_shared_data(g.draw_list_shared_data)
    free(g.draw_list_shared_data)
    free(g)
}

// [SECTION] MAIN CODE (most of the code! lots of stuff, needs tidying up!)

/** SetActiveID. */
set_active_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, window #escaping : ptr[mut ImGuiWindow]?) {
    g.active_id = id
    g.active_id_window = window
    if id != 0 {
        g.active_id_is_alive = id
    }
}

/** ClearActiveID. */
clear_active_id :: fn(g : ptr[mut ImGuiContext]) {
    set_active_id(g, 0, null)
}

/** ItemHoverable: whether the mouse is over an item and nothing else has it; sets the hovered ID when so. */
item_hoverable :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    window :: get_current_window(g)
    if !is_window(g.hovered_window, window) {
        return false
    }
    if !is_mouse_hovering_rect(g, bb.min, bb.max) {
        return false
    }
    if g.hovered_id != 0 && g.hovered_id != id {
        return false
    }
    if g.active_id != 0 && g.active_id != id {
        return false
    }
    if id != 0 {
        g.hovered_id = id
    }
    return true
}

/** UpdateMouseMovingWindowNewFrame: the window being dragged follows the mouse, until it's let go. */
update_mouse_moving_window_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    match g.moving_window {
        case Some(window) => {
            keep_alive_id(g, window.move_id)
            if g.io.mouse_down[0] {
                window.pos = f32.[
                    im_trunc(g.io.mouse_pos.x - g.active_id_click_offset.x),
                    im_trunc(g.io.mouse_pos.y - g.active_id_click_offset.y)
                ]
                focus_window(g, window)
            }
            else {
                g.moving_window = null
                clear_active_id(g)
            }
        }
        case None => {}
    }
}

/** UpdateMouseMovingWindowEndFrame: a click on a window where no item took it starts dragging the window. */
update_mouse_moving_window_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    if g.active_id != 0 || g.hovered_id != 0 || !g.io.mouse_clicked[0] {
        return void
    }
    match g.hovered_window {
        case Some(window) => {
            focus_window(g, window)
            if (window.flags & ImGuiWindowFlags_NoMove) == 0 {
                set_active_id(g, window.move_id, window)
                g.active_id_click_offset = g.io.mouse_pos - window.pos
                g.moving_window = window
            }
        }
        case None => {
            g.nav_window = null
        }
    }
}

/** NewFrame: input worked out, last frame's IDs aged, the shared draw data set from the atlas and style. */
new_frame :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.io.delta_time > 0, "ImGui: delta_time has to be more than 0")
    assert(!g.within_frame_scope, "ImGui: new_frame without render after the last")
    g.within_frame_scope = true
    g.time += cast[f64](g.io.delta_time)
    g.frame_count += 1

    data :: g.draw_list_shared_data
    data.texture = g.atlas.texture
    data.tex_uv_white_pixel = g.atlas.tex_uv_white_pixel
    data.tex_uv_lines = g.atlas.tex_uv_lines
    data.clip_rect_fullscreen = f32.[0, 0, g.io.display_size.x, g.io.display_size.y]
    draw_list_shared_data_set_circle_tessellation_max_error(data, g.style.circle_tessellation_max_error)
    flags := ImDrawFlags_None
    if g.style.anti_aliased_lines {
        flags |= ImDrawFlags_AALines | ImDrawFlags_AALineEnds
    }
    if g.style.anti_aliased_fill {
        flags |= ImDrawFlags_AAFill
    }
    data.initial_flags = flags

    // Last frame's hovered and active IDs: an active one no item kept alive is let go
    g.hovered_id_previous_frame = g.hovered_id
    g.hovered_id = 0
    if g.active_id != 0 && g.active_id_is_alive != g.active_id && g.active_id_previous_frame == g.active_id {
        clear_active_id(g)
    }
    g.active_id_previous_frame = g.active_id
    g.active_id_is_alive = 0

    update_mouse_inputs(g)
    update_mouse_moving_window_new_frame(g)
    g.hovered_window = find_hovered_window(g)
    g.io.want_capture_mouse = g.hovered_window != null || g.active_id != 0

    for window in g.windows {
        window.was_active = window.active
        window.active = false
    }
    array_reset(&g.window_stack)
    g.current_window = null
}

/**
 * Render: the frame's done; its windows' lists, back to front, gathered into draw data.
 *
 * @return The draw data, the context's, valid until the next new_frame.
 */
render :: fn(g : ptr[mut ImGuiContext]) -> ptr[ImDrawData] {
    assert(g.within_frame_scope, "ImGui: render without new_frame")
    assert(g.window_stack.count == 0, "ImGui: a Begin without its End")
    update_mouse_moving_window_end_frame(g)
    g.within_frame_scope = false
    draw_data :: &g.draw_data
    array_reset(&draw_data.cmd_lists)
    draw_data.total_idx_count = 0
    draw_data.total_vtx_count = 0
    draw_data.display_pos = f32.[0, 0]
    draw_data.framebuffer_scale = f32.[1, 1]
    draw_data.display_size = g.io.display_size
    for window in g.windows {
        if !window.active || window.hidden_frames > 0 {
            continue
        }
        dl :: &window.draw_list
        draw_list_pop_unused_draw_cmd(dl)
        if dl.cmd_buffer.count == 0 {
            continue
        }
        array_add(&draw_data.cmd_lists, dl)
        draw_data.total_idx_count += dl.idx_buffer.count
        draw_data.total_vtx_count += dl.vtx_buffer.count
    }
    draw_data.valid = true
    return draw_data
}

/** CalcTextSize: a label's size in the current font, its "##" part hidden when asked. */
calc_text_size :: fn(g : ptr[ImGuiContext], text : string, hide_text_after_double_hash : bool = false) -> ImVec2 {
    bytes :: string_bytes(text)
    end :: if hide_text_after_double_hash { find_rendered_text_end(bytes) } else { bytes.count }
    if end == 0 {
        return f32.[0, g.font_size]
    }
    size :: font_calc_text_size_a(g.atlas, g.font_size, bytes[0..<end])
    return f32.[im_trunc(size.x + 0.99999), size.y]
}

/** FindHoveredWindow: the frontmost window drawn last frame under the mouse. */
find_hovered_window :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    for i in 0..<g.windows.count #reverse {
        window :: g.windows[i]
        if window.was_active && window.hidden_frames == 0 && rect_contains(window_rect(window), g.io.mouse_pos) {
            return window
        }
    }
    return null
}

/** FindWindowByID. */
find_window_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiWindow]? {
    for window in g.windows {
        if window.id == id {
            return window
        }
    }
    return null
}

/** CreateNewWindow: at upstream's default place, hidden its first frame while it measures what it holds. */
create_new_window :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, flags : ImGuiWindowFlags) -> ptr[mut ImGuiWindow] {
    window :: new(ImGuiWindow)
    window.id = id
    window.flags = flags
    window.move_id = im_hash_str("#MOVE", id)
    window.pos = f32.[60, 60]
    window.size_full = g.style.window_min_size
    window.size = window.size_full
    window.hidden_frames = 1
    window.auto_fit_frames = 2
    window.last_frame_active = -1
    window.draw_list.data = g.draw_list_shared_data
    array_add(&g.windows, window)
    return window
}

/** CalcWindowAutoFitSize: what fits its content, its padding and its title bar. */
calc_window_auto_fit_size :: fn(g : ptr[ImGuiContext], window : ptr[ImGuiWindow]) -> ImVec2 {
    style :: &g.style
    size := window.content_size + style.window_padding * 2
    size.y += window.title_bar_height
    return f32.[max(size.x, style.window_min_size.x), max(size.y, style.window_min_size.y)]
}

/**
 * Begin: a window, made the current one, for items to go into until End. Each window's Begun at most once a frame.
 *
 * @param name Its title, and what it's known by: the same name is the same window from frame to frame; text after "##"
 *     isn't shown, and "###" names it by what follows alone.
 * @return Whether its contents can be seen: false when collapsed. End has to be called either way.
 */
begin :: fn(g : ptr[mut ImGuiContext], name : string, flags : ImGuiWindowFlags = ImGuiWindowFlags_None) -> bool {
    assert(g.within_frame_scope, "ImGui: begin outside new_frame and render")
    style :: &g.style
    id :: im_hash_str(name, 0)
    window :: find_window_by_id(g, id) or_else create_new_window(g, id, flags)
    assert(
        window.last_frame_active != g.frame_count,
        "ImGui: a window Begun twice in one frame isn't supported in the spike"
    )
    first_use :: window.last_frame_active == -1
    window.flags = flags
    window.last_frame_active = g.frame_count
    window.active = true
    array_add(&g.window_stack, window)
    g.current_window = window
    array_reset(&window.id_stack)
    array_add(&window.id_stack, id)

    // SetNextWindowPos and SetNextWindowSize
    next :: g.next_window_data
    if next.has_pos && (next.pos_cond == ImGuiCond.Always || first_use) {
        window.pos = f32.[im_trunc(next.pos.x), im_trunc(next.pos.y)]
    }
    if next.has_size && (next.size_cond == ImGuiCond.Always || first_use) {
        window.size_full = next.size
        window.auto_fit_frames = 0
    }
    g.next_window_data = ImGuiNextWindowData.{}

    window.title_bar_height = if (flags & ImGuiWindowFlags_NoTitleBar) != 0 {
        cast[f32](0)
    }
    else {
        g.font_size + style.frame_padding.y * 2
    }
    title_bar_rect :: ImRect.{
        window.pos,
        f32.[window.pos.x + window.size_full.x, window.pos.y + window.title_bar_height]
    }

    // A double click on the title bar collapses it, or opens it again
    if (flags & ImGuiWindowFlags_NoCollapse) == 0
        && window.title_bar_height > 0
        && is_window(g.hovered_window, window)
        && g.hovered_id == 0
        && g.hovered_id_previous_frame == 0
        && g.active_id == 0
        && g.io.mouse_clicked_count[0] == 2
        && rect_contains(title_bar_rect, g.io.mouse_pos) {
        window.collapsed = !window.collapsed
    }

    // Fit to what it held last frame
    if window.auto_fit_frames > 0 || (flags & ImGuiWindowFlags_AlwaysAutoResize) != 0 {
        if !first_use {
            window.size_full = calc_window_auto_fit_size(g, window)
        }
        if window.auto_fit_frames > 0 {
            window.auto_fit_frames -= 1
        }
    }
    window.size = if window.collapsed { f32.[window.size_full.x, window.title_bar_height] } else { window.size_full }
    if window.hidden_frames > 0 && !first_use {
        window.hidden_frames -= 1
    }

    // Draw: background, title bar, border, title
    dl :: &window.draw_list
    draw_list_reset_for_new_frame(dl)
    draw_list_push_texture(dl, g.atlas.texture)
    draw_list_push_clip_rect_full_screen(dl)
    rounding :: style.window_rounding
    border_size :: style.window_border_size
    if window.collapsed {
        title_col :: get_color_u32(g, .TitleBgCollapsed)
        draw_list_add_rect_filled(dl, title_bar_rect.min, title_bar_rect.max, title_col, rounding)
        if border_size > 0 {
            draw_list_add_rect(
                dl,
                title_bar_rect.min,
                title_bar_rect.max,
                get_color_u32(g, .Border),
                rounding,
                border_size
            )
        }
    }
    else {
        if (flags & ImGuiWindowFlags_NoBackground) == 0 {
            bg_flags :: if window.title_bar_height > 0 { ImDrawFlags_RoundBottom } else { ImDrawFlags_None }
            draw_list_add_rect_filled(
                dl,
                window.pos + f32.[0, window.title_bar_height],
                window.pos + window.size,
                get_color_u32(g, .WindowBg),
                rounding,
                bg_flags
            )
        }
        if window.title_bar_height > 0 {
            title_col :: get_color_u32(
                g,
                if is_window(g.nav_window, window) { ImGuiCol.TitleBgActive } else { ImGuiCol.TitleBg }
            )
            draw_list_add_rect_filled(
                dl,
                title_bar_rect.min,
                title_bar_rect.max,
                title_col,
                rounding,
                ImDrawFlags_RoundTop
            )
        }
        if border_size > 0 {
            draw_list_add_rect(
                dl,
                window.pos,
                window.pos + window.size,
                get_color_u32(g, .Border),
                rounding,
                border_size
            )
            if window.title_bar_height > 0 {
                y :: title_bar_rect.max.y - 1
                draw_list_add_line(
                    dl,
                    f32.[title_bar_rect.min.x + border_size, y],
                    f32.[title_bar_rect.max.x - border_size, y],
                    get_color_u32(g, .Border),
                    border_size
                )
            }
        }
    }
    if window.title_bar_height > 0 {
        text_min :: title_bar_rect.min + f32.[style.frame_padding.x, 0]
        text_max :: title_bar_rect.max - f32.[style.frame_padding.x, 0]
        render_text_clipped(g, text_min, text_max, name, style.window_title_align, null)
    }

    // The layout cursor, at the top left of the contents
    dc :: &window.dc
    dc.indent_x = style.window_padding.x
    dc.cursor_start_pos = f32.[
        im_trunc(window.pos.x + dc.indent_x),
        im_trunc(window.pos.y + window.title_bar_height + style.window_padding.y)
    ]
    dc.cursor_pos = dc.cursor_start_pos
    dc.cursor_pos_prev_line = dc.cursor_pos
    dc.cursor_max_pos = dc.cursor_start_pos
    dc.curr_line_size = f32.[0, 0]
    dc.prev_line_size = f32.[0, 0]
    dc.curr_line_text_base_offset = 0
    dc.prev_line_text_base_offset = 0
    dc.is_same_line = false

    // Items are clipped inside the border and half the padding
    inner_min :: window.pos + f32.[0, window.title_bar_height]
    inner_max :: window.pos + window.size
    side :: max(im_trunc(style.window_padding.x * 0.5), border_size)
    clip_min :: f32.[im_trunc(0.5 + inner_min.x + side), im_trunc(0.5 + inner_min.y + style.frame_border_size)]
    clip_max :: f32.[im_trunc(0.5 + inner_max.x - side), im_trunc(0.5 + inner_max.y - border_size)]
    draw_list_push_clip_rect(dl, clip_min, clip_max, true)
    clip :: dl.cmd_header.clip_rect
    window.clip_rect = ImRect.{clip.xy, clip.zw}

    window.skip_items = window.collapsed
    return !window.collapsed
}

/** End: the current window's done; what its items took up is kept for fitting. */
end :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    draw_list_pop_clip_rect(&window.draw_list)
    window.content_size = window.dc.cursor_max_pos - window.dc.cursor_start_pos
    _ = runtime.pop(&g.window_stack)
    count :: g.window_stack.count
    g.current_window = if count > 0 { g.window_stack[count - 1] } else { null }
}

/** SetNextWindowPos. */
set_next_window_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, cond : ImGuiCond = .Always) {
    g.next_window_data.has_pos = true
    g.next_window_data.pos = pos
    g.next_window_data.pos_cond = cond
}

/** SetNextWindowSize. */
set_next_window_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, cond : ImGuiCond = .Always) {
    g.next_window_data.has_size = true
    g.next_window_data.size = size
    g.next_window_data.size_cond = cond
}

// [SECTION] ID STACK

/** ImGuiWindow::GetID: a label's ID, within the window's ID stack. */
window_get_id :: fn(window : ptr[ImGuiWindow], label : string) -> ImGuiID {
    count :: window.id_stack.count
    seed :: if count > 0 { window.id_stack[count - 1] } else { cast[ImGuiID](0) }
    return im_hash_str(label, seed)
}

/** PushID: IDs from here hashed within a label's. */
push_id :: fn(g : ptr[mut ImGuiContext], label : string) {
    window :: get_current_window(g)
    array_add(&window.id_stack, window_get_id(window, label))
}

/** PopID. */
pop_id :: fn(g : ptr[mut ImGuiContext]) {
    _ = runtime.pop(&get_current_window(g).id_stack)
}

// [SECTION] INPUTS

/** IsMouseHoveringRect, clipped to the window's clip rectangle as upstream's is. */
is_mouse_hovering_rect :: fn(g : ptr[mut ImGuiContext], r_min : ImVec2, r_max : ImVec2) -> bool {
    clipped :: rect_clip_with(ImRect.{r_min, r_max}, get_current_window(g).clip_rect)
    return rect_contains(clipped, g.io.mouse_pos)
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

// [SECTION] ITEM SUBMISSION

/** KeepAliveID: an active ID's item was seen this frame. */
keep_alive_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    if g.active_id == id {
        g.active_id_is_alive = id
    }
}

/** ItemAdd: an item's rectangle and ID recorded; false when it's clipped, and needn't be drawn. */
item_add :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    window :: get_current_window(g)
    g.last_item_data = ImGuiLastItemData.{id = id, rect = bb}
    if id != 0 {
        keep_alive_id(g, id)
    }
    if !rect_overlaps(bb, window.clip_rect) {
        if id == 0 || (id != g.active_id && id != g.active_id_previous_frame) {
            return false
        }
    }
    return true
}

// [SECTION] LAYOUT

/** ItemSize: the cursor moved past an item, to the next line. */
item_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, text_baseline_y : f32 = -1.0) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    dc :: &window.dc
    offset_to_match_baseline_y :: if text_baseline_y >= 0 {
        max(cast[f32](0), dc.curr_line_text_base_offset - text_baseline_y)
    }
    else {
        cast[f32](0)
    }
    line_y1 :: if dc.is_same_line { dc.cursor_pos_prev_line.y } else { dc.cursor_pos.y }
    line_height :: max(dc.curr_line_size.y, dc.cursor_pos.y - line_y1 + size.y + offset_to_match_baseline_y)
    dc.cursor_pos_prev_line.x = dc.cursor_pos.x + size.x
    dc.cursor_pos_prev_line.y = line_y1
    dc.cursor_pos.x = im_trunc(window.pos.x + dc.indent_x)
    dc.cursor_pos.y = im_trunc(line_y1 + line_height + g.style.item_spacing.y)
    dc.cursor_max_pos.x = max(dc.cursor_max_pos.x, dc.cursor_pos_prev_line.x)
    dc.cursor_max_pos.y = max(dc.cursor_max_pos.y, dc.cursor_pos.y - g.style.item_spacing.y)
    dc.prev_line_size.y = line_height
    dc.curr_line_size.y = 0
    dc.prev_line_text_base_offset = max(dc.curr_line_text_base_offset, text_baseline_y)
    dc.curr_line_text_base_offset = 0
    dc.is_same_line = false
}

/**
 * SameLine: the next item on the line just finished.
 *
 * @param offset_from_start_x Where it starts, from the window's left; 0 for right after the last item.
 * @param spacing_w_in The gap after the last item; below 0 for the style's.
 */
same_line :: fn(g : ptr[mut ImGuiContext], offset_from_start_x : f32 = 0.0, spacing_w_in : f32 = -1.0) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    dc :: &window.dc
    spacing_w := spacing_w_in
    if offset_from_start_x != 0 {
        if spacing_w < 0 {
            spacing_w = 0
        }
        dc.cursor_pos.x = window.pos.x + offset_from_start_x + spacing_w
        dc.cursor_pos.y = dc.cursor_pos_prev_line.y
    }
    else {
        if spacing_w < 0 {
            spacing_w = g.style.item_spacing.x
        }
        dc.cursor_pos.x = dc.cursor_pos_prev_line.x + spacing_w
        dc.cursor_pos.y = dc.cursor_pos_prev_line.y
    }
    dc.curr_line_size = dc.prev_line_size
    dc.curr_line_text_base_offset = dc.prev_line_text_base_offset
    dc.is_same_line = true
}

/** CalcItemSize: a size asked for, 0 for the default's, below 0 for that far from the right edge. */
calc_item_size :: fn(g : ptr[mut ImGuiContext], size_arg : ImVec2, default_w : f32, default_h : f32) -> ImVec2 {
    window :: get_current_window(g)
    size := size_arg
    if size.x == 0 {
        size.x = default_w
    }
    else if size.x < 0 {
        size.x = max(
            window.pos.x + window.size.x - g.style.window_padding.x - window.dc.cursor_pos.x + size.x,
            cast[f32](4)
        )
    }
    if size.y == 0 {
        size.y = default_h
    }
    else if size.y < 0 {
        size.y = max(
            window.pos.y + window.size.y - g.style.window_padding.y - window.dc.cursor_pos.y + size.y,
            cast[f32](4)
        )
    }
    return size
}

// [SECTION] WINDOW FOCUS

/** FocusWindow: a window to the front, and the one keyboard input would go to. */
focus_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    g.nav_window = window
    for i in 0..<g.windows.count {
        if g.windows[i] == window {
            // To the back of the list, the front of the display
            at := i
            loop {
                if at + 1 < g.windows.count {
                    g.windows[at] = g.windows[at + 1]
                }
                at += 1
            }
            while at + 1 < g.windows.count
            g.windows[g.windows.count - 1] = window
            return void
        }
    }
}
