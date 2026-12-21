package lua_os

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * lbaselib.c's loadfile and dofile as luaopen_fileloaders puts them in, through Lua snippets over files the tests
 * write, with C lua.exe's output for the same calls as the expectation (review3/libs' base.lua), but where noted.
 */

/** What a snippet printed, kept by snippet_output. */
SnippetOutput :: struct {
    /** The text; only the first count bytes mean anything. */
    bytes : u8[8192],
    /** How many of bytes hold text. */
    count : usize,
}

/** A lua_WriteFunction keeping output and error output alike in the SnippetOutput at ud, dropping what doesn't fit. */
snippet_output :: fn(ud : rawptr, s : string, toerror : bool) {
    out := cast[ptr[mut SnippetOutput]](ud)
    for ch in string_bytes(s) {
        if out.count >= out.bytes.count {
            return void
        }
        out.bytes[out.count] = ch
        out.count += 1
    }
}

/**
 * The prefix of every snippet: dir is the files' folder (a global the test sets), and P prints how many values it's
 * given and each, a function as "function" and dir's path taken out of a string, so lines don't depend on addresses
 * or where the folder is. A message naming a chunk by a path too long for LUA_IDSIZE starts "..." and ends with the
 * path's tail: it's cut to the file's name, which always starts "lb_".
 */
SNIPPET_PRELUDE :: "local function strip (s)\n"
    + "  local i = string.find(s, dir .. \"/\", 1, true)\n"
    + "  if i then return string.sub(s, 1, i - 1) .. string.sub(s, i + #dir + 1) end\n"
    + "  if string.sub(s, 1, 3) == \"...\" then\n"
    + "    local j = string.find(s, \"lb_\", 1, true)\n"
    + "    if j then return string.sub(s, j) end\n"
    + "  end\n"
    + "  return s\n"
    + "end\n"
    + "local function show (v)\n"
    + "  if type(v) == \"function\" then return \"function\" end\n"
    + "  if type(v) == \"string\" then return strip(v) end\n"
    + "  return tostring(v)\n"
    + "end\n"
    + "function P (...)\n"
    + "  local line = tostring(select(\"#\", ...))\n"
    + "  for i = 1, select(\"#\", ...) do line = line .. \"\\t\" .. show((select(i, ...))) end\n"
    + "  print(line)\n"
    + "end\n"
    + "function f (name) return dir .. \"/\" .. name end\n"

/**
 * Runs SNIPPET_PRELUDE then code, as the chunk "=snippet", in a new state with the standard libraries and
 * luaopen_fileloaders (or with oslibs, io and os too: luaL_openoslibs), the global dir set to folder, and checks what
 * it printed is expected (a raise out of it adds "ERROR: <message>").
 */
expect_base_snippet :: fn(
    t : ptr[mut testing.T],
    folder #escaping : string,
    code : string,
    expected : string,
    location := #caller_location,
    oslibs := false
) -> testing.Outcome {
    out := runtime.new(SnippetOutput)
    defer runtime.free(out)
    L := testing.require_some(t, lua.luaL_newstate(), "a state is made", location)?
    defer lua.lua_close(L)
    lua.lua_setwritef(L, snippet_output, cast[rawptr](out))
    text := strings.format("%\n%", SNIPPET_PRELUDE, code) or_else ""
    defer strings.free_string(text)
    match run_base_snippet(L, folder, text, oslibs) {
        case Ok(s) => {
            if s != lua.LUA_OK {
                snippet_output(cast[rawptr](out), "ERROR: ", false)
                match lua.lua_tostring(L, -1) {
                    case Ok(message) => snippet_output(cast[rawptr](out), message or_else "(not a string)", false)
                    case Error(thrown) => lua.Thrown_release(thrown)
                }
                snippet_output(cast[rawptr](out), "\n", false)
            }
        }
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "the snippet raised outside its protected call", location)
        }
    }
    testing.expect(t, out.count < out.bytes.count, "the output fits", location)
    testing.expect_eq(t, string_of(&out.bytes[0], out.count), expected, "what the snippet printed", location)
    return .Ok
}

/**
 * Opens the libraries and the file loaders in L (and io and os with oslibs, luaL_openoslibs), sets dir, and runs text
 * in protected mode: the status.
 */
run_base_snippet :: fn(
    L : ptr[mut lua.lua_State],
    folder #escaping : string,
    text #escaping : string,
    oslibs : bool
) -> Result[i32, lua.Thrown] {
    lua.luaL_openlibs(L)?
    if oslibs {
        luaL_openoslibs(L)?
    }
    else {
        luaopen_fileloaders(L)?
    }
    _ = lua.lua_pushstring(L, folder)?
    lua.lua_setglobal(L, "dir")?
    status := lua.luaL_loadbufferx(L, text, text.count, "=snippet", "t")?
    if status != lua.LUA_OK {
        return .Ok(status)
    }
    return lua.lua_pcall(L, 0, 0, 0)
}

