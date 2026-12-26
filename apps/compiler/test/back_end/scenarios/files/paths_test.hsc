package files_test

import runtime from "base:runtime"
import os from "std:os"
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

takes_paths_apart #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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

joins_and_normalizes_paths #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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

makes_walks_and_copies #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
    testing.expect_eq(
        t,
        os.make_directories("hemera_paths_test/file/below"),
        OsError.NotADirectory,
        "not through a file"
    )

    // Bigger than copy_file's buffer, so it takes more than one read
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    for i in 0..<5000 {
        strings.builder_append_format(&builder, "line %\n", i)
    }
    contents :: strings.builder_string(&builder)
    testing.require_none(t, os.write_entire_file("hemera_paths_test/deep/er/notes.txt", contents), "notes")?
    testing.require_none(t, os.write_entire_file("hemera_paths_test/deep/top.txt", "top"), "top")?
    testing.require_none(
        t,
        os.copy_file("hemera_paths_test/deep/er/notes.txt", "hemera_paths_test/deep/er/copy.txt"),
        "copied"
    )?
    copied :: testing.require_ok(t, os.read_entire_file("hemera_paths_test/deep/er/copy.txt"), "the copy read back")?
    testing.expect_eq(t, copied.count, contents.count, "as long")
    testing.expect(t, copied == contents, "the same bytes")
    strings.free_string(copied)
    testing.expect_eq(
        t,
        os.copy_file("hemera_paths_test/missing", "hemera_paths_test/x"),
        OsError.NotFound,
        "nothing to copy"
    )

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

sleeps_and_counts_cpus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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

reads_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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

makes_temporary_files #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder :: testing.require_ok(t, os.temporary_directory(), "the folder for temporary files")?
    testing.expect(t, os.is_directory(folder), "is there")
    testing.expect(t, os.path_is_absolute(folder), "and absolute")
    strings.free_string(folder)

    first :: testing.require_ok(t, os.make_temporary_file("hemera-test"), "a temporary file")?
    second :: testing.require_ok(t, os.make_temporary_file("hemera-test"), "another")?
    testing.expect(t, first.path != second.path, "each with a name of its own")
    testing.expect(t, strings.starts_with(os.path_file_name(first.path), "hemera-test-"), "starting with the prefix")
    testing.expect_eq(t, os.path_file_name(first.path).count, 12 + 16, "then 16 hex digits")
    testing.expect_none(t, os.write(first.file, "kept"), "written")
    testing.expect_eq(t, testing.require_ok(t, os.read_entire_file(first.path), "read back")?, "kept", "the same")
    // Made only where nothing is
    testing.expect_error(t, os.open(second.path, .CREATE_NEW), OsError.AlreadyExists, "not over a file that's there")
    path_copy :: testing.require_ok(t, strings.clone(first.path), "its path")?
    testing.expect_none(t, os.remove_temporary_file(first), "removed")
    testing.expect_none(t, os.remove_temporary_file(second), "removed")
    testing.expect(t, !os.exists(path_copy), "and gone")
    strings.free_string(path_copy)
    testing.expect_error(t, os.make_temporary_file("a/b"), OsError.InvalidPath, "a prefix is a name")

    directory :: testing.require_ok(t, os.make_temporary_directory("hemera-test"), "a temporary folder")?
    testing.expect(t, os.is_directory(directory), "made")
    inside :: testing.require_ok(t, os.make_temporary_file("inner", directory), "a file in it")?
    testing.expect_eq(t, os.path_parent(inside.path), directory, "in that folder")
    testing.expect_none(t, os.remove_temporary_file(inside), "removed")
    testing.expect_none(t, os.remove_directory(directory), "and the folder")
    strings.free_string(directory)
    return .Ok
}

tells_metadata #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    temporary :: testing.require_ok(t, os.make_temporary_file("hemera-metadata"), "a file")?
    testing.expect_none(t, os.write(temporary.file, "twelve bytes"), "written")
    found :: testing.require_ok(t, os.metadata(temporary.path), "its metadata")?
    testing.expect_eq(t, found.kind, os.PathKind.FILE, "a file")
    testing.expect_eq(t, found.size, 12, "its size")
    modified :: testing.require_some(t, found.modified, "when it changed")?
    now :: testing.require_ok(t, time.now(), "the time")?
    testing.expect_lt(t, time.between(modified, now).seconds, 60, "just now, by the same clock")
    testing.expect_gt(t, time.between(modified, now).seconds, -60, "not in the future")
    folder :: testing.require_ok(t, os.metadata(os.path_parent(temporary.path)), "its folder's")?
    testing.expect_eq(t, folder.kind, os.PathKind.DIRECTORY, "a folder")
    testing.expect_eq(t, folder.size, 0, "of no size")
    os.remove_temporary_file(temporary)
    testing.expect_error(t, os.metadata("hemera_no_such_file"), OsError.NotFound, "nothing there")
    return .Ok
}

