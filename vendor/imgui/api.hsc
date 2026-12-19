package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import canvas from "std:canvas"
import fonts from "std:fonts"
import math from "std:math"
import unicode from "std:unicode"

/*
 * Ported from Dear ImGui's imgui.h, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.h: the public API's types, enums, flags and inline functions, those the port has so far. ImVec2 and ImVec4
 * are fixed arrays, whose arithmetic and swizzles are built in, so upstream's operators aren't needed: `a + b * 0.5`
 * works as written.
 */

// [SECTION] Forward declarations and basic types

/** ImGuiID: a widget's identity, a CRC32c of its label mixed with the IDs of what it's inside. 0 is none. */
ImGuiID :: alias u32

/** ImVec2: a point or a size, in pixels; x and y. */
ImVec2 :: alias f32[2]

/** ImVec4: a clip rectangle (x1, y1, x2, y2), or a colour (r, g, b, a) from 0 to 1. */
ImVec4 :: alias f32[4]

// [SECTION] Texture identifiers (ImTextureID, ImTextureRef)

/** ImTextureID: what the renderer knows a texture by. The spike has one, the font atlas, as 1. */
ImTextureID :: alias u64

// [SECTION] Flags & Enumerations

/** ImGuiWindowFlags: the ones the spike honours. */
ImGuiWindowFlags :: distinct alias u32
ImGuiWindowFlags_None             : ImGuiWindowFlags : 0
ImGuiWindowFlags_NoTitleBar       : ImGuiWindowFlags : 1 << 0
ImGuiWindowFlags_NoMove           : ImGuiWindowFlags : 1 << 2
ImGuiWindowFlags_NoCollapse       : ImGuiWindowFlags : 1 << 5
ImGuiWindowFlags_AlwaysAutoResize : ImGuiWindowFlags : 1 << 6
ImGuiWindowFlags_NoBackground     : ImGuiWindowFlags : 1 << 7

/** ImGuiCol: what a style colour colours; only those the spike's widgets draw with. */
ImGuiCol :: enum #backed_by(u8) {
    Text,
    WindowBg,
    Border,
    BorderShadow,
    TitleBg,
    TitleBgActive,
    TitleBgCollapsed,
    Button,
    ButtonHovered,
    ButtonActive,
}

ImGuiCol_COUNT :: 10

/** How many mouse buttons ImGuiIO tracks. */
ImGuiMouseButton_COUNT :: 5

/** ImGuiCond: when SetNextWindowPos and SetNextWindowSize apply. */
ImGuiCond :: enum #backed_by(u8) {
    /** Every frame. */
    Always,
    /** Only the first time the window's seen. */
    FirstUseEver,
}

// [SECTION] ImGuiStyle

/** ImGuiStyle: sizes in pixels, and colours. */
ImGuiStyle :: struct {
    alpha                         : f32    = 1,
    window_padding                : ImVec2 = f32.[8, 8],
    window_rounding               : f32,
    window_border_size            : f32    = 1,
    window_min_size               : ImVec2 = f32.[32, 32],
    window_title_align            : ImVec2 = f32.[0.0, 0.5],
    frame_padding                 : ImVec2 = f32.[4, 3],
    frame_rounding                : f32,
    frame_border_size             : f32,
    item_spacing                  : ImVec2 = f32.[8, 4],
    item_inner_spacing            : ImVec2 = f32.[4, 4],
    button_text_align             : ImVec2 = f32.[0.5, 0.5],
    anti_aliased_lines            : bool   = true,
    anti_aliased_lines_use_tex    : bool   = true,
    anti_aliased_fill             : bool   = true,
    circle_tessellation_max_error : f32    = 0.30,
    /** Each ImGuiCol's colour; none until style_colors_dark or another sets them, as make_style does. */
    colors : ImVec4[ImGuiCol_COUNT],
}

// [SECTION] ImGuiIO

/** ImGuiIO: what the application tells the context each frame, and what it says back. */
ImGuiIO :: struct {
    /** The display, in pixels. */
    display_size : ImVec2 = f32.[1280, 720],
    /** Seconds since the last frame; more than 0. */
    delta_time : f32 = 1.0 / 60.0,
    /** Seconds two clicks may be apart, and pixels the mouse may move between them, to be a double click. */
    mouse_double_click_time : f32 = 0.30,
    mouse_double_click_max_dist : f32 = 6,
    /** The mouse, in pixels; -FLT_MAX when it's not over the display. */
    mouse_pos : ImVec2 = f32.[-FLT_MAX, -FLT_MAX],
    /** Whether each button's down: left, right, middle, and two extra. */
    mouse_down : bool[ImGuiMouseButton_COUNT],
    /** Worked out by new_frame: clicked or released this frame, how long held (-1 when up), and clicks in a row. */
    mouse_clicked            : bool[ImGuiMouseButton_COUNT],
    mouse_released           : bool[ImGuiMouseButton_COUNT],
    mouse_down_duration      : f32[ImGuiMouseButton_COUNT] = f32.[-1, -1, -1, -1, -1],
    mouse_down_duration_prev : f32[ImGuiMouseButton_COUNT] = f32.[-1, -1, -1, -1, -1],
    mouse_clicked_time       : f64[ImGuiMouseButton_COUNT] = f64.[-1000, -1000, -1000, -1000, -1000],
    mouse_clicked_pos        : ImVec2[ImGuiMouseButton_COUNT],
    mouse_clicked_count      : u16[ImGuiMouseButton_COUNT],
    mouse_clicked_last_count : u16[ImGuiMouseButton_COUNT],
    /** Whether the mouse is over a window, so the application should keep it from what's behind. */
    want_capture_mouse : bool,
}

