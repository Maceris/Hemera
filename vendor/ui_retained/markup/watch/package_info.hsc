/**
 * Loads a retained UI's markup and themes (vendor:ui_retained/markup) from files, and again whenever they change: for
 * working on a UI while its program runs. Apart from the markup, as it needs the system's files.
 *
 *     watch :: ui_retained_markup_watch
 *     files := watch.Files.{markup = made, markup_path = "shop.kdl", theme_path = "theme.kdl"}
 *     // Each frame, or every so many
 *     if watch.poll(&files) == .Wrong {
 *         ui_retained_markup.log_issues(made)
 *     }
 */
package ui_retained_markup_watch

import runtime from "base:runtime"
import os from "std:os"
import tiers from "std:tiers"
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

/** The files a UI is loaded from. */
Files :: struct {
    /** The markup they're loaded into; it must outlive this. */
    markup : ptr[mut ui_retained_markup.Markup],
    /** The markup's path; empty for none. It must outlive this. */
    markup_path : string,
    /** The theme's path; empty for none. It must outlive this. */
    theme_path : string,
    markup_seen : Seen,
    theme_seen : Seen,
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
 * Load the files that have changed since the last call; the first loads both.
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
    match read_changed(files.markup_path, &files.markup_seen) {
        case Some(text) => {
            defer runtime.free_array(string_bytes(text))
            return if ui_retained_markup.load(files.markup, text) { .Loaded } else { .Wrong }
        }
        case None => {}
    }
    return result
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
