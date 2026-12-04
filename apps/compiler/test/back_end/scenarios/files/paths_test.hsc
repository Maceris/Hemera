package files_test

import os from "std:os"
import runtime from "base:runtime"
import slices from "std:slices"
import strings from "std:strings"
import testing from "std:testing"
import time from "std:time"

/** Normalize a path, giving "" when it couldn't be; free what it gives with strings.free_string. */
normalized :: fn(path : string) -> string {
    match os.path_normalize(path) {
        case Ok(text) => return text
        case Error(error) => return "<out of memory>"
    }
}

/** Check a path normalizes to wanted. */
expect_normalized :: fn(t : ptr[mut testing.T], path : string, wanted : string, location := #caller_location) {
    text :: normalized(path)
    testing.expect_eq(t, text, wanted, "normalized", location = location)
    strings.free_string(text)
}

/** Check parts join to wanted. */
expect_joined :: fn(t : ptr[mut testing.T], a : string, b : string, wanted : string, location := #caller_location) {
    match os.path_join(a, b) {
        case Ok(text) => {
            testing.expect_eq(t, text, wanted, "joined", location = location)
            strings.free_string(text)
        }
        case Error(error) => testing.expect(t, false, "joined", location = location)
    }
}

takes_paths_apart #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, os.path_file_name("a/b.txt"), "b.txt", "the last part")
    testing.expect_eq(t, os.path_file_name("a/b/"), "b", "separators after it left out")
    testing.expect_eq(t, os.path_file_name("b"), "b", "a lone part")
    testing.expect_eq(t, os.path_file_name("/"), "", "a root has none")
    testing.expect_eq(t, os.path_file_name(""), "", "nor has nothing")
    testing.expect_eq(t, os.path_parent("a/b.txt"), "a", "the folder it's in")
    testing.expect_eq(t, os.path_parent("a/b//"), "a", "separators after the name left out")
    testing.expect_eq(t, os.path_parent("/a"), "/", "the root")
    testing.expect_eq(t, os.path_parent("/"), "/", "a root is its own parent")
    testing.expect_eq(t, os.path_parent("a"), "", "a lone part is in the current folder")
    testing.expect_eq(t, os.path_extension("dir/a.tar.gz"), ".gz", "from the last dot")
    testing.expect_eq(t, os.path_extension("a."), ".", "a dot alone")
    testing.expect_eq(t, os.path_extension(".profile"), "", "a dot only at the start isn't one")
    testing.expect_eq(t, os.path_extension("dir.d/file"), "", "a dot in a folder's name isn't the file's")
    testing.expect_eq(t, os.path_stem("dir/a.tar.gz"), "a.tar", "the name without its extension")
    testing.expect_eq(t, os.path_stem(".profile"), ".profile", "all of it, with none")
    testing.expect(t, os.path_is_absolute("/usr") != (OS == .Windows), "/usr is absolute but on Windows")
    testing.expect(t, !os.path_is_absolute("usr/bin"), "a relative path")
    #if OS == .Windows {
        testing.expect(t, os.path_is_absolute("C:\\Users"), "a drive and a separator")
        testing.expect(t, os.path_is_absolute("\\\\server\\share\\a"), "a UNC path")
        testing.expect(t, !os.path_is_absolute("C:a"), "a drive alone depends on its directory")
        testing.expect_eq(t, os.path_file_name("C:\\a\\b.txt"), "b.txt", "backslashes separate")
        testing.expect_eq(t, os.path_parent("C:\\a"), "C:\\", "a drive's root")
        testing.expect_eq(t, os.path_parent("C:\\"), "C:\\", "is its own parent")
        testing.expect_eq(t, os.path_parent("\\\\server\\share\\a"), "\\\\server\\share\\", "a share's root")
    }
    return .Ok
}

