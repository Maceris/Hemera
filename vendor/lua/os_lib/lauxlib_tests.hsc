package lua_os

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * The file loaders' reading, as lauxlib.c's: a BOM and a '#' first line skipped, and getF's blocks. Upstream's
 * behavior is the expectation; the files are written to a temporary folder.
 */

/** A LoadF over a file the test wrote, and where the file is, to remove afterwards. */
TestFile :: struct {
    lf : ptr[mut LoadF],
    folder : string,
    path : string,
}

/** A LoadF over a new file holding text, in a new temporary folder; give it back with close_loadf. */
open_loadf :: fn(t : ptr[mut testing.T], text : string) -> Result[TestFile, testing.Stopped] {
    file : TestFile
    file.folder = testing.require_ok(t, os.make_temporary_directory("lua_os_loadf"), "a temporary folder is made")?
    file.path = strings.format("%/chunk.lua", file.folder) or_else ""
    testing.require_none(t, os.write_entire_file(file.path, text), "the file writes")?
    file.lf = runtime.new(LoadF)
    file.lf.f = testing.require_ok(t, os.open(file.path, .READ), "the file opens")?
    return .Ok(file)
}

/** Closes the file, frees its LoadF, and removes it and its folder. */
close_loadf :: fn(file : TestFile) {
    os.close(file.lf.f)
    runtime.free(file.lf)
    _ = os.delete_file(file.path)
    _ = os.remove_directory(file.folder)
    strings.free_string(file.path)
    strings.free_string(file.folder)
}

skips_a_bom #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    file := open_loadf(t, "\u{FEFF}x = 1")?
    lf := file.lf
    defer close_loadf(file)
    c : i32 = 0
    testing.expect_eq(t, skipcomment(lf, &c), 0, "no '#' line")
    testing.expect_eq(t, c, cast[i32]('x'), "the first character past the BOM")
    return .Ok
}

keeps_an_incomplete_bom_s_first_byte #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // 0xEF then not 0xBB: upstream gives 0xEF, which no chunk starts with, so the parse fails
    file := open_loadf(t, "\u{EF}x")?
    lf := file.lf
    defer close_loadf(file)
    testing.expect_eq(t, skipBOM(lf), 0xC3, "the first byte, whatever follows (U+00EF is C3 AF in UTF-8)")
    return .Ok
}

skips_a_hash_first_line #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    file := open_loadf(t, "#!/usr/bin/lua\nprint(1)\n")?
    lf := file.lf
    defer close_loadf(file)
    c : i32 = 0
    testing.expect_eq(t, skipcomment(lf, &c), 1, "the '#' line is skipped")
    testing.expect_eq(t, c, cast[i32]('p'), "c is the next line's first character")
    return .Ok
}

gives_eof_for_a_file_of_only_a_hash_line #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    file := open_loadf(t, "# nothing else")?
    lf := file.lf
    defer close_loadf(file)
    c : i32 = 0
    testing.expect_eq(t, skipcomment(lf, &c), 1, "the line is skipped")
    testing.expect_eq(t, c, EOF, "then the end")
    testing.expect(t, lf.eof, "as feof")
    return .Ok
}

reads_blocks_then_the_end #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // BUFSIZ and a few more bytes: two blocks, then the end
    text := strings.make_builder()
    defer strings.free_builder(&text)
    for i in 0..<BUFSIZ + 3 {
        strings.builder_append(&text, "a")
    }
    file := open_loadf(t, strings.builder_string(&text))?
    lf := file.lf
    defer close_loadf(file)
    lf.buff[0] = 'z'
    lf.n = 1
    L := testing.require_some(t, lua.lua_newstate(context.allocator, 0), "a state is made")?
    defer lua.lua_close(L)
    size : usize = 0
    first := read_block(L, lf, &size)
    testing.expect_eq(t, first, "z", "the pre-read characters first")
    second := read_block(L, lf, &size)
    testing.expect_eq(t, second.count, BUFSIZ, "a whole block")
    third := read_block(L, lf, &size)
    testing.expect_eq(t, third, "aaa", "what's left")
    end := read_block(L, lf, &size)
    testing.expect_eq(t, size, 0, "the end has size 0")
    testing.expect_eq(t, end.count, 0, "and no bytes")
    return .Ok
}

