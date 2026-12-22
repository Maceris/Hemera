package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import kdl from "std:encoding/kdl"
import maps from "std:maps"
import strings from "std:strings"
import ui_retained from "vendor:ui_retained"

/*
 * Markup: a program's view of all this. make one for a UI and the program's data, load a text into it, and refresh it
 * each frame.
 */

/** A function markup can show in a view, by its name. */
View :: struct {
    /** Its name. */
    name : string,
    /** Submits the view's content. */
    run : ui_retained.ImmediateFn,
    /** Given to run. */
    user : rawptr,
}

/**
 * Gives a program's text for a key, in its language: "@NO_SAVES" in markup asks for "NO_SAVES". It's asked as markup's
 * loaded, so a change of language is loading it again. What it gives may have values in braces, as any text may.
 *
 * @param user Markup.translate_user.
 * @param key The key.
 * @return The text, which is copied; null if there's none, which is reported.
 */
TranslateFn :: alias fn(user : rawptr, key : string) -> string?

/**
 * Runs the script markup gives a node with script="..", for as long as the node's there. It's called as the node's
 * made, before what's in it is, and again each time the markup's loaded, so it's to leave a script that's running as it
 * is.
 *
 * @param user Markup.start_script_user.
 * @param node The node.
 * @param script What the markup says, good for the call; empty if the node no longer has one.
 */
ScriptFn :: alias fn(user : rawptr, node : ui_retained.Handle, script : string)

/** What an ImportFn gives. */
Imported :: struct {
    /** What the file's called in what's reported, and what tells it from others: the same for the same file. Copied. */
    name : string,
    /** Its text, KDL 2.0; good until the load that asked for it returns. */
    text : string,
}

/**
 * Gives the text of a file markup imports, import "controls.kdl", for its templates. It's asked as markup's loaded.
 *
 * @param user Markup.import_user.
 * @param name What the import says, never empty.
 * @param from The name of the file importing it, as this gave it; empty for the text being loaded.
 * @return The file; null if there's none, which is reported.
 */
ImportFn :: alias fn(user : rawptr, name : string, from : string) -> Imported?

/** One markup file's worth of a UI. Made by make; at one address for its life. */
Markup :: struct {
    /** The UI its surfaces are in. */
    ui : ptr[mut ui_retained.Ui],
    /** What it's called in what's reported. */
    name : string,
    /** What was wrong with the last text loaded; empty if nothing was. */
    issues : Issue[..],
    /** What went wrong as it ran, since it was loaded, as it was reported: "name:line: what". */
    problems : string[..],
    /** Gives texts by key; null if the program has none. */
    translate : TranslateFn?,
    /** Given to translate. */
    translate_user : rawptr,
    /** Runs nodes' scripts; null if the program runs none. vendor:ui_retained/scripts sets it. */
    start_script : ScriptFn?,
    /** Given to start_script. */
    start_script_user : rawptr,
    /** Gives the files markup imports; null if there are none. vendor:ui_retained/markup/watch sets it. */
    import_file : ImportFn?,
    /** Given to import_file. */
    import_user : rawptr,
    // ---- Its own
    /** It, for what's kept that points to it. */
    self : ptr[mut Markup]?,
    /** The type of the program's data. */
    model : ptr[compiler.TypeInfo],
    /** The views the program registered. */
    views : View[..],
    /** The fonts themes can name. */
    fonts : NamedFont[..],
    code : Code,
    /** The code of a text being loaded; then what it replaces, until that's no longer needed. */
    next : Code,
    /** What expressions are worked out from; the "for"s' as they're gone over. */
    frame : Frame,
    instances : Instance[..],
    /** The free places in instances. */
    free : u32[..],
    /** The outermost Instances: surfaces', and "for"s' of surfaces. */
    surfaces : u32[..],
    /** The Instance each node is, by the node's index. */
    by_node : u32[..],
    /** While it's loaded again, what instances was. */
    old_instances : Instance[..],
    /** While it's loaded again, what by_node was. */
    old_by_node : u32[..],
    /** Whether nodes are being made, so what a surface is attached to may be still to come. */
    building : bool,
    /** Texts the last event's parameters have. */
    event_texts : string[..],
    /** Text being worked out. */
    text : u8[..],
    /** An id being worked out. */
    id : u8[..],
    /** A key being worked out. */
    key : u8[..],
    /** What a bad index is read and written as. */
    spare : Instance,
    /** The texts of the theme it loaded, which the UI's theme names. */
    theme_texts : string[..],
}

/**
 * Make markup for a UI, with nothing in it: load gives it that.
 *
 * @tparam M The program's data's type, a struct: its fields are the names expressions start with.
 * @param ui The UI, with the actions markup calls registered; at one address, for as long as the markup's kept.
 * @param model The program's data, read as it's refreshed and as events are dispatched; at one address likewise. A
 *     view, pointer or string in it must be good whenever that is.
 * @param name What it's called in what's reported, as a file's name; it must last as long as the markup.
 * @return The markup, for free_markup.
 */
