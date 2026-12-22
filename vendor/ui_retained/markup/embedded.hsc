package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import ui_retained from "vendor:ui_retained"

/*
 * Markup in the program: its files as constants, checked while the program's compiled, against its own actions and
 * data, so markup that's wrong is a compiler error at its line.
 */

/** A file in the program. */
EmbeddedFile :: struct {
    /** Its path, with /, from the folder the others' are from: how imports and load_embedded name it. */
    name : string,
    /** What's in it: #file_data of it. */
    data : u8[],
}

/**
 * Registers what markup may name, for check: the program's actions, views and fonts. It's best the same function the
 * program itself calls, so they can't differ. check calls it while compiling, where Actions.app isn't set, so it's to
 * register and no more.
 *
 * @param actions The actions, markup's UI's.
 * @param markup The markup, for register_view, register_font and Markup.translate; without that, any key has a text.
 */
SetupFn :: alias fn(actions : ptr[mut ui_retained.Actions], markup : ptr[mut Markup])

/** An embedded file by its name; null if it's not there. */
find_embedded :: fn(files : EmbeddedFile[], name : string) -> string? {
    for &file in files {
        if strings.equal(file.name, name) {
            return string_of_bytes(file.data)
        }
    }
    return null
}

/** Files, for import_embedded; on the heap, as Markup.import_user is it. */
Embedded :: struct {
    files : EmbeddedFile[],
    /** The names worked out for imports, which last as long as it does. */
    names : string[..],
}

/**
 * A file's name as another names it: from the folder that's in, "." and ".." taken out. "../a.kdl" in "b/c.kdl" is
 * "a.kdl". The caller frees it, with ui_retained.free_text.
 */
resolve_name :: fn(from : string, name : string) -> string {
    made : u8[..]
    defer runtime.array_free(&made)
    // The other's folder, with a / after
    for byte in string_bytes(from) {
        runtime.array_add(&made, byte)
    }
    loop {
        if made.count == 0 || made[made.count - 1] == '/' {
            break
        }
        runtime.array_remove(&made, made.count - 1)
    }
    rest := name
    loop {
        slash :: strings.find(rest, "/")
        end :: slash or_else rest.count
        step :: strings.slice(rest, 0, end)
        match step {
            case "", "." => {}
            case ".." => {
                // The / after the last folder, then that
                if made.count > 0 {
                    runtime.array_remove(&made, made.count - 1)
                }
                loop {
                    if made.count == 0 || made[made.count - 1] == '/' {
                        break
                    }
                    runtime.array_remove(&made, made.count - 1)
                }
            }
            case _ => {
                append_text(&made, step)
                if slash is_some {
                    runtime.array_add(&made, '/')
                }
            }
        }
        if slash is_none {
            break
        }
        rest = strings.slice(rest, end + 1, rest.count)
    }
    return ui_retained.copy_text(string_of_bytes(made))
}

/** Give markup a file it imports from the program: ImportFn, given an Embedded. */
import_embedded :: fn(user : rawptr, name : string, from : string) -> Imported? {
    embedded :: cast[ptr[mut Embedded]](user)
    path :: resolve_name(from, name)
    runtime.array_add(&embedded.names, path)
    text :: find_embedded(embedded.files, path) or_return null
    return Imported.{name = path, text = text}
}

/**
 * Load a theme and markup from the program's own files, in place of what the markup has, as load and load_theme do.
 * For a release, where vendor:ui_retained/markup/watch would need them on the disk.
 *
 * @param markup The markup; an ImportFn it has is left as it is after.
 * @param files The files, those they import too.
 * @param name The markup's name in files.
 * @param theme The theme's; empty for none, which leaves the UI's as it is.
 * @return Whether both were loaded; if not, Markup.issues says why, and what's wrong and what's after it isn't loaded.
 */
load_embedded :: fn(
    markup : ptr[mut Markup],
    files #escaping : EmbeddedFile[],
    name : string,
    theme : string = ""
) -> bool {
    return with_embedded(markup, files, name, theme, false)
}

