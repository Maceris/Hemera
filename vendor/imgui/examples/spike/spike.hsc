package spike

import io
import os from "std:os"
import strings from "std:strings"
import time from "std:time"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"

/*
 * The spike's demo: two windows, drawn by the CPU backend into an image, written as spike.bmp. The mouse is driven
 * through a few frames: it clicks the button twice, then rests over it, so the last frame shows it hovered.
 */

SANS :: #file_data("../../../../apps/compiler/test/back_end/fonts/NotoSans-Regular.ttf")
WIDTH :: 560
HEIGHT :: 300

/** A frame of the demo, the mouse where asked; gives back where the button is. */
frame :: fn(g : ptr[mut imgui.ImGuiContext], mouse : imgui.ImVec2, down : bool, clicks : ptr[mut i32]) -> imgui.ImRect {
    imgui.io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    imgui.io_add_mouse_button_event(&g.io, 0, down)
    imgui.new_frame(g)
    button_rect := imgui.ImRect.{}

    imgui.set_next_window_pos(g, f32.[20, 20], imgui.ImGuiCond.FirstUseEver)
    if imgui.begin(g, "Dear ImGui, in Hemera") {
        imgui.text_unformatted(g, "Begin, End, Text, Button and SameLine,")
        imgui.text_unformatted(g, "tessellated as upstream's ImDrawList does.")
        if imgui.button(g, "Click me") {
            clicks^ += 1
        }
        button_rect = g.last_item_data.rect
        imgui.same_line(g)
        label :: strings.format("clicked % times", clicks^) or_else ""
        defer strings.free_string(label)
        imgui.text_unformatted(g, label)
        _ = imgui.button(g, "A wide button", f32.[-1, 0])
    }
    imgui.end(g)

    imgui.set_next_window_pos(g, f32.[300, 150], imgui.ImGuiCond.FirstUseEver)
    if imgui.begin(g, "Another window###second") {
        imgui.text_unformatted(g, "Rounded corners: AddRect,")
        imgui.text_unformatted(g, "AddRectFilled, PathArcToFast.")
        _ = imgui.button(g, "OK")
        imgui.same_line(g)
        _ = imgui.button(g, "Cancel")
    }
    imgui.end(g)

    imgui.render(g)
    return button_rect
}

/** A 32-bit BMP of the target, top row first. */
bmp_of :: fn(target : ptr[imgui_impl_cpu.Target], into : ptr[mut u8[..]]) {
    put32 :: fn(into : ptr[mut u8[..]], value : u32) {
        array_add(into, cast[u8](value & 0xFF))
        array_add(into, cast[u8]((value >> 8) & 0xFF))
        array_add(into, cast[u8]((value >> 16) & 0xFF))
        array_add(into, cast[u8](value >> 24))
    }
    pixel_bytes :: cast[u32](target.pixels.count)
    array_add(into, 'B')
    array_add(into, 'M')
    put32(into, 54 + pixel_bytes)
    put32(into, 0)
    put32(into, 54)
    put32(into, 40)
    put32(into, cast[u32](target.width))
    // Negative: rows top to bottom
    put32(into, bit_cast[u32](-cast[i32](target.height)))
    put32(into, 1 | (32 << 16))
    put32(into, 0)
    put32(into, pixel_bytes)
    put32(into, 2835)
    put32(into, 2835)
    put32(into, 0)
    put32(into, 0)
    for byte in target.pixels {
        array_add(into, byte)
    }
}

main :: fn() {
    atlas :: new(imgui.ImFontAtlas)
    if !imgui.font_atlas_build(atlas, SANS[0..<SANS.count], 16) {
        println("the font didn't bake")
        return void
    }
    write_atlas(atlas)
    g :: imgui.create_context(atlas)
    g.style.window_rounding = 6
    g.style.frame_rounding = 3
    g.io.display_size = f32.[WIDTH, HEIGHT]
    clicks : i32 = 0
    away :: f32.[WIDTH - 1, HEIGHT - 1]

    // Two frames to measure and show the windows, then two clicks, then the mouse resting on the button
    _ = frame(g, away, false, &clicks)
    b := frame(g, away, false, &clicks)
    centre :: (b.min + b.max) * 0.5
    for click in 0..<2 {
        _ = frame(g, centre, false, &clicks)
        _ = frame(g, centre, true, &clicks)
        _ = frame(g, centre, false, &clicks)
    }
    _ = frame(g, centre, false, &clicks)

    // How long a frame takes to build, and to rasterize
    frames :: 2000
    start :: time.monotonic()
    for each in 0..<frames {
        _ = frame(g, centre, false, &clicks)
    }
    built :: time.monotonic()
    target :: new(imgui_impl_cpu.Target)
    imgui_impl_cpu.target_clear(target, WIDTH, HEIGHT, imgui.im_col32(115, 140, 153, 255))
    draw_data :: imgui.get_draw_data(g) or_else compute[ptr[mut imgui.ImDrawData]] {
            println("render left no draw data")
            return void
        }
    imgui_impl_cpu.render_draw_data(target, atlas, draw_data)
    rastered :: time.monotonic()
    println(
        strings.format(
            "a frame built in % ns; the last rasterized in % us",
            (built - start) / frames,
            (rastered - built) / 1000
        )
            or_else ""
    )
    file : u8[..]
    bmp_of(target, &file)
    if os.write_entire_file("spike.bmp", string_of_bytes(file)) != null {
        println("couldn't write spike.bmp")
    }
    println(
        strings.format(
            "clicks: %, lists: %, vertices: %, indexes: %",
            clicks,
            draw_data.cmd_lists.count,
            draw_data.total_vtx_count,
            draw_data.total_idx_count
        )
            or_else ""
    )

    array_free(&file)
    imgui_impl_cpu.free_target(target)
    free(target)
    imgui.destroy_context(g)
    imgui.free_font_atlas(atlas)
    free(atlas)
}

/** The atlas as a grey image, to look at. */
write_atlas :: fn(atlas : ptr[imgui.ImFontAtlas]) {
    target :: new(imgui_impl_cpu.Target)
    imgui_impl_cpu.target_clear(target, atlas.width, atlas.height, 0)
    pixels : mut u8[] = target.pixels
    for value, at in atlas.pixels {
        base :: at * 4
        if base < pixels.count && base + 2 < pixels.count {
            pixels[base] = value
            pixels[base + 1] = value
            pixels[base + 2] = value
        }
    }
    file : u8[..]
    bmp_of(target, &file)
    _ = os.write_entire_file("atlas.bmp", string_of_bytes(file))
    array_free(&file)
    imgui_impl_cpu.free_target(target)
    free(target)
}
