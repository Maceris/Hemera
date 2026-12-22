/**
 * vendor:ui_retained/scripts/watch's tests, run with hemera --test here. They write files in the folder they run in.
 */
package ui_retained_scripts_watch_tests

import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import tiers from "std:tiers"
import ui_retained from "vendor:ui_retained"
import ui_retained_scripts from "vendor:ui_retained/scripts"
import ui_retained_scripts_watch as watch from "vendor:ui_retained/scripts/watch"

/** The package's tier: Os, as what it tests is. */
PACKAGE_TIER :: tiers.Tier.Os

Data :: struct {
    gold : i32 = 4,
}

files_are_loaded_as_they_change #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new(ui_retained.Ui)
    ui^ = ui_retained.make()
    data :: new(Data)
    scripts :: ui_retained_scripts.make(ui, data) or_return testing.require(t, false, "Lua opens")
    defer {
        ui_retained_scripts.free_scripts(scripts)
        ui_retained.free_ui(ui)
        free(data)
        free(ui)
    }
    surface :: ui_retained.add_surface(ui, "s", ui_retained.Placement.{}, ui_retained.Spec.{})
        or_else ui_retained.Handle.{}
    label :: ui_retained.add(ui, surface, "l", ui_retained.Spec.{kind = .Label}) or_else ui_retained.Handle.{}
    path :: "ui_retained_scripts_watch_test.lua"
    _ = os.delete_file(path)
    defer _ = os.delete_file(path)
    files := watch.make(scripts)
    defer watch.free_files(&files)
    watch.add(&files, "a.lua", path)
    watch.add(&files, "missing.lua", "ui_retained_scripts_watch_missing.lua")
    testing.expect_eq(t, watch.poll(&files), .Unchanged, "a file that isn't there waits")
    put :: fn(t : ptr[mut testing.T], path : string, text : string) {
        testing.expect(t, os.write_entire_file(path, text) == null, "the file's written")
    }
    ui_retained_scripts.start_for_node(scripts, surface, "a.lua")
    ui_retained_scripts.clear_problems(scripts)
    put(t, path, "ui.set_text('s/l', data.gold .. ' first') await('never')")
    testing.expect_eq(t, watch.poll(&files), .Loaded, "one that is there is loaded")
    testing.expect_eq(t, watch.poll(&files), .Unchanged, "once")
    ui_retained_scripts.update(scripts, 0)
    testing.expect_eq(t, ui_retained.text_of(ui, label), "4 first", "and its node's script starts")
    put(t, path, "ui.set_text('s/l', ")
    testing.expect_eq(t, watch.poll(&files), .Wrong, "a change that's wrong is said")
    testing.expect_eq(t, watch.poll(&files), .Unchanged, "once too")
    if testing.expect_eq(t, scripts.problems.count, 1, "how") && scripts.problems.count > 0 {
        testing.expect(t, strings.starts_with(scripts.problems[0], "a.lua:1:"), "by the source's name")
    }
    put(t, path, "ui.set_text('s/l', 'second time')")
    testing.expect_eq(t, watch.poll(&files), .Loaded, "one that's right again is loaded")
    ui_retained_scripts.update(scripts, 0)
    testing.expect_eq(t, ui_retained.text_of(ui, label), "second time", "and starts it again")
    return .Ok
}