/** The files the snippets load, by name, each with its bytes. */
BASE_FILES :: string.[
    "lb_bom.lua", "\u{FEFF}return 'bom'\n",
    "lb_hash.lua", "#!/usr/bin/lua\nreturn 'hash', 2\n",
    "lb_bad.lua", "\n\nx = = 1\n",
    "lb_empty.lua", "",
    "lb_onlyhash.lua", "#only a comment",
    "lb_bomhash.lua", "\u{FEFF}# comment\nerror('line?')\n",
    "lb_crlf.lua", "local s = [[a\r\nb]]\r\nlocal t = 'x\\\r\ny'\r\nreturn #s, #t, s, t\r\n",
    "lb_ctrlz.lua", "return 'z'\u{1A} garbage that is not lua\n",
    "lb_esc.lua", "\u{1B}Lua junk",
    "lb_hashesc.lua", "#comment\n\u{1B}Lua junk",
    "lb_env.lua", "return y\n"
]

/** A folder holding BASE_FILES, and lb_partbom.lua: a BOM's first two bytes, then a chunk. */
BaseFolder :: struct {
    path : string,
}

/** Makes a temporary folder and writes the files in it; remove it with remove_base_folder. */
make_base_folder :: fn(t : ptr[mut testing.T]) -> Result[BaseFolder, testing.Stopped] {
    folder : BaseFolder
    folder.path = testing.require_ok(t, os.make_temporary_directory("lua_os_base"), "a temporary folder is made")?
    i : usize = 0
    loop {
        if i + 1 >= BASE_FILES.count {
            break
        }
        write_base_file(t, folder.path, BASE_FILES[i], BASE_FILES[i + 1])?
        i += 2
    }
    // 0xEF 0xBB without the 0xBF: no string literal holds these bytes alone, as they aren't UTF-8
    partbom : u8[16]
    partbom[0] = 0xEF
    partbom[1] = 0xBB
    rest :: string_bytes("return 1\n")
    for ch, j in rest {
        if j + 2 < partbom.count {
            partbom[j + 2] = ch
        }
    }
    write_base_file(t, folder.path, "lb_partbom.lua", string_of(&partbom[0], rest.count + 2))?
    return .Ok(folder)
}

/** Writes text as the file name in folder. */
write_base_file :: fn(t : ptr[mut testing.T], folder : string, name : string, text : string) -> testing.Outcome {
    path := strings.format("%/%", folder, name) or_else ""
    defer strings.free_string(path)
    testing.require_none(t, os.write_entire_file(path, text), "a file writes")?
    return .Ok
}

/** Deletes the folder's files, then the folder. */
remove_base_folder :: fn(folder : BaseFolder) {
    match os.list_directory(folder.path) {
        case Ok(entries) => {
            for entry in entries {
                path := strings.format("%/%", folder.path, entry.name) or_else ""
                _ = os.delete_file(path)
                strings.free_string(path)
            }
            os.free_directory_listing(entries)
        }
        case Error(error) => {}
    }
    _ = os.remove_directory(folder.path)
    strings.free_string(folder.path)
}

/** loadfile: a BOM and a '#' line skipped, line numbers kept, modes, env, and a missing file. */
loadfile_reads_files_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(loadfile(f("lb_none.lua")))
        \\P(loadfile(f("lb_bom.lua"))())
        \\P(loadfile(f("lb_hash.lua"))())
        \\P(loadfile(f("lb_bad.lua")))
        \\P(loadfile(f("lb_hash.lua"), "b"))
        \\P(loadfile(f("lb_hash.lua"), "t", {}))
        \\P(loadfile(f("lb_partbom.lua")))
        \\P(loadfile(f("lb_empty.lua")))
        \\P(loadfile(f("lb_onlyhash.lua")))
        \\P(pcall(loadfile(f("lb_bomhash.lua"))))
        \\local a, b, s, t = loadfile(f("lb_crlf.lua"))()
        \\P(a, b, s == "a\nb", t == "x\ny")
        \\P(loadfile(f("lb_env.lua"), "t", {y = 7})())
        \\P(loadfile(f("lb_env.lua"))())
        \\y = 8
        \\P(pcall(loadfile(f("lb_env.lua"), nil, nil)))
        \\P(loadfile(f("lb_env.lua"), "bt")())
    expected :: "2\tnil\tcannot open lb_none.lua: No such file or directory\n"
        + "1\tbom\n"
        + "2\thash\t2\n"
        + "2\tnil\tlb_bad.lua:3: unexpected symbol near '='\n"
        + "2\tnil\tattempt to load a text chunk (mode is 'b')\n"
        + "1\tfunction\n"
        + "2\tnil\tlb_partbom.lua:1: unexpected symbol near '<\\239>'\n"
        + "1\tfunction\n"
        + "1\tfunction\n"
        + "2\tfalse\tlb_bomhash.lua:2: line?\n"
        + "4\t3\t3\ttrue\ttrue\n"
        + "1\t7\n"
        + "1\tnil\n"
        + "2\tfalse\tlb_env.lua:1: attempt to index a nil value (upvalue '_ENV')\n"
        + "1\t8\n"
    return expect_base_snippet(t, folder.path, code, expected)
}