names_os_errors_as_strerror #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, oserror_text(.NotFound), "No such file or directory", "fopen's usual failure, as glibc")
    testing.expect_eq(t, oserror_text(.AccessDenied), "Permission denied", "EACCES")
    return .Ok
}

/** getF's next block over lf, or "" if it raised (it never does: it reads no Lua value). */
read_block :: fn(L : ptr[mut lua.lua_State], lf : ptr[mut LoadF], size : ptr[mut usize]) -> string {
    match getF(L, cast[rawptr](lf), size) {
        case Ok(block) => return block
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            return ""
        }
    }
}

/*
 * luaL_loadfilex through lua_load: the status, and what it leaves on the stack, as C Lua's for the same files
 */

/** A file the test wrote in a temporary folder, by its path, to load; remove it with remove_chunk_file. */
ChunkFile :: struct {
    folder : string,
    path : string,
}

/** Writes text to a new file in a new temporary folder. */
write_chunk_file :: fn(t : ptr[mut testing.T], text : string) -> Result[ChunkFile, testing.Stopped] {
    file : ChunkFile
    file.folder = testing.require_ok(t, os.make_temporary_directory("lua_os_load"), "a temporary folder is made")?
    file.path = strings.format("%/chunk.lua", file.folder) or_else ""
    testing.require_none(t, os.write_entire_file(file.path, text), "the file writes")?
    return .Ok(file)
}

/** Removes the file and its folder. */
remove_chunk_file :: fn(file : ChunkFile) {
    _ = os.delete_file(file.path)
    _ = os.remove_directory(file.folder)
    strings.free_string(file.path)
    strings.free_string(file.folder)
}

/**
 * Loads path (standard input for null) with mode into L: the status, and the message on the top for an error
 * (copied, the caller frees it), checking the file's name is gone and one value was pushed.
 */
load_status :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua.lua_State],
    path : string?,
    mode #escaping : string?,
    message : ptr[mut string]
) -> i32 {
    top := lua.lua_gettop(L)
    match luaL_loadfilex(L, path, mode) {
        case Ok(status) => {
            testing.expect_eq(t, lua.lua_gettop(L), top + 1, "the function or the message is left, the name gone")
            if status != lua.LUA_OK {
                match lua.lua_tostring(L, -1) {
                    case Ok(text) => message^ = strings.clone(text or_else "") or_else ""
                    case Error(thrown) => lua.Thrown_release(thrown)
                }
            }
            else {
                testing.expect_eq(t, lua.lua_type(L, -1), lua.LUA_TFUNCTION, "a function is left")
            }
            match lua.lua_settop(L, top) {
                case Ok => {}
                case Error(thrown) => lua.Thrown_release(thrown)
            }
            return status
        }
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "luaL_loadfilex raised")
            return -1
        }
    }
}

loads_a_file #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, lua.lua_newstate(context.allocator, 0), "a state is made")?
    defer lua.lua_close(L)
    file := write_chunk_file(t, "\u{FEFF}#!/usr/bin/lua\nreturn 1 + 2\n")?
    defer remove_chunk_file(file)
    message := ""
    testing.expect_eq(t, load_status(t, L, file.path, null, &message), lua.LUA_OK, "a BOM and a '#' line are skipped")
    return .Ok
}

