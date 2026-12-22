/**
 * An editor's window from files: editor.kdl says what's in it, with a menu and a dialog that are templates from
 * controls.kdl. The menus, the documents and the layers are this program's data; the documents and tools are windows,
 * which a user would dock where they like. It's drawn by the software renderer, with no window: with a menu open into
 * menu.png, with a dialog into dialog.png, and with the tools over it, the inspector into inspector.png, the command
 * palette into palette.png and the screen that changes its keys, which are keys.kdl's, into keys.png. In a program with
 * a window F12, Ctrl+Shift+P and F2 open those.
 *
 * Run it in its folder, where the files are.
 */
package editor_example

import runtime from "base:runtime"
import png from "std:encoding/png"
import io
import os from "std:os"
import strings from "std:strings"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import ui_retained from "vendor:ui_retained"
import ui_retained_bindings from "vendor:ui_retained/bindings"
import ui_retained_bindings_screen from "vendor:ui_retained/bindings/screen"
import ui_retained_inspector from "vendor:ui_retained/inspector"
import ui_retained_markup from "vendor:ui_retained/markup"
import ui_retained_markup_watch as watch from "vendor:ui_retained/markup/watch"
import ui_retained_palette from "vendor:ui_retained/palette"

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
    /** The screen that changes its keys. */
    keys : ptr[mut ui_retained_bindings_screen.Screen]?,
}

/** The files, checked as this is compiled: a name in them that isn't one of the program's fails the build. */
FILES :: ui_retained_markup.EmbeddedFile.[
    .{name = "editor.kdl", data = #file_data("editor.kdl")},
    .{name = "controls.kdl", data = #file_data("controls.kdl")},
    .{name = "theme.kdl", data = #file_data("theme.kdl")}
]
#run ui_retained_markup.check[Editor](FILES, "editor.kdl", "theme.kdl", set_up)

/** The keys, checked likewise. */
KEYS :: #file_data("keys.kdl")
#run ui_retained_bindings.check(KEYS, "keys.kdl", set_up)

/** Give the markup what it names. */
set_up :: fn(actions : ptr[mut ui_retained.Actions], markup : ptr[mut ui_retained_markup.Markup]) {
    _ = ui_retained.register_surface_actions(actions)
    _ = ui_retained.register(actions, "document.new", new_document)
    _ = ui_retained.register(actions, "app.about", show_about)
    _ = ui_retained.register(actions, "app.keys", show_keys)
    _ = ui_retained.register(actions, "layer.show", show_layer)
    _ = ui_retained.describe(actions, "document.new", "Makes a document called Untitled.")
    _ = ui_retained.describe(actions, "app.about", "Shows what this is, or stops showing it.")
    _ = ui_retained.describe(actions, "app.keys", "Shows the keys, to change them.")
    _ = ui_retained.describe(actions, "layer.show", "Shows a layer, or hides it.")
    _ = ui_retained.describe(actions, "dock.reset", "Puts every window back where it started.")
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

show_keys :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    ui_retained_bindings_screen.open(cast[ptr[mut Editor]](call.app).keys or_return null)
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
    runtime.array_add(&help.items, MenuItem.{name = "Keys", action = "app.keys"})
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

/** Write the target as a PNG; whether it was. */
write_png :: fn(target : ptr[imgui_impl_cpu.Target], path : string) -> bool {
    pixels : u8[..]
    defer runtime.array_free(&pixels)
    for at in cast[usize](0)..<target.width * target.height {
        // Blue, green, red
        for from in usize.[at * 4 + 2, at * 4 + 1, at * 4] {
            runtime.array_add(&pixels, if from < target.pixels.count { target.pixels[from] } else { 0 })
        }
        runtime.array_add(&pixels, 255)
    }
    file : u8[..]
    defer runtime.array_free(&file)
    return png.encode(&file, pixels, target.width, target.height)
        && os.write_entire_file(path, string_of_bytes(file)) == null
}

main :: fn() -> int {
    editor :: make_editor()
    actions :: new(ui_retained.Actions)
    actions.app = editor
    ui :: new(ui_retained.Ui)
    ui^ = ui_retained.make(actions)
    markup :: ui_retained_markup.make(ui, editor, "editor.kdl")
    set_up(actions, markup)
    files :: watch.make(markup, "editor.kdl", "theme.kdl")
    inspector :: ui_retained_inspector.make(ui)
    ui_retained_inspector.add_markup(inspector, markup)
    palette :: ui_retained_palette.make(ui)
    /*
     * What the player changes would be read from a file of theirs here, and saved after a frame it's changed in:
     * vendor:ui_retained/bindings/files
     */
    bindings :: ui_retained_bindings.make(ui)
    _ = ui_retained_bindings.load(bindings, string_of_bytes(KEYS))
    keys :: ui_retained_bindings_screen.make(bindings)
    editor.keys = keys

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
    for each in 0..<30 {
        if watch.poll(files) == .Wrong {
            ui_retained_markup.log_issues(markup)
        }
        // What a user would click
        if each == 4 {
            _ = ui_retained.set_hidden(ui, ui_retained.find(ui, "main.row-1.button-1.Help.menu").node, false)
        }
        if each == 8 {
            wrote = write_png(&target, "menu.png") && wrote
            _ = ui_retained.set_hidden(ui, ui_retained.find(ui, "main.row-1.button-1.Help.menu").node, true)
            editor.about = true
        }
        if each == 12 {
            wrote = write_png(&target, "dialog.png") && wrote
            editor.about = false
            inspector.view.open = true
            ui_retained_inspector.select(inspector, ui_retained.find(ui, "main//reset").node)
        }
        if each == 18 {
            wrote = write_png(&target, "inspector.png") && wrote
            inspector.view.open = false
            ui_retained_palette.open(palette)
        }
        if each == 24 {
            wrote = write_png(&target, "palette.png") && wrote
            ui_retained_palette.close(palette)
            imgui.io_add_key_event(&g.io, .F2, true)
        }
        ui_retained_markup.refresh(markup)
        g.io.delta_time = 1.0 / 60.0
        imgui.new_frame(g)
        ui_retained.frame(ui, g)
        ui_retained_bindings.update(bindings, g)
        ui_retained_bindings_screen.frame(keys, g)
        ui_retained_inspector.frame(inspector, g)
        ui_retained_palette.frame(palette, g)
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
    wrote = write_png(&target, "keys.png") && wrote
    io.println(
        if wrote {
            "wrote menu.png, dialog.png, inspector.png, palette.png and keys.png"
        }
        else {
            "couldn't write them all"
        }
    )
    ui_retained_bindings_screen.free_screen(keys)
    ui_retained_bindings.free_bindings(bindings)
    ui_retained_palette.free_palette(palette)
    ui_retained_inspector.free_inspector(inspector)
    watch.free_files(files)
    ui_retained_markup.free_markup(markup)
    ui_retained.free_ui(ui)
    ui_retained.free_actions(actions)
    return 0
}