joins_and_normalizes_paths #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    expect_joined(t, "a", "b", "a/b")
    expect_joined(t, "a/", "/b", "a/b")
    expect_joined(t, "a//", "b/", "a/b")
    expect_joined(t, "", "b", "b")
    expect_joined(t, "a", "", "a")
    expect_joined(t, "/", "b", "/b")
    expect_joined(t, "a", "../b", "a/../b")
    three :: testing.require_ok(t, os.path_join("assets", "fonts/", "/mono.ttf"), "three parts")?
    testing.expect_eq(t, three, "assets/fonts/mono.ttf", "each joined by one separator")
    strings.free_string(three)
    expect_normalized(t, "a/./b/../c//", "a/c")
    expect_normalized(t, "/../a", "/a")
    expect_normalized(t, "../a/..", "..")
    expect_normalized(t, "../../a/b/../..", "../..")
    expect_normalized(t, "a/..", ".")
    expect_normalized(t, "", ".")
    expect_normalized(t, "./", ".")
    expect_normalized(t, "/", "/")
    expect_normalized(t, "a/b/c/../../d", "a/d")
    #if OS == .Windows {
        expect_normalized(t, "C:\\a\\..\\b\\.\\c", "C:/b/c")
        expect_normalized(t, "C:\\..", "C:/")
        expect_normalized(t, "C:a\\..\\..", "C:..")
        // Two separators start a UNC path, whose root is kept
        expect_normalized(t, "//a//b/", "//a//b")
    }
    #else {
        expect_normalized(t, "//a//b/", "/a/b")
    }
    return .Ok
}

PATHS_FOLDER :: "hemera_paths_test"

makes_walks_and_copies #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // Left over from a run that stopped part way
    for name in string.["deep/er/copy.txt", "deep/er/notes.txt", "deep/top.txt", "file"] {
        match os.path_join(PATHS_FOLDER, name) {
            case Ok(path) => {
                os.delete_file(path)
                strings.free_string(path)
            }
            case Error(error) => {}
        }
    }
    os.remove_directory("hemera_paths_test/deep/er")
    os.remove_directory("hemera_paths_test/deep")
    os.remove_directory(PATHS_FOLDER)
    testing.require(t, !os.exists(PATHS_FOLDER), "anything a run before left is cleared away")?

    testing.require_none(t, os.make_directories("hemera_paths_test/deep/er/"), "every folder on the way made")?
    testing.expect(t, os.is_directory("hemera_paths_test/deep/er"), "the last one there")
    testing.expect_none(t, os.make_directories("hemera_paths_test//deep"), "folders already there are fine")
    testing.require_none(t, os.write_entire_file("hemera_paths_test/file", "x"), "a file")?
    testing.expect_eq(t, os.make_directories("hemera_paths_test/file/below"), OsError.NotADirectory, "not through a file")

    // Bigger than copy_file's buffer, so it takes more than one read
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    for i in 0..<5000 {
        strings.builder_append_format(&builder, "line %\n", i)
    }
    contents :: strings.builder_string(&builder)
    testing.require_none(t, os.write_entire_file("hemera_paths_test/deep/er/notes.txt", contents), "notes")?
    testing.require_none(t, os.write_entire_file("hemera_paths_test/deep/top.txt", "top"), "top")?
    testing.require_none(t, os.copy_file("hemera_paths_test/deep/er/notes.txt", "hemera_paths_test/deep/er/copy.txt"), "copied")?
    copied :: testing.require_ok(t, os.read_entire_file("hemera_paths_test/deep/er/copy.txt"), "the copy read back")?
    testing.expect_eq(t, copied.count, contents.count, "as long")
    testing.expect(t, copied == contents, "the same bytes")
    strings.free_string(copied)
    testing.expect_eq(t, os.copy_file("hemera_paths_test/missing", "hemera_paths_test/x"), OsError.NotFound, "nothing to copy")

    tree :: testing.require_ok(t, os.list_directory_tree(PATHS_FOLDER), "everything beneath")?
    names : string[..]
    defer runtime.array_free(&names)
    for entry in tree {
        runtime.array_add(&names, entry.name)
    }
    // In the order the system gives them, so sorted to compare
    slices.sort_by(names[0..<names.count], name_less)
    wanted :: string.["deep", "deep/er", "deep/er/copy.txt", "deep/er/notes.txt", "deep/top.txt", "file"]
    testing.expect_same_items(t, names[0..<names.count], wanted[0..<wanted.count], "each entry, by its path beneath")
    for entry, index in tree {
        if entry.name == "deep/er" {
            // Before what's in it
            for other, other_index in tree {
                if strings.starts_with(other.name, "deep/er/") {
                    testing.expect_lt(t, index, other_index, "a folder before what's in it")
                }
            }
        }
        testing.expect_eq(t, entry.is_directory, entry.name == "deep" || entry.name == "deep/er", "which are folders")
    }
    os.free_directory_listing(tree)
    shallow :: testing.require_ok(t, os.list_directory_tree(PATHS_FOLDER, max_depth = 1), "one level")?
    testing.expect_eq(t, shallow.count, 2, "only what's in the folder itself")
    os.free_directory_listing(shallow)
    testing.expect_error(t, os.list_directory_tree("hemera_paths_test/missing"), OsError.NotFound, "no such folder")

    for name in string.["deep/er/copy.txt", "deep/er/notes.txt", "deep/top.txt", "file"] {
        path :: testing.require_ok(t, os.path_join(PATHS_FOLDER, name), "a path")?
        testing.expect_none(t, os.delete_file(path), "deleted")
        strings.free_string(path)
    }
    testing.expect_none(t, os.remove_directory("hemera_paths_test/deep/er"), "emptied")
    testing.expect_none(t, os.remove_directory("hemera_paths_test/deep"), "emptied")
    testing.expect_none(t, os.remove_directory(PATHS_FOLDER), "and the folder")
    return .Ok
}