/*
 * [SECTION] Helpers (ImGuiOnceUponAFrame, ImGuiTextFilter, ImGuiTextBuffer, ImGuiStorage, ImGuiListClipper, Math
 * Operators, ImColor)
 */

IM_COL32_A_MASK : u32 : 0xFF000000

/** IM_COL32. */
im_col32 :: fn(r : u32, g : u32, b : u32, a : u32) -> u32 {
    return (a << 24) | (b << 16) | (g << 8) | r
}

IM_COL32_WHITE : u32 : 0xFFFFFFFF

/*
 * [SECTION] Drawing API (ImDrawCmd, ImDrawIdx, ImDrawVert, ImDrawChannel, ImDrawListSplitter, ImDrawFlags, ImDrawList,
 * ImDrawData)
 */

/** ImDrawIdx: 16-bit, upstream's default. */
ImDrawIdx :: alias u16

/** ImDrawCmd: a run of triangles sharing a clip rectangle and a texture. */
ImDrawCmd :: struct {
    /** x1, y1, x2, y2, in pixels; the renderer clips to it. */
    clip_rect : ImVec4,
    texture : ImTextureID,
    /** Added to every index; 0 unless a list passes 64K vertices (not done in the spike). */
    vtx_offset : u32,
    /** The command's first index in IdxBuffer. */
    idx_offset : u32,
    /** How many indexes: three a triangle. */
    elem_count : u32,
}

/** ImDrawVert: 20 bytes, as upstream's, so a GPU backend can upload VtxBuffer as it is. */
ImDrawVert :: struct {
    pos : ImVec2,
    uv : ImVec2,
    col : u32,
}

/** ImDrawFlags: a shape's rounding, stroke and anti-aliasing options. */
ImDrawFlags :: distinct alias u32
ImDrawFlags_None             : ImDrawFlags : 0
ImDrawFlags_RoundTopLeft     : ImDrawFlags : 1 << 4
ImDrawFlags_RoundTopRight    : ImDrawFlags : 1 << 5
ImDrawFlags_RoundBottomLeft  : ImDrawFlags : 1 << 6
ImDrawFlags_RoundBottomRight : ImDrawFlags : 1 << 7
ImDrawFlags_RoundNone        : ImDrawFlags : 1 << 8
ImDrawFlags_RoundAll         : ImDrawFlags : ImDrawFlags_RoundTopLeft
    | ImDrawFlags_RoundTopRight
    | ImDrawFlags_RoundBottomLeft
    | ImDrawFlags_RoundBottomRight

ImDrawFlags_RoundTop           : ImDrawFlags : ImDrawFlags_RoundTopLeft | ImDrawFlags_RoundTopRight
ImDrawFlags_RoundBottom        : ImDrawFlags : ImDrawFlags_RoundBottomLeft | ImDrawFlags_RoundBottomRight
ImDrawFlags_RoundLeft          : ImDrawFlags : ImDrawFlags_RoundBottomLeft | ImDrawFlags_RoundTopLeft
ImDrawFlags_RoundRight         : ImDrawFlags : ImDrawFlags_RoundBottomRight | ImDrawFlags_RoundTopRight
ImDrawFlags_Closed             : ImDrawFlags : 1 << 9
ImDrawFlags_JoinMiter          : ImDrawFlags : 1 << 10
ImDrawFlags_CapSquare          : ImDrawFlags : 1 << 11
ImDrawFlags_AAFill             : ImDrawFlags : 1 << 12
ImDrawFlags_AALines            : ImDrawFlags : 1 << 13
ImDrawFlags_AALineEnds         : ImDrawFlags : 1 << 14
ImDrawFlags_StrokeInside       : ImDrawFlags : 1 << 17
ImDrawFlags_StrokeCenter       : ImDrawFlags : 2 << 17
ImDrawFlags_StrokeCenterBiased : ImDrawFlags : 3 << 17
ImDrawFlags_StrokeOutside      : ImDrawFlags : 4 << 17
ImDrawFlags_StrokeLegacy       : ImDrawFlags : 7 << 17
ImDrawFlags_TextNoPixelSnap    : ImDrawFlags : 1 << 20
ImDrawFlags_RoundMask_         : ImDrawFlags : ImDrawFlags_RoundAll | ImDrawFlags_RoundNone
ImDrawFlags_StrokeMask_        : ImDrawFlags : 0x07 << 17
ImDrawFlags_InvalidMask_       : ImDrawFlags : 0x8000000F

