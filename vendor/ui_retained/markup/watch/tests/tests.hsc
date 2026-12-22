/** vendor:ui_retained/markup/watch's tests, run with hemera --test here. They write files in a folder of their own. */
package ui_retained_markup_watch_tests

import runtime from "base:runtime"
import os from "std:os"
import testing from "std:testing"
import tiers from "std:tiers"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"
import ui_retained_markup_watch as watch from "vendor:ui_retained/markup/watch"

/** The package's tier: Os, as what it tests is. */
PACKAGE_TIER :: tiers.Tier.Os

Data :: struct {
    gold : i32 = 4,
}

files_are_loaded_as_they_change #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new(ui_retained.Ui)
    ui^ = ui_retained.make()
    data :: new(Data)
    markup :: ui_retained_markup.make(ui, data)
    defer {
        ui_retained_markup.free_markup(markup)
        ui_retained.free_ui(ui)
        free(data)
        free(ui)
    }
    path :: "ui_retained_watch_test.kdl"
    theme :: "ui_retained_watch_test_theme.kdl"
    _ = os.delete_file(path)
    _ = os.delete_file(theme)
    defer {
        _ = os.delete_file(path)
        _ = os.delete_file(theme)
    }
    files :: watch.make(markup, path, theme)
    defer watch.free_files(files)
    testing.expect_eq(t, watch.poll(files), .Unchanged, "files that aren't there wait")
    put :: fn(t : ptr[mut testing.T], path : string, text : string) {
        testing.expect(t, os.write_entire_file(path, text) == null, "the file's written")
    }
    put(t, path, "surface s { label \"{gold}\" id=l }")
    testing.expect_eq(t, watch.poll(files), .Loaded, "one that is there is loaded")
    testing.expect_eq(t, ui_retained.find(ui, "s/l").count, 1, "into the UI")
    testing.expect_eq(t, watch.poll(files), .Unchanged, "once")
    put(t, path, "surface s { label \"{silver}\" id=l }")
    testing.expect_eq(t, watch.poll(files), .Wrong, "a change that's wrong is said")
    testing.expect_eq(t, markup.issues.count, 1, "how")
    testing.expect_eq(t, ui_retained.find(ui, "s/l").count, 1, "and changes nothing")
    testing.expect_eq(t, watch.poll(files), .Unchanged, "once too")
    put(t, path, "")
    testing.expect_eq(t, watch.poll(files), .Unchanged, "an emptied file is waited for")
    put(t, theme, "base none")
    put(t, path, "surface s { label \"{gold} pieces\" id=m }")
    testing.expect_eq(t, watch.poll(files), .Loaded, "both, changed")
    testing.expect_eq(t, ui_retained.find(ui, "s/m").count, 1, "the markup")
    testing.expect_eq(t, ui.theme.rules.count, 0, "and the theme")
    return .Ok
}

imports_are_watched #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new(ui_retained.Ui)
    ui^ = ui_retained.make()
    data :: new(Data)
    markup :: ui_retained_markup.make(ui, data)
    folder :: "ui_retained_watch_test"
    main_path :: "ui_retained_watch_test/main.kdl"
    parts :: "ui_retained_watch_test/parts.kdl"
    base :: "ui_retained_watch_base.kdl"
    clean :: fn() {
        _ = os.delete_file("ui_retained_watch_test/main.kdl")
        _ = os.delete_file("ui_retained_watch_test/parts.kdl")
        _ = os.delete_file("ui_retained_watch_base.kdl")
        _ = os.remove_directory("ui_retained_watch_test")
    }
    clean()
    files :: watch.make(markup, main_path)
    defer {
        clean()
        watch.free_files(files)
        ui_retained_markup.free_markup(markup)
        ui_retained.free_ui(ui)
        free(data)
        free(ui)
    }
    put :: fn(t : ptr[mut testing.T], path : string, text : string) {
        testing.expect(t, os.write_entire_file(path, text) == null, "the file's written")
    }
    testing.expect(t, os.make_directory(folder) == null, "a folder")
    put(t, main_path, "import \"parts.kdl\"\nsurface s { part }")
    testing.expect_eq(t, watch.poll(files), .Wrong, "a file that isn't there is said")
    testing.expect_eq(t, watch.poll(files), .Unchanged, "once")
    put(t, base, "template base { label base id=a }")
    // From its own folder, not the first file's
    put(t, parts, "import \"../ui_retained_watch_base.kdl\"\ntemplate part { base }")
    testing.expect_eq(t, watch.poll(files), .Loaded, "once it's there it's loaded, and what it imports")
    testing.expect_eq(t, ui_retained.find(ui, "s/a").count, 1, "all of it")
    testing.expect_eq(t, watch.poll(files), .Unchanged, "once")
    put(t, base, "template base { label \"{silver}\" id=b }")
    testing.expect_eq(t, watch.poll(files), .Wrong, "one that's imported is watched")
    for &issue in markup.issues {
        testing.expect_eq(t, issue.file, base, "which says the file")
    }
    put(t, base, "template base { label \"{gold}\" id=b }")
    testing.expect_eq(t, watch.poll(files), .Loaded, "and loaded")
    testing.expect_eq(t, ui_retained.find(ui, "s/b").count, 1, "again")
    put(t, main_path, "surface s { label x id=c }")
    testing.expect_eq(t, watch.poll(files), .Loaded, "without them")
    testing.expect_eq(t, files.imported.count, 0, "they aren't watched")
    return .Ok
}