/** Order names by their bytes. */
name_less :: fn(a : string, b : string) -> bool {
    return strings.compare(a, b) < 0
}

sleeps_and_counts_cpus #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_ge(t, os.cpu_count(), 1, "at least one CPU")
    start :: time.monotonic()
    os.sleep_milliseconds(30)
    slept :: time.since(start)
    nanoseconds :: slept.seconds * 1_000_000_000 + cast[i64](slept.nanos)
    testing.expect_ge(t, nanoseconds, 30_000_000, "at least as long as asked")
    // Nothing to wait for
    before :: time.monotonic()
    os.sleep(time.Duration.{seconds = -1})
    os.sleep(time.Duration.{})
    testing.expect_lt(t, time.since(before).seconds, 1, "a duration of 0 or less returns at once")
    return .Ok
}

reads_lines #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // A long line, past the reader's first buffer, then lines ended both ways, an empty one, and one with no end
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    for i in 0..<1000 {
        strings.builder_append(&builder, "0123456789")
    }
    strings.builder_append(&builder, "\nsecond\r\n\nlast")
    testing.require_none(t, os.write_entire_file("hemera_lines_test.txt", strings.builder_string(&builder)), "written")?
    defer os.delete_file("hemera_lines_test.txt")
    file :: testing.require_ok(t, os.open("hemera_lines_test.txt", .READ), "opened")?
    defer os.close(file)
    reader := os.make_line_reader(file)
    defer os.free_line_reader(&reader)
    first :: testing.require_ok(t, os.read_line(&reader), "the long line")?
    testing.expect_eq(t, (first or_else "").count, 10000, "all of it")
    testing.expect_eq(t, testing.require_ok(t, os.read_line(&reader), "the second")?, "second", "without \r\n")
    testing.expect_eq(t, testing.require_ok(t, os.read_line(&reader), "the third")?, "", "an empty line")
    testing.expect_eq(t, testing.require_ok(t, os.read_line(&reader), "the last")?, "last", "with no line feed")
    testing.expect_none(t, testing.require_ok(t, os.read_line(&reader), "the end")?, "then the end")
    testing.expect_none(t, testing.require_ok(t, os.read_line(&reader), "still the end")?, "and it stays there")
    input :: os.standard_input()
    #if OS == .Windows || OS == .Linux {
        testing.expect_ok(t, input, "standard input")
    }
    return .Ok
}