/** load_embedded, or only check them. */
with_embedded :: fn(
    markup : ptr[mut Markup],
    files #escaping : EmbeddedFile[],
    name : string,
    theme : string,
    only_check : bool
) -> bool {
    if theme.count > 0 {
        text :: find_embedded(files, theme) or_return missing(markup, theme)
        if !load_theme(markup, text) {
            for &issue in markup.issues {
                if issue.file.count == 0 {
                    issue.file = ui_retained.copy_text(theme)
                }
            }
            return false
        }
    }
    text :: find_embedded(files, name) or_return missing(markup, name)
    embedded :: new(Embedded)
    embedded.files = files
    import_file :: markup.import_file
    import_user :: markup.import_user
    markup.import_file = import_embedded
    markup.import_user = embedded
    read :: compile(markup, text)
    markup.import_file = import_file
    markup.import_user = import_user
    free_texts(&embedded.names)
    free(embedded)
    if read && !only_check {
        put_in(markup)
    }
    return read
}

/** Say a file isn't among those embedded; false. */
missing :: fn(markup : ptr[mut Markup], name : string) -> bool {
    free_issues(markup)
    add_issue(markup, .{}, "it isn't one of the files embedded", name)
    return false
}

/** A text for any key, while it isn't known which there are: TranslateFn. */
any_text :: fn(user : rawptr, key : string) -> string? {
    return key
}

/**
 * Check markup in the program while it's compiled: that it and its theme would load, with the program's actions, views
 * and data. What's wrong is reported as errors at its line in its file, which fail the build.
 *
 *     FILES :: ui_retained_markup.EmbeddedFile.[
 *         .{name = "editor.kdl", data = #file_data("editor.kdl")},
 *         .{name = "theme.kdl", data = #file_data("theme.kdl")}
 *     ]
 *     #run ui_retained_markup.check[Editor](FILES, "editor.kdl", "theme.kdl", set_up)
 *
 * It takes a few seconds of the build, as all of this is compiled to run there. Only for compile-time code.
 *
 * @tparam M The program's data's type, as make's.
 * @param files The files, whose names are from the folder of the source file this is called in.
 * @param name The markup's name in files.
 * @param theme The theme's; empty for none.
 * @param setup Registers what the markup names.
 * @param location Where the files' folder is taken from: the caller's own.
 * @return Whether they're right.
 */
check :: fn[M](
    files #escaping : EmbeddedFile[],
    name : string,
    theme : string,
    setup : SetupFn,
    location := #caller_location
) -> bool {
    markup :: check_files[M](files, name, theme, setup)
    for &issue in markup.issues {
        at := location
        at.file_path = resolve_name(location.file_path, if issue.file.count > 0 { issue.file } else { name })
        at.line = cast[u32](issue.line)
        // As the compiler counts, from 0
        at.column = cast[u16](min(max(issue.column, 1) - 1, 0xffff))
        compiler.report(.Error, #package_name, "E0001", at, "%", issue.message)
    }
    return markup.issues.count == 0
}

/**
 * check's work, reporting nothing: for a test, or a tool.
 *
 * @tparam M As check's.
 * @param files As check's.
 * @param name As check's.
 * @param theme As check's.
 * @param setup As check's.
 * @return Markup with nothing loaded, whose issues say what's wrong: for free_check.
 */
check_files :: fn[M](
    files #escaping : EmbeddedFile[],
    name : string,
    theme : string,
    setup : SetupFn
) -> ptr[mut Markup] {
    actions :: new(ui_retained.Actions)
    ui :: new(ui_retained.Ui)
    ui^ = ui_retained.make(actions)
    model :: new(M)
    markup :: make(ui, model, "")
    markup.translate = any_text
    setup(actions, markup)
    _ = with_embedded(markup, files, name, theme, true)
    // What's wrong is all that's of use now
    free(model)
    markup.frame.model = null
    return markup
}

/** Free what check_files gave. */
free_check :: fn(markup : ptr[mut Markup]) {
    ui :: markup.ui
    actions :: ui.actions
    free_markup(markup)
    ui_retained.free_ui(ui)
    free(ui)
    match actions {
        case Some(made) => {
            ui_retained.free_actions(made)
            free(made)
        }
        case None => {}
    }
}
