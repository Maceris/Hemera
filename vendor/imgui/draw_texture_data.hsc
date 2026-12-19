package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImTextureData
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_TEXTURE_DATA_PORTED :: false

// [SECTION] ImTextureData

im_texture_data_get_format_bytes_per_pixel :: fn(format : ImTextureFormat) -> i32 {
    not_ported("ImTextureDataGetFormatBytesPerPixel isn't ported")
}

im_texture_data_get_status_name :: fn(status : ImTextureStatus) -> string {
    not_ported("ImTextureDataGetStatusName isn't ported")
}

im_texture_data_get_format_name :: fn(format : ImTextureFormat) -> string {
    not_ported("ImTextureDataGetFormatName isn't ported")
}

texture_data_create :: fn(
    g : ptr[mut ImGuiContext],
    texture_data : ptr[mut ImTextureData],
    format : ImTextureFormat,
    w : i32,
    h : i32
) {
    not_ported("ImTextureData::Create isn't ported")
}

texture_data_destroy_pixels :: fn(g : ptr[mut ImGuiContext], texture_data : ptr[mut ImTextureData]) {
    not_ported("ImTextureData::DestroyPixels isn't ported")
}
