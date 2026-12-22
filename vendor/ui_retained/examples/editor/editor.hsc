/**
 * An editor's window from files: editor.kdl says what's in it, with a menu and a dialog that are templates from
 * controls.kdl. The menus, the documents and the layers are this program's data; the documents and tools are windows,
 * which a user would dock where they like. It's drawn by the software renderer, with no window: with a menu open into
 * menu.bmp, and with a dialog into dialog.bmp.
 *
 * Run it in its folder, where the files are.
 */
package editor_example

import runtime from "base:runtime"
import io
import os from "std:os"
import strings from "std:strings"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"
import ui_retained_markup_watch as watch from "vendor:ui_retained/markup/watch"

WIDTH :: 960
HEIGHT :: 600

MenuItem :: struct {
    name : string,
    /** The action it runs, whose parameters all have defaults. */
    action : string,
}

Menu :: struct {
    name : string,
    items : MenuItem[..],
}

Document :: struct {
    name : string,
    text : string,
}

Layer :: struct {
    name : string,
    shown : bool = true,
}

/** What editor.kdl shows. */
Editor :: struct {
    menus     : Menu[..],
    documents : Document[..],
    layers    : Layer[..],
    log       : string[..],
    about     : bool,
}

Nothing :: struct {}

new_document :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    editor :: cast[ptr[mut Editor]](call.app)
    for document in editor.documents {
        if strings.equal(document.name, "Untitled") {
            return ui_retained.action_error("there's an Untitled already")
        }
    }
    runtime.array_add(&editor.documents, Document.{name = "Untitled", text = "Nothing yet."})
    runtime.array_add(&editor.log, "Made Untitled")
    return null
}

About :: struct {
    shown : bool = true,
}

show_about :: fn(call : ptr[mut ui_retained.Call], params : ptr[About]) -> ui_retained.ActionError? {
    cast[ptr[mut Editor]](call.app).about = params.shown
    return null
}

ShowLayer :: struct {
    name : string,
    shown : bool,
}

show_layer :: fn(call : ptr[mut ui_retained.Call], params : ptr[ShowLayer]) -> ui_retained.ActionError? {
    for &layer in cast[ptr[mut Editor]](call.app).layers {
        if strings.equal(layer.name, params.name) {
            layer.shown = params.shown
            return null
        }
    }
    return ui_retained.action_error("there's no layer %", params.name)
}

/** The program's data. */
make_editor :: fn() -> ptr[mut Editor] {
    editor :: new(Editor)
    file := Menu.{name = "File"}
    runtime.array_add(&file.items, MenuItem.{name = "New document", action = "document.new"})
    runtime.array_add(&editor.menus, file)
    help := Menu.{name = "Help"}
    runtime.array_add(&help.items, MenuItem.{name = "About", action = "app.about"})
    runtime.array_add(&help.items, MenuItem.{name = "Reset layout", action = "dock.reset"})
    runtime.array_add(&editor.menus, help)
    runtime.array_add(&editor.documents, Document.{name = "Harbour", text = "Ships come in at the north quay."})
    runtime.array_add(&editor.documents, Document.{name = "Mill", text = "The wheel turns when the sluice is open."})
    runtime.array_add(&editor.layers, Layer.{name = "Buildings"})
    runtime.array_add(&editor.layers, Layer.{name = "Water"})
    runtime.array_add(&editor.layers, Layer.{name = "Notes", shown = false})
    runtime.array_add(&editor.log, "Opened Harbour")
    runtime.array_add(&editor.log, "Opened Mill")
    return editor
}

/** A 32-bit BMP of the target, top row first. */
write_bmp :: fn(target : ptr[imgui_impl_cpu.Target], path : string) -> bool {
    file : u8[..]
    defer runtime.array_free(&file)
    bytes :: cast[u32](target.pixels.count)
    runtime.array_add(&file, 'B')
    runtime.array_add(&file, 'M')
    // Sizes, then a negative height, which puts the top row first
    header :: u32.[
        54 + bytes, 0, 54, 40, cast[u32](target.width), bit_cast[u32](-cast[i32](target.height)), 1 | (32 << 16), 0,
        bytes, 2835, 2835, 0, 0
    ]
    for value in header {
        for shift in u32.[0, 8, 16, 24] {
            runtime.array_add(&file, cast[u8]((value >> shift) & 0xFF))
        }
    }
    for byte in target.pixels {
        runtime.array_add(&file, byte)
    }
    return os.write_entire_file(path, string_of_bytes(file)) == null
}

main :: fn() -> int {
    editor :: make_editor()
    actions :: new(ui_retained.Actions)
    actions.app = editor
    _ = ui_retained.register_surface_actions(actions)
    _ = ui_retained.register(actions, "document.new", new_document)
    _ = ui_retained.register(actions, "app.about", show_about)
    _ = ui_retained.register(actions, "layer.show", show_layer)
    ui :: new(ui_retained.Ui)
    ui^ = ui_retained.make(actions)
    markup :: ui_retained_markup.make(ui, editor, "editor.kdl")
    files :: watch.make(markup, "editor.kdl", "theme.kdl")

    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    renderer : imgui_impl_cpu.Renderer
    imgui_impl_cpu.init(&renderer, &g.io)
    defer imgui_impl_cpu.shutdown(&renderer, &g.io, &g.platform_io)
    // A program with a window would keep the user's layout there
    g.io.ini_filename = ""
    g.io.config_flags |= imgui.ImGuiConfigFlags_DockingEnable
    g.io.display_size = f32.[WIDTH, HEIGHT]
    target : imgui_impl_cpu.Target
    defer imgui_impl_cpu.free_target(&target)
    wrote := true
    for each in 0..<16 {
        if watch.poll(files) == .Wrong {
            ui_retained_markup.log_issues(markup)
        }
        // What a user would click
        if each == 4 {
            _ = ui_retained.set_hidden(ui, ui_retained.find(ui, "main.row-1.button-1.Help.menu").node, false)
        }
        if each == 8 {
            wrote = write_bmp(&target, "menu.bmp") && wrote
            _ = ui_retained.set_hidden(ui, ui_retained.find(ui, "main.row-1.button-1.Help.menu").node, true)
            editor.about = true
        }
        ui_retained_markup.refresh(markup)
        g.io.delta_time = 1.0 / 60.0
        imgui.new_frame(g)
        ui_retained.frame(ui, g)
        imgui.render(g)
        match imgui.get_draw_data(g) {
            case Some(draw_data) => {
                imgui_impl_cpu.target_clear(&target, WIDTH, HEIGHT, imgui.im_col32(20, 22, 26, 255))
                imgui_impl_cpu.update_textures(&renderer, draw_data)
                imgui_impl_cpu.render_draw_data(&target, &renderer, draw_data)
            }
            case None => {}
        }
    }
    if ui_retained.find(ui, "main").count == 0 {
        io.println("editor.kdl wasn't loaded: run this in its folder")
        return 1
    }
    wrote = write_bmp(&target, "dialog.bmp") && wrote
    io.println(if wrote { "wrote menu.bmp and dialog.bmp" } else { "couldn't write menu.bmp and dialog.bmp" })
    watch.free_files(files)
    ui_retained_markup.free_markup(markup)
    ui_retained.free_ui(ui)
    ui_retained.free_actions(actions)
    return 0
}
