/**
 * A UI from files: shop.kdl says what's in it, over this program's own data, and theme.kdl how it looks. It's drawn by
 * the software renderer into markup.bmp, with no window; a program with one calls poll each frame, and its UI follows
 * the files as they're edited.
 *
 * Run it in its folder, where the files are.
 */
package markup_example

import runtime from "base:runtime"
import io
import os from "std:os"
import strings from "std:strings"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"
import ui_retained_markup_watch as watch from "vendor:ui_retained/markup/watch"

WIDTH :: 480
HEIGHT :: 420

Tool :: struct {
    id    : string,
    name  : string,
    about : string,
    price : f32,
}

/** What shop.kdl shows. */
Shop :: struct {
    keeper : string = "Ada",
    gold   : f32    = 12.5,
    tools  : Tool[..],
    stock  : i32    = 5,
    sold   : i32,
    bell   : bool   = true,
    open   : bool   = true,
}

Buy :: struct {
    id : string,
}

/** Sells a tool: out of the list, so its row goes. */
buy :: fn(call : ptr[mut ui_retained.Call], params : ptr[Buy]) -> ui_retained.ActionError? {
    shop :: cast[ptr[mut Shop]](call.app)
    for &tool, i in shop.tools {
        if strings.equal(tool.id, params.id) {
            if tool.price > shop.gold {
                return ui_retained.action_error("% costs % gold", tool.name, tool.price)
            }
            shop.gold -= tool.price
            shop.sold += 1
            runtime.array_remove(&shop.tools, i)
            return null
        }
    }
    return ui_retained.action_error("there's no % here", params.id)
}

Bell :: struct {
    on : bool,
}

set_bell :: fn(call : ptr[mut ui_retained.Call], params : ptr[Bell]) -> ui_retained.ActionError? {
    cast[ptr[mut Shop]](call.app).bell = params.on
    return null
}

Rename :: struct {
    name : string,
}

rename :: fn(call : ptr[mut ui_retained.Call], params : ptr[Rename]) -> ui_retained.ActionError? {
    // Kept for the program's life; the parameter's only good for the call
    cast[ptr[mut Shop]](call.app).keeper = ui_retained.copy_text(params.name)
    return null
}

Close :: struct {}

close :: fn(call : ptr[mut ui_retained.Call], params : ptr[Close]) -> ui_retained.ActionError? {
    cast[ptr[mut Shop]](call.app).open = false
    return null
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

main :: fn() -> int {
    shop :: new(Shop)
    for tool in Tool.[
        Tool.{id = "hammer", name = "Hammer", about = "For nails", price = 4},
        Tool.{id = "saw", name = "Saw", about = "For planks", price = 7.25},
        Tool.{id = "lathe", name = "Lathe", about = "For legs of chairs", price = 85}
    ] {
        runtime.array_add(&shop.tools, tool)
    }
    shop.sold = 2
    actions :: new(ui_retained.Actions)
    actions.app = shop
    _ = ui_retained.register(actions, "shop.buy", buy)
    _ = ui_retained.register(actions, "shop.bell", set_bell)
    _ = ui_retained.register(actions, "shop.rename", rename)
    _ = ui_retained.register(actions, "shop.close", close)
    ui :: new(ui_retained.Ui)
    ui^ = ui_retained.make(actions)
    markup :: ui_retained_markup.make(ui, shop, "shop.kdl")
    files := watch.Files.{markup = markup, markup_path = "shop.kdl", theme_path = "theme.kdl"}

    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    renderer : imgui_impl_cpu.Renderer
    imgui_impl_cpu.init(&renderer, &g.io)
    defer imgui_impl_cpu.shutdown(&renderer, &g.io, &g.platform_io)
    g.io.ini_filename = ""
    g.io.display_size = f32.[WIDTH, HEIGHT]
    target : imgui_impl_cpu.Target
    defer imgui_impl_cpu.free_target(&target)
    for each in 0..<3 {
        if watch.poll(&files) == .Wrong {
            ui_retained_markup.log_issues(markup)
        }
        ui_retained_markup.refresh(markup)
        g.io.delta_time = 1.0 / 60.0
        imgui.new_frame(g)
        ui_retained.frame(ui, g)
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
    if ui_retained.find(ui, "shop").count == 0 {
        io.println("shop.kdl wasn't loaded: run this in its folder")
        return 1
    }
    io.println(if write_bmp(&target, "markup.bmp") { "wrote markup.bmp" } else { "couldn't write markup.bmp" })
    ui_retained_markup.free_markup(markup)
    ui_retained.free_ui(ui)
    ui_retained.free_actions(actions)
    return 0
}