make :: fn[M](
    ui #escaping : ptr[mut ui_retained.Ui],
    model #escaping : ptr[M],
    name #escaping : string = "markup"
) -> ptr[mut Markup] {
    made :: new(Markup)
    made.self = made
    made.ui = ui
    made.name = name
    made.model = type_info_of(M)
    made.frame.model = cast[rawptr](model)
    made.frame.ui = ui
    return made
}

/**
 * Free markup, and remove its surfaces from the UI, whose theme is the default again if this loaded one. The UI must
 * still be there, and no action may be running.
 */
free_markup :: fn(markup : ptr[mut Markup]) {
    // Those in elements too, which aren't in the elements' nodes
    for &each in markup.instances {
        if each.alive && each.node.generation != 0 && decl_at(&markup.code, each.decl).element == .Surface {
            _ = ui_retained.remove(markup.ui, each.node)
        }
    }
    if markup.theme_texts.count > 0 {
        ui_retained.free_theme(&markup.ui.theme)
        markup.ui.theme = ui_retained.default_theme()
        ui_retained.invalidate(markup.ui)
    }
    free_texts(&markup.theme_texts)
    free_texts(&markup.event_texts)
    free_issues(markup)
    free_code(&markup.code)
    free_instances(&markup.instances)
    runtime.array_free(&markup.free)
    runtime.array_free(&markup.surfaces)
    runtime.array_free(&markup.by_node)
    runtime.array_free(&markup.views)
    runtime.array_free(&markup.fonts)
    runtime.array_free(&markup.text)
    runtime.array_free(&markup.id)
    runtime.array_free(&markup.key)
    free_texts(&markup.problems)
    free(markup)
}

/** Free copied texts and their list. */
free_texts :: fn(texts : ptr[mut string[..]]) {
    for text in texts^ {
        ui_retained.free_text(text)
    }
    runtime.array_free(texts)
}

/** Free the issues of the last load. */
free_issues :: fn(markup : ptr[mut Markup]) {
    for issue in markup.issues {
        ui_retained.free_text(issue.message)
        ui_retained.free_text(issue.file)
    }
    runtime.array_free(&markup.issues)
}

/**
 * Register a view: a function markup shows with view "name", as an Immediate node. Before loading markup that has it.
 *
 * @param markup The markup.
 * @param name Its name, which must last as long as the markup.
 * @param run Submits the view's content.
 * @param user Given to run; it must outlive the markup.
 */
register_view :: fn(
    markup : ptr[mut Markup],
    name #escaping : string,
    run : ui_retained.ImmediateFn,
    user #escaping : rawptr = null
) {
    runtime.array_add(&markup.views, View.{name = name, run = run, user = user})
}

/** The program's text for a key. */
translated :: fn(markup : ptr[mut Markup], key : string) -> string? {
    translate :: markup.translate or_return null
    return translate(markup.translate_user, key)
}

/**
 * Load a text in place of what the markup has. With anything wrong in it, nothing changes, and Markup.issues says what.
 *
 * Nodes that were there and still are, by their path of ids and their kind, are kept: their handles, scrolling, focus
 * and what's typed in them, and what the program did to what the markup only says the start of, like hiding a surface.
 * The rest are removed, and new ones made. A node the program added inside one of the markup's goes only with that.
 *
 * It may be called from an action, but not from a view.
 *
 * @param markup The markup.
 * @param text The text, KDL 2.0; not needed after.
 * @return Whether it was loaded.
 */
load :: fn(markup : ptr[mut Markup], text : string) -> bool {
    if !compile(markup, text) {
        return false
    }
    put_in(markup)
    return true
}

/** Compile a text into Markup.next, which put_in puts in use; false if anything's wrong, with nothing in it. */
compile :: fn(markup : ptr[mut Markup], text : string) -> bool {
    free_issues(markup)
    if markup.ui.submitting {
        add_issue(markup, kdl.Position.{}, "markup can't be loaded by a view")
        return false
    }
    compiler :: new(Compiler)
    defer free(compiler)
    compiler.markup = markup.self or_return false
    compiler.code = &compiler.markup.next
    compiler.model = base_of(markup.model)
    match kdl.parse(text) {
        case Ok(document) => {
            read := document
            if base_of(markup.model).variant != .STRUCT {
                report(compiler, "the program's data isn't a struct")
            }
            else {
                compile_document(compiler, &read)
                check_surfaces(compiler)
            }
            runtime.array_free(&compiler.locals)
            runtime.array_free(&compiler.templates)
            for each in compiler.imports {
                kdl.free_document(&each.document)
                free(each)
            }
            runtime.array_free(&compiler.imports)
            kdl.free_document(&read)
        }
        case Error(error) => add_issue(markup, error.position, kdl.describe(error.kind))
    }
    if markup.issues.count > 0 {
        free_code(&markup.next)
        return false
    }
    return true
}

