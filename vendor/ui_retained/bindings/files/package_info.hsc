/**
 * What a player changed of a program's key bindings (vendor:ui_retained/bindings), in a file of theirs. Apart from the
 * bindings, as it needs the system's files.
 *
 *     _ = ui_retained_bindings_files.read(bindings, path)
 *     // Whenever they've changed something
 *     if bindings.unsaved {
 *         _ = ui_retained_bindings_files.save(bindings, path)
 *     }
 */
package ui_retained_bindings_files

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import tiers from "std:tiers"
import ui_retained_bindings from "vendor:ui_retained/bindings"

/** The package's tier: Os, as it reads and writes files. */
PACKAGE_TIER :: tiers.Tier.Os

/**
 * Load what the player changed from their file: ui_retained_bindings.load_changes.
 *
 * @param bindings The bindings; their issues say what's wrong with the file's lines.
 * @param path The file's path.
 * @return Null if it was read, whatever was in it, or there's no file, which leaves the bindings as they are; otherwise
 *     why it couldn't be read.
 */
read :: fn(bindings : ptr[mut ui_retained_bindings.Bindings], path : string) -> os.OsError? {
    if !os.exists(path) {
        return null
    }
    match os.read_entire_file(path) {
        case Ok(text) => {
            _ = ui_retained_bindings.load_changes(bindings, text)
            strings.free_string(text)
            return null
        }
        case Error(error) => return error
    }
}

/**
 * Save what the player changed to their file, and set Bindings.unsaved to false. The file's as it was until all of it
 * is written, in one beside it that's then moved to its place, so a program that's stopped halfway loses nothing.
 *
 * @param bindings The bindings.
 * @param path The file's path, whose folder is there; path with ".new" after it is written over.
 * @return Null if it was saved; otherwise why not, and unsaved is as it was.
 */
save :: fn(bindings : ptr[mut ui_retained_bindings.Bindings], path : string) -> os.OsError? {
    text : u8[..]
    defer runtime.array_free(&text)
    ui_retained_bindings.append_changes(&text, bindings)
    beside : u8[..]
    defer runtime.array_free(&beside)
    ui_retained_bindings.append_bytes(&beside, path)
    ui_retained_bindings.append_bytes(&beside, ".new")
    match os.write_entire_file(string_of_bytes(beside), string_of_bytes(text)) {
        case Some(error) => return error
        case None => {}
    }
    match os.rename(string_of_bytes(beside), path) {
        case Some(error) => {
            _ = os.delete_file(string_of_bytes(beside))
            return error
        }
        case None => {}
    }
    bindings.unsaved = false
    return null
}
