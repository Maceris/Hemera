/**
 * Loads a retained UI's markup and themes (vendor:ui_retained/markup) from files, and again whenever they change: for
 * working on a UI while its program runs. Apart from the markup, as it needs the system's files.
 *
 *     watch :: ui_retained_markup_watch
 *     files :: watch.make(made, "shop.kdl", "theme.kdl")
 *     defer watch.free_files(files)
 *     // Each frame, or every so many
 *     if watch.poll(files) == .Wrong {
 *         ui_retained_markup.log_issues(made)
 *     }
 *
 * What the markup imports is read too, and watched: import "parts/menu.kdl" is a path from the folder of the file it's
 * in, and "/" separates folders on every system.
 */
package ui_retained_markup_watch

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import tiers from "std:tiers"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"

/** The package's tier: Os, as it reads files. */
PACKAGE_TIER :: tiers.Tier.Os

/** What a file was like when it was last looked at. */
Seen :: struct {
    /** Whether it's been read. */
    read : bool,
    /** When it was last changed; null where the system doesn't say. */
    modified : runtime.Instant?,
    /** Its size in bytes. */
    size : u64,
}

/** A file the markup imports, or did. */
ImportedFile :: struct {
    /** Its path, as path_normalize has it: its name in what's reported. */
    path : string,
    /** What it had when it was last read; empty until it's there. */
    text : string,
    /** What it was like when it was last read. */
    seen : Seen,
    /** Whether the last load asked for it. */
    used : bool,
}

/** The files a UI is loaded from. Made by make. */
Files :: struct {
    /** The markup they're loaded into; it must outlive this. */
    markup : ptr[mut ui_retained_markup.Markup],
    /** The markup's path; empty for none. It must outlive this. */
    markup_path : string,
    /** The theme's path; empty for none. It must outlive this. */
    theme_path : string,
    markup_seen : Seen,
    theme_seen : Seen,
    /** The files the markup imports: its own. */
    imported : ImportedFile[..],
}

/**
 * Watch the files a UI is loaded from, which the first poll loads, and give the markup what it imports.
 *
 * @param markup The markup they're loaded into; it must outlive this.
 * @param markup_path The markup's path; empty for none. It must outlive this, as theme_path must.
 * @param theme_path The theme's path; empty for none.
 * @return The files, for free_files.
 */
make :: fn(
    markup #escaping : ptr[mut ui_retained_markup.Markup],
    markup_path #escaping : string,
    theme_path #escaping : string = ""
) -> ptr[mut Files] {
    made :: new(Files)
    made.markup = markup
    made.markup_path = markup_path
    made.theme_path = theme_path
    markup.import_file = import_file
    markup.import_user = made
    return made
}

/** Free files, and stop giving the markup, which must still be there, what it imports. */
free_files :: fn(files : ptr[mut Files]) {
    if files.markup.import_user == cast[rawptr](files) {
        files.markup.import_file = null
        files.markup.import_user = null
    }
    for &each in files.imported {
        free_imported(each)
    }
    runtime.array_free(&files.imported)
    free(files)
}

/** Free a file's path and text. */
free_imported :: fn(file : ptr[mut ImportedFile]) {
    ui_retained.free_text(file.path)
    ui_retained.free_text(file.text)
}

/** Give the markup a file it imports: ui_retained_markup.ImportFn, given the Files. */
import_file :: fn(user : rawptr, name : string, from : string) -> ui_retained_markup.Imported? #unrestricted {
    files :: cast[ptr[mut Files]](user)
    folder :: os.path_parent(if from.count > 0 { from } else { files.markup_path })
    joined :: if os.path_is_absolute(name) {
        ui_retained.copy_text(name)
    }
    else {
        os.path_join(folder, name) or_else ""
    }
    defer ui_retained.free_text(joined)
    path :: os.path_normalize(joined) or_return null
    for &each in files.imported {
        if strings.equal(each.path, path) {
            ui_retained.free_text(path)
            each.used = true
            read_imported(each)
            return if each.text.count > 0 {
                ui_retained_markup.Imported.{name = each.path, text = each.text}
            }
            else {
                null
            }
        }
    }
    // Kept if it's not there too, for poll to see it come
    made := ImportedFile.{path = path, used = true}
    read_imported(&made)
    runtime.array_add(&files.imported, made)
    return if made.text.count > 0 { ui_retained_markup.Imported.{name = made.path, text = made.text} } else { null }
}