/** Have the UI be what compile made. */
put_in :: fn(markup : ptr[mut Markup]) {
    old :: markup.code
    markup.code = markup.next
    markup.next = old
    free_texts(&markup.problems)
    build(markup)
    free_code(&markup.next)
}

/** Report surfaces with the id of one that isn't this markup's, or of one elsewhere in it. */
check_surfaces :: fn(compiler : ptr[mut Compiler]) {
    markup :: compiler.markup
    ui :: markup.ui
    // By id, those there's only one of
    alone : maps.HashMap[string, u32, maps.hash_string]
    defer maps.map_free(&alone)
    compiler.attribute = ""
    for i in cast[usize](0)..<compiler.code.decls.count {
        each :: cast[u32](i)
        decl :: decl_at(compiler.code, each)
        if !is_surface(decl.element) || decl.nested || decl.id.count == 0 {
            continue
        }
        if !in_a_for(compiler.code, decl.parent) {
            match maps.map_get(&alone, decl.id) {
                case Some(other) => {
                    // check_ids has said so of siblings
                    if decl_at(compiler.code, other).parent != decl.parent {
                        line :: decl_at(compiler.code, other).line
                        compiler.where = kdl.Position.{line = decl.line, column = 1}
                        compiler.file = decl.file
                        report(compiler, "the id % is already that of line %'s", decl.id, line)
                    }
                }
                case None => maps.map_put(&alone, decl.id, each)
            }
        }
        existing :: ui_retained.handle_of(ui, ui_retained.child_named(ui, ui_retained.NO_NODE, decl.id))
        if existing.generation != 0 && owner_of(&markup.instances, &markup.by_node, existing) == NO_INSTANCE {
            compiler.where = kdl.Position.{line = decl.line, column = 1}
            compiler.file = decl.file
            report(compiler, "there's already a surface %, not from here", decl.id)
        }
    }
}

/** Whether a Decl is a "for", or is in one, however deep. */
in_a_for :: fn(code : ptr[mut Code], index : u32) -> bool {
    at := index
    loop {
        if at == NO_DECL {
            return false
        }
        if decl_at(code, at).element == .For {
            return true
        }
        at = decl_at(code, at).parent
    }
}

/** Make the nodes the code says, from those there are. */
build :: fn(markup : ptr[mut Markup]) {
    markup.old_instances = markup.instances
    markup.old_by_node = markup.by_node
    no_instances : Instance[..]
    no_nodes : u32[..]
    markup.instances = no_instances
    markup.by_node = no_nodes
    runtime.array_reset(&markup.free)
    runtime.array_reset(&markup.surfaces)
    decl := markup.code.first
    loop {
        if decl == NO_DECL {
            break
        }
        runtime.array_add(&markup.surfaces, new_instance(markup, decl, NO_INSTANCE))
        decl = decl_at(&markup.code, decl).next
    }
    markup.building = true
    refresh(markup)
    markup.building = false
    // What nothing took over; one in another that was removed is gone already
    for i in cast[usize](0)..<markup.old_instances.count {
        if i >= markup.old_instances.count {
            break
        }
        node :: markup.old_instances[i].node
        if markup.old_instances[i].alive && owner_of(&markup.instances, &markup.by_node, node) == NO_INSTANCE {
            _ = ui_retained.remove(markup.ui, node)
        }
    }
    free_instances(&markup.old_instances)
    runtime.array_free(&markup.old_by_node)
    // Surfaces attached to nodes made after them
    refresh(markup)
}

/**
 * Bring the UI up to date with the program's data: each frame, before ui_retained.frame, or whenever that's changed.
 * Only what may change is worked out, and what hasn't is left alone, so a frame that changes nothing allocates nothing
 * and lays nothing out.
 *
 * A checkbox whose checked is an expression, and a node whose visible is, are as that says each time: an on-change or
 * on-close action is to change the data, or they change back. A text input is left alone until its text's value
 * changes.
 */
refresh :: fn(markup : ptr[mut Markup]) {
    if markup.ui.submitting {
        return void
    }
    none := ui_retained.Handle.{}
    i : usize = 0
    loop {
        if i >= markup.surfaces.count {
            break
        }
        update(markup, markup.surfaces[i], ui_retained.Handle.{}, &none)
        i += 1
    }
}

/** Log the last load's issues with runtime.log_error, each as "name:line:column: message", with its file's name. */
log_issues :: fn(markup : ptr[Markup]) {
    for &issue in markup.issues {
        name :: if issue.file.count > 0 { issue.file } else { markup.name }
        runtime.log_error("%:%:%: %", name, issue.line, issue.column, issue.message)
    }
}
