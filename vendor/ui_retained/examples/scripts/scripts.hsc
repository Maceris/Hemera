/**
 * A conversation written in Lua: smithy.lua says what's said and waits for the answers, and for the days a sword takes;
 * smithy.kdl shows it, over this program's data. With no window, the program plays the visitor itself, prints what's
 * said, and draws the end of it into scripts.bmp.
 *
 * Run it in its folder, where the files are. A program with a window calls the two polls each frame, and its UI and
 * scripts follow the files as they're edited.
 */
package scripts_example

import runtime from "base:runtime"
import io
import os from "std:os"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"
import ui_retained_markup_watch as markup_watch from "vendor:ui_retained/markup/watch"
import ui_retained_scripts from "vendor:ui_retained/scripts"
import ui_retained_scripts_watch as scripts_watch from "vendor:ui_retained/scripts/watch"

WIDTH :: 480
HEIGHT :: 260

Answer :: struct {
    id : string,
    text : string,
}

/** What smithy.kdl shows and smithy.lua reads. */
Smithy :: struct {
    gold    : i32    = 45,
    today   : i32    = 1,
    day     : string = "Monday",
    answers : Answer[..],
    swords  : i32,
}

/** The program's state. */
App :: struct {
    ui      : ui_retained.Ui,
    actions : ui_retained.Actions,
    smithy  : Smithy,
    scripts : ptr[mut ui_retained_scripts.Scripts]?,
}

app_of :: fn(data : rawptr) -> ptr[mut App] {
    return cast[ptr[mut App]](data)
}

/** talk.offer: an answer the visitor can give. */
offer :: fn(call : ptr[mut ui_retained.Call], params : ptr[Answer]) -> ui_retained.ActionError? {
    // Kept until it's answered; the parameters are only good for the call
    kept :: Answer.{id = ui_retained.copy_text(params.id), text = ui_retained.copy_text(params.text)}
    runtime.array_add(&app_of(call.app).smithy.answers, kept)
    return null
}

clear_answers :: fn(app : ptr[mut App]) {
    for &answer in app.smithy.answers {
        ui_retained.free_text(answer.id)
        ui_retained.free_text(answer.text)
    }
    runtime.array_reset(&app.smithy.answers)
}

Named :: struct {
    id : string,
}

/** talk.answer: gives the script its answer, under the name it waits for. */
answer :: fn(call : ptr[mut ui_retained.Call], params : ptr[Named]) -> ui_retained.ActionError? {
    app :: app_of(call.app)
    match app.scripts {
        case Some(scripts) => _ = ui_retained_scripts.post(scripts, "answered", params.id)
        case None => {}
    }
    clear_answers(app)
    return null
}

Price :: struct {
    gold : i32,
}

/** smithy.pay: fails without the gold. */
pay :: fn(call : ptr[mut ui_retained.Call], params : ptr[Price]) -> ui_retained.ActionError? {
    smithy :: &app_of(call.app).smithy
    if params.gold > smithy.gold {
        return ui_retained.action_error("% gold is more than %", params.gold, smithy.gold)
    }
    smithy.gold -= params.gold
    return null
}

/** smithy.give: a sword is the only thing there is. */
hand_over :: fn(call : ptr[mut ui_retained.Call], params : ptr[Named]) -> ui_retained.ActionError? {
    app_of(call.app).smithy.swords += 1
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
    app :: new(App)
    app.actions.app = app
    app.ui = ui_retained.make(&app.actions)
    _ = ui_retained.register(&app.actions, "talk.offer", offer)
    _ = ui_retained.register(&app.actions, "talk.answer", answer)
    _ = ui_retained.register(&app.actions, "smithy.pay", pay)
    _ = ui_retained.register(&app.actions, "smithy.give", hand_over)
    scripts :: ui_retained_scripts.make(&app.ui, &app.smithy) or_return 1
    app.scripts = scripts
    markup :: ui_retained_markup.make(&app.ui, &app.smithy, "smithy.kdl")
    ui_retained_scripts.connect(scripts, markup)
    // The scripts' files first, so the markup finds them
    lua_files := scripts_watch.make(scripts)
    scripts_watch.add(&lua_files, "smithy.lua", "smithy.lua")
    kdl_files := markup_watch.Files.{markup = markup, markup_path = "smithy.kdl", theme_path = "theme.kdl"}

    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    renderer : imgui_impl_cpu.Renderer
    imgui_impl_cpu.init(&renderer, &g.io)
    defer imgui_impl_cpu.shutdown(&renderer, &g.io, &g.platform_io)
    g.io.ini_filename = ""
    g.io.display_size = f32.[WIDTH, HEIGHT]
    target : imgui_impl_cpu.Target
    defer imgui_impl_cpu.free_target(&target)
    // The visitor's answers, and then the days
    buttons :: string.["smithy//answer.price", "smithy//answer.back", "smithy//answer.sword", "", "", ""]
    days :: string.["Tuesday", "Wednesday", "Thursday"]
    for turn in 0..=buttons.count {
        for each in 0..<4 {
            _ = scripts_watch.poll(&lua_files)
            if markup_watch.poll(&kdl_files) == .Wrong {
                ui_retained_markup.log_issues(markup)
            }
            ui_retained_markup.refresh(markup)
            g.io.delta_time = 1.0 / 60.0
            imgui.new_frame(g)
            ui_retained.frame(&app.ui, g)
            ui_retained_scripts.update(scripts, g.io.delta_time)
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
        said :: ui_retained.find(&app.ui, "smithy//said")
        if said.count == 0 {
            io.println("smithy.kdl wasn't loaded: run this in its folder")
            return 1
        }
        io.printf("Smith: %\n", ui_retained.text_of(&app.ui, said.node))
        if turn >= buttons.count {
            break
        }
        if buttons[turn].count > 0 {
            button :: ui_retained.find(&app.ui, buttons[turn]).node
            io.printf("You:   %\n", ui_retained.text_of(&app.ui, button))
            // What a click on it does, in the next frame
            ui_retained.emit(&app.ui, button, .Clicked)
        }
        else if turn >= 3 && turn - 3 < days.count {
            app.smithy.today += 1
            app.smithy.day = days[turn - 3]
            io.printf("-- %\n", app.smithy.day)
            _ = ui_retained_scripts.post(scripts, "dawn", app.smithy.today)
        }
    }
    io.println(if write_bmp(&target, "scripts.bmp") { "wrote scripts.bmp" } else { "couldn't write scripts.bmp" })
    clear_answers(app)
    scripts_watch.free_files(&lua_files)
    ui_retained_markup.free_markup(markup)
    ui_retained_scripts.free_scripts(scripts)
    ui_retained.free_ui(&app.ui)
    ui_retained.free_actions(&app.actions)
    return 0
}
