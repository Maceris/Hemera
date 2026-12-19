package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImTextureData.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_TEXTURE_DATA_PORTED :: true

// [SECTION] ImTextureData

/** The bytes a pixel of the format takes: 1 for Alpha8, 4 for RGBA32. */
im_texture_data_get_format_bytes_per_pixel :: fn(format : ImTextureFormat) -> i32 {
    switch format {
        case .Alpha8: return 1
        case .RGBA32: return 4
    }
    assert(false, "ImTextureDataGetFormatBytesPerPixel: an unknown format")
    return 0
}

/** The status's name, as upstream spells it without its prefix ("WantCreate"); "N/A" for none of them. */
im_texture_data_get_status_name :: fn(status : ImTextureStatus) -> string {
    switch status {
        case .OK: return "OK"
        case .Destroyed: return "Destroyed"
        case .WantCreate: return "WantCreate"
        case .WantUpdates: return "WantUpdates"
        case .WantDestroy: return "WantDestroy"
    }
    return "N/A"
}

/** The format's name without its prefix ("Alpha8", "RGBA32"); "N/A" for neither. */
im_texture_data_get_format_name :: fn(format : ImTextureFormat) -> string {
    switch format {
        case .Alpha8: return "Alpha8"
        case .RGBA32: return "RGBA32"
    }
    return "N/A"
}

/**
 * Create: new pixels, all zero, w by h of the format, and the texture marked WantCreate.
 *
 * @param texture_data Destroyed: a texture the backend still has must be destroyed first.
 * @param w The width in pixels, above 0.
 * @param h The height in pixels, above 0.
 */
texture_data_create :: fn(texture_data : ptr[mut ImTextureData], format : ImTextureFormat, w : i32, h : i32) {
    assert(texture_data.status == .Destroyed, "ImTextureData::Create: the texture isn't destroyed")
    texture_data_destroy_pixels(texture_data)
    texture_data.format = format
    texture_data.status = .WantCreate
    texture_data.width = w
    texture_data.height = h
    texture_data.bytes_per_pixel = im_texture_data_get_format_bytes_per_pixel(format)
    texture_data.use_colors = false
    // Upstream's IM_ALLOC then memset: array_resize gives zeroed bytes
    runtime.array_resize(&texture_data.pixels, cast[usize](w * h * texture_data.bytes_per_pixel))
    assert(texture_data.pixels.count != 0, "ImTextureData::Create: no pixels")
    texture_data.used_rect = ImTextureRect.{x = 0, y = 0, w = 0, h = 0}
    texture_data.update_rect = ImTextureRect.{x = 0xFFFF, y = 0xFFFF, w = 0, h = 0}
}

/** DestroyPixels: the CPU copy of the pixels given back; the backend's texture isn't touched. */
texture_data_destroy_pixels :: fn(texture_data : ptr[mut ImTextureData]) {
    runtime.array_free(&texture_data.pixels)
    texture_data.use_colors = false
}

/** ~ImTextureData: its pixels and its queued updates given back. */
free_texture_data :: fn(texture_data : ptr[mut ImTextureData]) {
    texture_data_destroy_pixels(texture_data)
    runtime.array_free(&texture_data.updates)
}