sets_and_lists_the_environment #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.require_none(t, os.set_environment("HEMERA_SET_TEST", "first"), "set")?
    testing.require_none(t, os.set_environment("HEMERA_SET_TEST", "zwëi"), "set again")?
    value :: testing.require_ok(t, os.get_environment("HEMERA_SET_TEST"), "read back")?
    testing.expect_eq(t, value, "zwëi", "the last value, beyond ASCII")
    strings.free_string(value)
    testing.require_none(t, os.set_environment("HEMERA_EMPTY_TEST", ""), "set empty")?
    empty :: testing.require_ok(t, os.get_environment("HEMERA_EMPTY_TEST"), "set but empty")?
    testing.expect_eq(t, empty, "", "empty")

    listing :: testing.require_ok(t, os.list_environment(), "every variable")?
    found := 0
    for variable in listing {
        if variable.name == "HEMERA_SET_TEST" {
            found += 1
            testing.expect_eq(t, variable.value, "zwëi", "its value")
        }
        if variable.name == "HEMERA_FILES_TEST" {
            testing.expect_eq(t, variable.value, "héllo", "what the test set before it ran")
        }
        testing.expect(t, variable.name.count > 0, "every name has something")
    }
    testing.expect_eq(t, found, 1, "listed once")
    testing.expect_gt(t, listing.count, 1, "among others")
    os.free_environment_list(listing)

    testing.require_none(t, os.unset_environment("HEMERA_SET_TEST"), "removed")?
    testing.require_none(t, os.unset_environment("HEMERA_EMPTY_TEST"), "removed")?
    testing.expect_none(t, os.unset_environment("HEMERA_SET_TEST"), "removing it again is fine")
    testing.expect_error(t, os.get_environment("HEMERA_SET_TEST"), OsError.NotFound, "gone")
    testing.expect_eq(t, os.set_environment("", "x"), OsError.InvalidName, "no empty name")
    testing.expect_eq(t, os.set_environment("A=B", "x"), OsError.InvalidName, "nor one with =")
    return .Ok
}

/** Check where a user's data goes with an environment variable set to a value. */
expect_user_data :: fn(
    t : ptr[mut testing.T],
    name : string,
    value : string,
    wanted : string,
    location := #caller_location
) {
    testing.expect_none(t, os.set_environment(name, value), "the variable's set", location = location)
    match os.user_data_directory() {
        case Ok(folder) => {
            testing.expect_eq(t, folder, wanted, "the folder", location = location)
            strings.free_string(folder)
        }
        case Error(error) => testing.expect(t, wanted.count == 0, "there's a folder", location = location)
    }
}

finds_where_a_users_data_goes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    #if OS == .Windows {
        kept :: testing.require_ok(t, os.get_environment("LOCALAPPDATA"), "Windows sets it")?
        defer strings.free_string(kept)
        expect_user_data(t, "LOCALAPPDATA", "C:\\Users\\me\\Local", "C:\\Users\\me\\Local")
        expect_user_data(t, "LOCALAPPDATA", "Local", "")
        testing.expect_none(t, os.unset_environment("LOCALAPPDATA"), "taken away")
        testing.expect_error(t, os.user_data_directory(), os.OsError.NotFound, "there's none to find")
        testing.expect_none(t, os.set_environment("LOCALAPPDATA", kept), "put back")
    }
    #else_if OS == .Linux {
        expect_user_data(t, "XDG_DATA_HOME", "/data", "/data")
        testing.expect_none(t, os.set_environment("HOME", "/home/me"), "a home")
        expect_user_data(t, "XDG_DATA_HOME", "data", "/home/me/.local/share")
        testing.expect_none(t, os.unset_environment("XDG_DATA_HOME"), "taken away")
        expect_user_data(t, "HOME", "/home/you", "/home/you/.local/share")
    }
    #else_if OS == .Mac {
        expect_user_data(t, "HOME", "/Users/me", "/Users/me/Library/Application Support")
    }
    return .Ok
}