/** getMode: 'B' is refused, but only before a '\0', where upstream's C string ends (l3_review libs 2). */
loadfile_checks_its_mode_as_a_c_string #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(pcall(loadfile, "x", "B"))
        \\P(pcall(loadfile, "x", "tB"))
        \\P(loadfile(f("lb_hash.lua"), "t\0B"))
        \\P(loadfile(f("lb_hash.lua"), "\0t"))
        \\P(load("return 1", "x", "t\0B"))
    expected :: "2\tfalse\tbad argument #2 to 'loadfile' (invalid mode)\n"
        + "2\tfalse\tbad argument #2 to 'loadfile' (invalid mode)\n"
        + "1\tfunction\n"
        + "2\tnil\tattempt to load a text chunk (mode is '')\n"
        + "1\tfunction\n"
    return expect_base_snippet(t, folder.path, code, expected)
}

/** Binary chunks: refused by mode 't' (after a '#' line too), and checked by lundump's header with 'b'. */
loadfile_meets_binary_chunks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(loadfile(f("lb_esc.lua"), "t"))
        \\P(loadfile(f("lb_hashesc.lua"), "t"))
        \\P(loadfile(f("lb_esc.lua")))
        \\P(loadfile(f("lb_hashesc.lua"), "b"))
        \\P(load("\27Lua junk"))
        \\P(load("\27Lua junk", "=bin", "b"))
        \\P(load("\27Lua junk", "@file.luac"))
        \\P(pcall(dofile, f("lb_esc.lua")))
    expected :: "2\tnil\tattempt to load a binary chunk (mode is 't')\n"
        + "2\tnil\tattempt to load a binary chunk (mode is 't')\n"
        // lundump's checks of the header: "Lua" then the version byte, ' ' here, not 0x55
        + "2\tnil\tlb_esc.lua: bad binary format (version mismatch)\n"
        + "2\tnil\tlb_hashesc.lua: bad binary format (version mismatch)\n"
        + "2\tnil\tbinary string: bad binary format (version mismatch)\n"
        + "2\tnil\tbin: bad binary format (version mismatch)\n"
        + "2\tnil\tfile.luac: bad binary format (version mismatch)\n"
        + "2\tfalse\tlb_esc.lua: bad binary format (version mismatch)\n"
    return expect_base_snippet(t, folder.path, code, expected)
}

/** dofile: every result the chunk returns, errors raised as they are, and what the port reads differently. */
dofile_runs_files_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(dofile(f("lb_hash.lua")))
        \\P(select("#", dofile(f("lb_empty.lua"))))
        \\P(pcall(dofile, f("lb_none.lua")))
        \\P(pcall(dofile, f("lb_bad.lua")))
        \\P(pcall(dofile, f("lb_bomhash.lua")))
        \\P(loadfile(f("lb_ctrlz.lua")))
        \\P(type(loadfile), type(dofile))
        \\local m = select(2, loadfile(dir))
        \\P(string.sub(m, 1, 7) == "cannot ")
    expected :: "2\thash\t2\n"
        + "1\t0\n"
        + "2\tfalse\tcannot open lb_none.lua: No such file or directory\n"
        + "2\tfalse\tlb_bad.lua:3: unexpected symbol near '='\n"
        + "2\tfalse\tlb_bomhash.lua:2: line?\n"
        // Upstream: lua.exe's text mode ends the file at Ctrl-Z and loads "return 'z'" (luaL_loadfilex's doc)
        + "2\tnil\tlb_ctrlz.lua:1: <eof> expected near '<\\26>'\n"
        + "2\tfunction\tfunction\n"
        // a folder can't be read as a chunk: the message's reason is the platform's (oserror_text's doc)
        + "1\ttrue\n"
    return expect_base_snippet(t, folder.path, code, expected)
}
