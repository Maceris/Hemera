package ui_retained_bindings_screen

import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"
import ui_retained_bindings from "vendor:ui_retained/bindings"
import ui_retained_markup from "vendor:ui_retained/markup"

/** What the screen shows: screen.kdl's data. */
Shown :: struct {
    open : bool,
    /** Whether pads' buttons are shown: Options.pads. */
    pads : bool,
    /** The inputs. */
    keys : ptr[ui_retained_bindings.View]?,
}

/** How a screen is. */
Options :: struct {
    /** Whether it has a column for pads' buttons. */
    pads : bool,
}

/** A screen. Made by make; at one address for its life. */
Screen :: struct {
    /** What it changes. */
    bindings : ptr[mut ui_retained_bindings.Bindings],
    // ---- Its own
    ui      : ui_retained.Ui,
    actions : ui_retained.Actions,
    markup  : ptr[mut ui_retained_markup.Markup]?,
    shown   : Shown,
}

/** Its files, checked as it's compiled. */
FILES :: ui_retained_markup.EmbeddedFile.[
    .{name = "screen.kdl", data = #file_data("screen.kdl")},
    .{name = "theme.kdl", data = #file_data("theme.kdl")}
]
#run ui_retained_markup.check[Shown](FILES, "screen.kdl", "theme.kdl", set_up)

/**
 * Make a screen for bindings, closed.
 *
 * @param bindings The bindings; they must outlive the screen, as their UI must.
 * @param options How it is.
 * @return The screen, for free_screen.
 */
make :: fn(
    bindings #escaping : ptr[mut ui_retained_bindings.Bindings],
    options : Options = Options.{}
) -> ptr[mut Screen] {
    made :: new(Screen)
    made.bindings = bindings
    made.shown.keys = &bindings.view
    made.shown.pads = options.pads
    made.actions.app = made
    made.ui = ui_retained.make(&made.actions)
    made.ui.on_top = true
    made.ui.backdrop = "ui_retained bindings backdrop"
    ui_retained_bindings.use_keys(&made.ui, bindings)
    markup :: ui_retained_markup.make(&made.ui, &made.shown, "screen.kdl")
    made.markup = markup
    set_up(&made.actions, markup)
    if !ui_retained_markup.load_embedded(markup, FILES, "screen.kdl", "theme.kdl") {
        ui_retained_markup.log_issues(markup)
    }
    ui_retained.add_tool(bindings.ui, &made.ui)
    return made
}

/** Free a screen, before its bindings are. */
free_screen :: fn(screen : ptr[mut Screen]) {
    close(screen)
    ui_retained.remove_tool(screen.bindings.ui, &screen.ui)
    match screen.markup {
        case Some(markup) => ui_retained_markup.free_markup(markup)
        case None => {}
    }
    ui_retained.free_ui(&screen.ui)
    ui_retained.free_actions(&screen.actions)
    free(screen)
}

/** Open it; nothing if it's open. */
open :: fn(screen : ptr[mut Screen]) {
    screen.shown.open = true
}

/** Close it, and stop picking a key. Nothing if it's closed. */
close :: fn(screen : ptr[mut Screen]) {
    if screen.shown.open {
        screen.shown.open = false
        ui_retained_bindings.cancel_pick(screen.bindings)
    }
}

/**
 * Show it, if it's open: once a frame, after ui_retained_bindings.update.
 *
 * @param screen The screen.
 * @param g The ImGui context, the program's.
 */
frame :: fn(screen : ptr[mut Screen], g #escaping : ptr[mut imgui.ImGuiContext]) {
    match screen.markup {
        case Some(markup) => ui_retained_markup.refresh(markup)
        case None => {}
    }
    ui_retained.frame(&screen.ui, g)
}

// ---- Its own actions

Nothing :: struct {}

/** Register its actions: ui_retained_markup.SetupFn. */
set_up :: fn(actions : ptr[mut ui_retained.Actions], markup : ptr[mut ui_retained_markup.Markup]) {
    _ = ui_retained_bindings.register_actions(actions)
    _ = ui_retained.register(actions, "close", close_run)
}

close_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    close(cast[ptr[mut Screen]](call.app))
    return null
}