/** Read an imported file again if it's changed; whether it had. */
read_imported :: fn(file : ptr[mut ImportedFile]) -> bool {
    text :: read_changed(file.path, &file.seen) or_return false
    ui_retained.free_text(file.text)
    file.text = text
    return true
}

/** What poll did. */
Polled :: enum {
    /** Nothing: neither file has changed, or neither can be read now. */
    Unchanged,
    /** A file had changed, and was loaded. */
    Loaded,
    /** A file had changed, and is wrong: Markup.issues says how, and what was loaded before stays. */
    Wrong,
}

/**
 * Load the files that have changed since the last call; the first loads both. A change to a file the markup imports
 * loads the markup again.
 *
 * It asks the system about each file, which takes some microseconds, so each frame is often enough and not too often.
 * A file that isn't there, can't be read or is empty is left for the next call, as editors may write a file by emptying
 * or replacing it. Once the theme's wrong, the markup waits for the next call, so Markup.issues is the theme's.
 *
 * @param files The files. Not while an action or a view is running.
 * @return What it did.
 */
poll :: fn(files : ptr[mut Files]) -> Polled {
    result := Polled.Unchanged
    match read_changed(files.theme_path, &files.theme_seen) {
        case Some(text) => {
            defer runtime.free_array(string_bytes(text))
            if !ui_retained_markup.load_theme(files.markup, text) {
                return .Wrong
            }
            result = .Loaded
        }
        case None => {}
    }
    for &each in files.imported {
        if read_imported(each) {
            // The markup's to be read again, though it hasn't changed
            files.markup_seen = Seen.{}
        }
    }
    match read_changed(files.markup_path, &files.markup_seen) {
        case Some(text) => {
            defer runtime.free_array(string_bytes(text))
            for &each in files.imported {
                each.used = false
            }
            loaded :: ui_retained_markup.load(files.markup, text)
            drop_unused(files)
            return if loaded { .Loaded } else { .Wrong }
        }
        case None => {}
    }
    return result
}

/** Stop watching the files the markup no longer imports. */
drop_unused :: fn(files : ptr[mut Files]) {
    i := files.imported.count
    loop {
        if i == 0 {
            break
        }
        i -= 1
        if i < files.imported.count && !files.imported[i].used {
            free_imported(&files.imported[i])
            runtime.array_remove(&files.imported, i)
        }
    }
}

/** A file's text, if it's changed since seen, which is brought up to date; the caller frees it. */
read_changed :: fn(path : string, seen : ptr[mut Seen]) -> string? #unrestricted {
    if path.count == 0 {
        return null
    }
    match os.metadata(path) {
        case Ok(found) => {
            if found.kind != .FILE || found.size == 0 {
                return null
            }
            if seen.read && found.size == seen.size && same_time(found.modified, seen.modified) {
                return null
            }
            // Looked at before it's read: a change in between is seen by the next call
            match os.read_entire_file(path) {
                case Ok(text) => {
                    if text.count == 0 {
                        return null
                    }
                    seen^ = Seen.{read = true, modified = found.modified, size = found.size}
                    return text
                }
                case Error => return null
            }
        }
        case Error => return null
    }
}

/** Whether two times are the same, or both unknown. */
same_time :: fn(a : runtime.Instant?, b : runtime.Instant?) -> bool {
    first :: a or_return b is_none
    second :: b or_return false
    return first == second
}