/** ImDrawList: one window's triangles, in commands. */
ImDrawList :: struct {
    cmd_buffer : ImDrawCmd[..],
    idx_buffer : ImDrawIdx[..],
    vtx_buffer : ImDrawVert[..],
    flags      : ImDrawFlags,
    data       : ptr[mut ImDrawListSharedData],
    /** What the next command will have: the clip rectangle, texture and vertex offset in force. */
    cmd_header : ImDrawCmd,
    /** The next vertex's index, from cmd_header.vtx_offset. */
    vtx_current_idx : u32,
    /** _VtxWritePtr and _IdxWritePtr, as positions in the buffers. */
    vtx_write_ptr   : usize,
    idx_write_ptr   : usize,
    clip_rect_stack : ImVec4[..],
    texture_stack   : ImTextureID[..],
    /** The path being built by the Path functions. */
    path : ImVec2[..],
    /** One pixel, in the units drawn in, and its inverse. */
    fringe_scale : f32 = 1,
    inv_fringe_scale : f32 = 1,
    fringe_scale_is_integer : bool = true,
}

/** AddPolyline. */
draw_list_add_polyline :: fn(
    dl : ptr[mut ImDrawList],
    points : ImVec2[],
    col : u32,
    thickness : f32,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    draw_list_add_polyline_internal(dl, points, col, thickness, flags, FLT_MAX)
}

/** PathClear. */
draw_list_path_clear :: fn(dl : ptr[mut ImDrawList]) {
    array_reset(&dl.path)
}

/** PathLineTo. */
draw_list_path_line_to :: fn(dl : ptr[mut ImDrawList], pos : ImVec2) {
    array_add(&dl.path, pos)
}

/** PathFillConvex: fill the path, then clear it. */
draw_list_path_fill_convex :: fn(dl : ptr[mut ImDrawList], col : u32, flags : ImDrawFlags = ImDrawFlags_None) {
    draw_list_add_convex_poly_filled(dl, dl.path, col, flags)
    array_reset(&dl.path)
}

/** PathStroke: stroke the path, then clear it. */
draw_list_path_stroke :: fn(
    dl : ptr[mut ImDrawList],
    col : u32,
    thickness : f32 = 1.0,
    flags : ImDrawFlags = ImDrawFlags_None
) {
    draw_list_add_polyline_internal(dl, dl.path, col, thickness, flags, FLT_MAX)
    array_reset(&dl.path)
}

/** ImDrawData: what to render, the windows' draw lists back to front. */
ImDrawData :: struct {
    valid             : bool,
    cmd_lists         : ptr[ImDrawList][..],
    total_idx_count   : usize,
    total_vtx_count   : usize,
    display_pos       : ImVec2,
    display_size      : ImVec2,
    framebuffer_scale : ImVec2,
}

// [SECTION] Font API (ImFontConfig, ImFontGlyph, ImFontAtlasFlags, ImFontAtlas, ImFontGlyphRangesBuilder, ImFont)

/** ImFontGlyph: where a glyph's quad goes from the pen, and where it is in the atlas. */
ImFontGlyph :: struct {
    /** Whether it has pixels; a space has none. */
    visible : bool,
    /** How far the pen moves past it, in pixels. */
    advance_x : f32,
    /** Its quad, from the pen at the line's top, in pixels. */
    x0 : f32,
    y0 : f32,
    x1 : f32,
    y1 : f32,
    /** Its texels, 0 to 1. */
    u0 : f32,
    v0 : f32,
    u1 : f32,
    v1 : f32,
    /** Its place in the atlas, in pixels, while it's packed. */
    pack_x : usize,
    pack_y : usize,
    pack_w : usize,
    pack_h : usize,
}

/** ImFontAtlas with its one ImFont: the texture, its glyphs, and what the draw lists sample in it. */
ImFontAtlas :: struct {
    /** The texture: one byte of coverage a pixel, rows of width bytes. */
    pixels : u8[..],
    width : usize,
    height : usize,
    /** What the renderer knows it by. */
    texture : ImTextureID = 1,
    tex_uv_white_pixel : ImVec2,
    tex_uv_lines : ImVec4[DRAWLIST_TEX_LINES_COUNT],
    /** The size baked, in pixels: a line's height, as upstream's FontSize. */
    font_size : f32,
    /** Above and below the baseline, in pixels; descent is negative. */
    ascent             : f32,
    descent            : f32,
    glyphs             : ImFontGlyph[GLYPH_COUNT],
    fallback_advance_x : f32,
}
