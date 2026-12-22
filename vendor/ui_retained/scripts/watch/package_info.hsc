/**
 * Loads a retained UI's scripts (vendor:ui_retained/scripts) from files, and again whenever they change: for working on
 * them while their program runs. Apart from the scripts, as it needs the system's files.
 *
 *     watch :: ui_retained_scripts_watch
 *     files := watch.make(made)
 *     watch.add(&files, "shop.lua", "scripts/shop.lua")
 *     // Each frame, or every so many, before ui_retained_scripts.update
 *     _ = watch.poll(&files)
 */
package ui_retained_scripts_watch

import runtime from "base:runtime"
import tiers from "std:tiers"
import ui_retained_markup_watch as markup_watch from "vendor:ui_retained/markup/watch"
import ui_retained_scripts from "vendor:ui_retained/scripts"

/** The package's tier: Os, as it reads files. */
PACKAGE_TIER :: tiers.Tier.Os

/** What poll did. */
Polled :: alias markup_watch.Polled

/** A file that's a source. */
File :: struct {
    name : string,
    path : string,
    /** What it was like when it was last read. */
    seen : markup_watch.Seen,
}

/** The files a UI's scripts are loaded from. Made by make. */
Files :: struct {
    scripts : ptr[mut ui_retained_scripts.Scripts],
    list : File[..],
}

/** No files yet, for scripts, which must outlive this; free_files frees it. */
make :: fn(scripts #escaping : ptr[mut ui_retained_scripts.Scripts]) -> Files {
    return Files.{scripts = scripts}
}

/** Free the files' list; the scripts keep the sources they've loaded. */
free_files :: fn(files : ptr[mut Files]) {
    runtime.array_free(&files.list)
}

/**
 * Watch a file: the next poll loads it.
 *
 * @param files The files.
 * @param name The source's name, as set_source's; it must outlive files.
 * @param path Where it is; it must outlive files. One that isn't there yet is loaded once it is.
 */
add :: fn(files : ptr[mut Files], name #escaping : string, path #escaping : string) {
    runtime.array_add(&files.list, File.{name = name, path = path})
}

/**
 * Load the files that have changed since the last call, each with set_source: a node's scripts start again, and others
 * finish as they were. As markup's poll, it's quick enough for each frame, and leaves an empty file for the next call.
 *
 * @param files The files. Not from an action a script called.
 * @return Wrong if any that had changed doesn't compile, which is reported (Scripts.problems) once a change, and leaves
 *     what was loaded before; Loaded if any was; Unchanged otherwise.
 */
poll :: fn(files : ptr[mut Files]) -> Polled {
    result := Polled.Unchanged
    for &file in files.list {
        match markup_watch.read_changed(file.path, &file.seen) {
            case Some(text) => {
                defer runtime.free_array(string_bytes(text))
                if !ui_retained_scripts.set_source(files.scripts, file.name, text) {
                    result = .Wrong
                }
                else if result == .Unchanged {
                    result = .Loaded
                }
            }
            case None => {}
        }
    }
    return result
}