keeps_line_numbers_past_a_hash_line #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, lua.lua_newstate(context.allocator, 0), "a state is made")?
    defer lua.lua_close(L)
    file := write_chunk_file(t, "#!/usr/bin/lua\nx = = 1\n")?
    defer remove_chunk_file(file)
    message := ""
    testing.expect_eq(t, load_status(t, L, file.path, null, &message), lua.LUA_ERRSYNTAX, "a syntax error")
    defer strings.free_string(message)
    testing.expect(
        t,
        strings.ends_with(message, "chunk.lua:2: unexpected symbol near '='"),
        "line 2, as the '#' line's newline is kept"
    )
    // luaO_chunkid keeps "@" and the path whole when they fit in LUA_IDSIZE, as a short temporary folder's may
    if file.path.count + 1 > lua.LUA_IDSIZE {
        testing.expect(
            t,
            strings.starts_with(message, "..."),
            "the chunk is named by its path, cut to LUA_IDSIZE from the left"
        )
    }
    else {
        testing.expect(t, strings.starts_with(message, file.path), "the chunk is named by its whole path")
    }
    return .Ok
}

reports_a_missing_file #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, lua.lua_newstate(context.allocator, 0), "a state is made")?
    defer lua.lua_close(L)
    message := ""
    status := load_status(t, L, "no_such_file_for_lua_os.lua", "bt", &message)
    defer strings.free_string(message)
    testing.expect_eq(t, status, lua.LUA_ERRFILE, "LUA_ERRFILE")
    testing.expect_eq(
        t,
        message,
        "cannot open no_such_file_for_lua_os.lua: No such file or directory",
        "upstream's message, with glibc's strerror"
    )
    return .Ok
}

refuses_a_binary_chunk_in_text_mode #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, lua.lua_newstate(context.allocator, 0), "a state is made")?
    defer lua.lua_close(L)
    file := write_chunk_file(t, "\u{1B}Lua garbage")?
    defer remove_chunk_file(file)
    message := ""
    testing.expect_eq(t, load_status(t, L, file.path, "t", &message), lua.LUA_ERRSYNTAX, "a binary chunk")
    defer strings.free_string(message)
    testing.expect_eq(
        t,
        message,
        "attempt to load a binary chunk (mode is 't')",
        "lua_load's check of the mode, with no position"
    )
    return .Ok
}

/** errfile's messages: a reason after ": " when there's one, none for a read error (upstream's errno is 0 there). */
words_file_errors_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, lua.lua_newstate(context.allocator, 0), "a state is made")?
    defer lua.lua_close(L)
    expect_errfile(t, L, "open", .NotFound, "cannot open some.lua: No such file or directory")
    expect_errfile(t, L, "reopen", .AccessDenied, "cannot reopen some.lua: Permission denied")
    expect_errfile(t, L, "read", null, "cannot read some.lua")
    return .Ok
}

/** errfile's message for "@some.lua" pushed with what and err, checking the name is replaced by it. */
expect_errfile :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua.lua_State],
    what : string,
    err : os.OsError?,
    expected : string,
    location := #caller_location
) {
    top := lua.lua_gettop(L)
    match errfile_after_name(L, what, err) {
        case Ok(text) => {
            testing.expect_eq(t, text, expected, "the message", location)
            testing.expect_eq(t, lua.lua_gettop(L), top + 1, "the message in the name's place", location)
            strings.free_string(text)
        }
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "errfile raised", location)
        }
    }
    match lua.lua_settop(L, top) {
        case Ok => {}
        case Error(thrown) => lua.Thrown_release(thrown)
    }
}

/** Pushes "@some.lua", calls errfile on it, and copies the message it leaves (the caller frees it). */
errfile_after_name :: fn(L : ptr[mut lua.lua_State], what : string, err : os.OsError?) -> Result[string, lua.Thrown] {
    _ = lua.lua_pushliteral(L, "@some.lua")?
    status := errfile(L, what, lua.lua_gettop(L), err)?
    lua.lua_assert(status == lua.LUA_ERRFILE)
    text := lua.lua_tostring(L, -1)? or_else ""
    return .Ok(strings.clone(text) or_else "")
}
