/**
 * One of each kind of node in the default theme, drawn by the software renderer into gallery.bmp: how a UI is made, run
 * and drawn, with no window.
 */
package gallery

import runtime from "base:runtime"
import io
import os from "std:os"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import ui_retained from "vendor:ui_retained"

WIDTH :: 480
HEIGHT :: 400

/** A plot, in an Immediate node: ImGui's own. */
plot :: fn(g : ptr[mut imgui.ImGuiContext], ui : ptr[mut ui_retained.Ui], node : ui_retained.Handle, user : rawptr) {
    _ = imgui.button(g, "ImGui's own button")
}

/** The gallery's nodes. */
build :: fn(ui : ptr[mut ui_retained.Ui]) -> Result[void, ui_retained.TreeError] {
    grow :: layout.grow()
    main :: ui_retained.add_surface(
        ui,
        "gallery",
        ui_retained.Placement.{x = .Center, y = .Center},
        ui_retained.Spec.{width = layout.fixed(400)}
    )?
    _ = ui_retained.add(ui, main, "title", ui_retained.Spec.{kind = .Label, class = "muted", text = "Settings"})?
    _ = ui_retained.add(
        ui,
        main,
        "about",
        ui_retained.Spec.{
            kind = .Label,
            text = "One of each kind of node. A label wraps to the width its box gives it, as this one does.",
        }
    )?
    _ = ui_retained.add(ui, main, "name", ui_retained.Spec.{kind = .TextInput, text = "Ada", width = grow})?
    _ = ui_retained.add(ui, main, "music", ui_retained.Spec.{kind = .Checkbox, text = "Music", checked = true})?
    _ = ui_retained.add(ui, main, "vsync", ui_retained.Spec.{kind = .Checkbox, text = "Vertical sync"})?
    list :: ui_retained.add(
        ui,
        main,
        "maps",
        ui_retained.Spec.{kind = .Scroll, width = grow, height = layout.fixed(80)}
    )?
    for id in string.["Harbour", "Mill", "Quarry", "Viaduct"] {
        _ = ui_retained.add(ui, list, id, ui_retained.Spec.{kind = .Button, text = id, width = grow})?
    }
    _ = ui_retained.add(
        ui,
        main,
        "own",
        ui_retained.Spec.{kind = .Immediate, width = grow, height = layout.fixed(24), immediate = plot}
    )?
    row :: ui_retained.add(ui, main, "row", ui_retained.Spec.{direction = .Row, width = grow, align_x = .End})?
    _ = ui_retained.add(ui, row, "cancel", ui_retained.Spec.{kind = .Button, text = "Cancel", disabled = true})?
    save :: ui_retained.add(ui, row, "save", ui_retained.Spec.{kind = .Button, text = "Save", class = "primary"})?
    // Over the button, right edges in line
    hint :: ui_retained.add_surface(
        ui,
        "hint",
        ui_retained.Placement.{
            layer = .Front,
            attached = save,
            float = layout.Float.{at_x = .End, at_y = .Start, from_x = .End, from_y = .End, shift_y = -4},
        },
        ui_retained.Spec.{class = "menu"}
    )?
    _ = ui_retained.add(ui, hint, "text", ui_retained.Spec.{kind = .Label, text = "Attached to its button"})?
    return .Ok
}

/** A 32-bit BMP of the target, top row first. */
write_bmp :: fn(target : ptr[imgui_impl_cpu.Target], path : string) -> bool {
    file : u8[..]
    defer runtime.array_free(&file)
    put32 :: fn(into : ptr[mut u8[..]], value : u32) {
        for shift in u32.[0, 8, 16, 24] {
            runtime.array_add(into, cast[u8]((value >> shift) & 0xFF))
        }
    }
    bytes :: cast[u32](target.pixels.count)
    runtime.array_add(&file, 'B')
    runtime.array_add(&file, 'M')
    // Sizes, then a negative height, which puts the top row first
    header :: u32.[
        54 + bytes, 0, 54, 40, cast[u32](target.width), bit_cast[u32](-cast[i32](target.height)), 1 | (32 << 16), 0,
        bytes, 2835, 2835, 0, 0
    ]
    for value in header {
        put32(&file, value)
    }
    for byte in target.pixels {
        runtime.array_add(&file, byte)
    }
    return os.write_entire_file(path, string_of_bytes(file)) == null
}

main :: fn() {
    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    renderer : imgui_impl_cpu.Renderer
    imgui_impl_cpu.init(&renderer, &g.io)
    defer imgui_impl_cpu.shutdown(&renderer, &g.io, &g.platform_io)
    g.io.ini_filename = ""
    g.io.display_size = f32.[WIDTH, HEIGHT]
    ui := ui_retained.make()
    defer ui_retained.free_ui(&ui)
    match build(&ui) {
        case Ok => {}
        case Error => io.println("the gallery wasn't made")
    }
    target : imgui_impl_cpu.Target
    defer imgui_impl_cpu.free_target(&target)
    for each in 0..<3 {
        g.io.delta_time = 1.0 / 60.0
        imgui.new_frame(g)
        ui_retained.frame(&ui, g)
        imgui.render(g)
        match imgui.get_draw_data(g) {
            case Some(draw_data) => {
                imgui_impl_cpu.target_clear(&target, WIDTH, HEIGHT, imgui.im_col32(60, 70, 80, 255))
                imgui_impl_cpu.update_textures(&renderer, draw_data)
                imgui_impl_cpu.render_draw_data(&target, &renderer, draw_data)
            }
            case None => {}
        }
    }
    io.println(if write_bmp(&target, "gallery.bmp") { "wrote gallery.bmp" } else { "couldn't write gallery.bmp" })
}
