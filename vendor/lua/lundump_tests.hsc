package lua

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of ldump.hsc and lundump.hsc, with upstream's behavior as the expectation: dumps byte for byte against the C
 * build's luac (testdata/luac/<name>.luac, and <name>.s.luac with -s, made by
 * D:\Documents\Programming\lua\build\jumptable\luac.exe from the same <name>.lua: the format follows the target's
 * sizes, which 64-bit Windows and Linux share), C-made chunks loading and running, round trips through string.dump
 * and load, malformed chunks giving upstream's messages (C lua.exe's output for the same snippets), fixed buffers, the
 * writer's blocks, and loads with each allocation failing in turn.
 *
 * Not here: the verifier's rules, each rejecting a hand-made chunk, and the L5 review's four chunks that stopped the
 * VM (lverify_tests.hsc).
 */

/** Room for the largest dump of the corpus (bigk.luac, 8.5 KB), with some to spare. */
DUMP_BYTES :: 16384

/**
 * What a dump wrote: its bytes, how many calls the writer had, how many of them had a block of 0 bytes (the end's
 * included), and whether it was told the dump ended.
 */
DumpCapture :: struct {
    bytes        : u8[DUMP_BYTES],
    count        : usize,
    calls        : i32,
    empty_blocks : i32,
    ended        : bool,
}

/**
 * The tests' lua_Writer: appends the block to the DumpCapture at ud; a null block marks the end. A dump past
 * DUMP_BYTES gives 1, which stops it, as a writer's error does.
 */
capture_dump :: fn(L : ptr[mut lua_State], p : rawptr, sz : usize, ud : rawptr) -> Result[i32, Thrown] {
    c := cast[ptr[mut DumpCapture]](ud)
    c.calls += 1
    if sz == 0 {
        c.empty_blocks += 1
    }
    if p == null {
        c.ended = true
        return .Ok(0)
    }
    for b in string_bytes(string_of(cast[ptr[u8]](p), sz)) {
        if c.count >= c.bytes.count {
            return .Ok(1)
        }
        c.bytes[c.count] = b
        c.count += 1
    }
    return .Ok(0)
}

/** Dumps the function on L's top into c, from empty, and gives lua_dump's status; the stack is left as it was. */
dump_into :: fn(L : ptr[mut lua_State], c : ptr[mut DumpCapture], strip : i32) -> i32 {
    c.count = 0
    c.calls = 0
    c.empty_blocks = 0
    c.ended = false
    top := lua_gettop(L)
    status := test_ok(lua_dump(L, capture_dump, cast[rawptr](c), strip))
    if lua_gettop(L) != top {
        abort_state("lua_dump changed the stack's top")
    }
    return status
}

/** c's bytes so far. */
dump_bytes_of :: fn(c : ptr[DumpCapture]) -> u8[] {
    if c.count == 0 {
        return string_bytes("")
    }
    return string_bytes(string_of(&c.bytes[0], c.count))
}

/**
 * Checks got is expected byte for byte, noting the first difference when it isn't.
 *
 * @return Whether they're the same.
 */
expect_same_bytes :: fn(
    t : ptr[mut testing.T],
    got : u8[],
    expected : u8[],
    what : string,
    location := #caller_location
) -> bool {
    first : usize = 0
    loop {
        if first >= got.count || first >= expected.count || got[first] != expected[first] {
            break
        }
        first += 1
    }
    if first == got.count && first == expected.count {
        return true
    }
    testing.note(t, "%: % bytes, expected %; the first difference at byte %", what, got.count, expected.count, first)
    testing.fail(t, "the bytes aren't the C build's", location)
    testing.end_note(t)
    return false
}

/** A new DumpCapture on the heap; free it with free_capture. */
new_capture :: fn() -> ptr[mut DumpCapture] {
    c, error :: runtime.new_aligned(DumpCapture, align_of(DumpCapture), context.allocator)
    if error != null {
        abort_state("no memory for a capture")
    }
    c.count = 0
    return c
}

/** Frees a new_capture's DumpCapture. */
free_capture :: fn(c : ptr[mut DumpCapture]) {
    runtime.free_aligned(c, align_of(DumpCapture), context.allocator)
}

/**
 * Loads chunk (text or binary) as name with mode, pushing the function or the message.
 *
 * @param chunk Kept by the caller till the state is closed when mode has 'B' (a fixed buffer).
 * @return lua_load's status.
 */
load_bytes :: fn(
    L : ptr[mut lua_State],
    chunk #escaping : string,
    name #escaping : string,
    mode #escaping : string
) -> i32 {
    return test_ok(luaL_loadbufferx(L, chunk, chunk.count, name, mode))
}

/** The string on L's top, or "(not a string)". */
top_message :: fn(L : ptr[mut lua_State]) -> string {
    return test_ok(lua_tostring(L, -1)) or_else "(not a string)"
}

/**
 * Checks the corpus chunk testdata/luac/<name>.lua: parsed as "@<name>.lua" (as luac names it), it dumps as the C
 * build's luac wrote it, whole and stripped; and the C build's two chunks load and dump back as they were (stripping
 * the whole one gives the stripped one, and dumping the stripped one whole changes nothing).
 */
expect_dump_corpus :: fn(
    t : ptr[mut testing.T],
    name : string,
    text : u8[],
    full : u8[],
    stripped : u8[],
    location := #caller_location
) -> testing.Outcome {
    chunk_name :: strings.format("@%.lua", name) or_else abort_state("no memory")
    defer strings.free_string(chunk_name)
    // #file_data's bytes are values: copies on the heap for the loads, which keep views of them
    source :: strings.clone(text_of(text)) or_else abort_state("no memory")
    defer strings.free_string(source)
    whole :: strings.clone(text_of(full)) or_else abort_state("no memory")
    defer strings.free_string(whole)
    bare :: strings.clone(text_of(stripped)) or_else abort_state("no memory")
    defer strings.free_string(bare)
    capture := new_capture()
    defer free_capture(capture)
    L := state_for_tests() or_return testing.require(t, false, "a state", location)
    defer lua_close(L)
    testing.note(t, "%", name)
    defer testing.end_note(t)

    testing.require(t, load_bytes(L, source, chunk_name, "t") == LUA_OK, "the text loads", location)?
    testing.expect_eq(t, dump_into(L, capture, 0), 0, "the dump's status", location)
    testing.expect(t, capture.ended, "the writer is told the dump ended", location)
    _ = expect_same_bytes(t, dump_bytes_of(capture), full, "the dump", location)
    testing.expect_eq(t, dump_into(L, capture, 1), 0, "the stripped dump's status", location)
    _ = expect_same_bytes(t, dump_bytes_of(capture), stripped, "the stripped dump", location)
    test_done(lua_settop(L, 0))

    testing.require(t, load_bytes(L, whole, "=c", "b") == LUA_OK, "luac's chunk loads", location)?
    _ = dump_into(L, capture, 0)
    _ = expect_same_bytes(t, dump_bytes_of(capture), full, "luac's chunk dumped back", location)
    _ = dump_into(L, capture, 1)
    _ = expect_same_bytes(t, dump_bytes_of(capture), stripped, "luac's chunk dumped back stripped", location)
    test_done(lua_settop(L, 0))

    testing.require(t, load_bytes(L, bare, "=c", "b") == LUA_OK, "luac's stripped chunk loads", location)?
    _ = dump_into(L, capture, 1)
    _ = expect_same_bytes(t, dump_bytes_of(capture), stripped, "luac's stripped chunk dumped back", location)
    return .Ok
}

/**
 * A stripped chunk dumped back whole isn't what it was: upstream's loadDebug gives it all its upvalues' names, null,
 * which the dump then writes (2 bytes each). Checked against luac's own re-dump of closures.s.luac
 * (closures.s.full.luac: `luac -o closures.s.full.luac closures.s.luac`).
 */
stripped_chunks_dump_back_as_luacs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    bare :: strings.clone(text_of(#file_data("testdata/luac/closures.s.luac"))) or_else abort_state("no memory")
    defer strings.free_string(bare)
    capture := new_capture()
    defer free_capture(capture)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    testing.require(t, load_bytes(L, bare, "=c", "b") == LUA_OK, "luac's stripped chunk loads")?
    _ = dump_into(L, capture, 0)
    _ = expect_same_bytes(t, dump_bytes_of(capture), #file_data("testdata/luac/closures.s.full.luac"), "the re-dump")
    return .Ok
}

/** The whole corpus of testdata/luac, each chunk dumped and loaded both ways against the C build's luac. */
dumps_are_luacs_byte_for_byte #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_TESTS {
        return testing.skip(t, LUAC_TESTS_SKIP)
    }
    expect_dump_corpus(
        t,
        "arith",
        #file_data("testdata/luac/arith.lua"),
        #file_data("testdata/luac/arith.luac"),
        #file_data("testdata/luac/arith.s.luac")
    )?
    expect_dump_corpus(
        t,
        "bigk",
        #file_data("testdata/luac/bigk.lua"),
        #file_data("testdata/luac/bigk.luac"),
        #file_data("testdata/luac/bigk.s.luac")
    )?
    expect_dump_corpus(
        t,
        "bigtables",
        #file_data("testdata/luac/bigtables.lua"),
        #file_data("testdata/luac/bigtables.luac"),
        #file_data("testdata/luac/bigtables.s.luac")
    )?
    expect_dump_corpus(
        t,
        "calls",
        #file_data("testdata/luac/calls.lua"),
        #file_data("testdata/luac/calls.luac"),
        #file_data("testdata/luac/calls.s.luac")
    )?
    expect_dump_corpus(
        t,
        "close",
        #file_data("testdata/luac/close.lua"),
        #file_data("testdata/luac/close.luac"),
        #file_data("testdata/luac/close.s.luac")
    )?
    expect_dump_corpus(
        t,
        "closures",
        #file_data("testdata/luac/closures.lua"),
        #file_data("testdata/luac/closures.luac"),
        #file_data("testdata/luac/closures.s.luac")
    )?
    expect_dump_corpus(
        t,
        "compare",
        #file_data("testdata/luac/compare.lua"),
        #file_data("testdata/luac/compare.luac"),
        #file_data("testdata/luac/compare.s.luac")
    )?
    expect_dump_corpus(
        t,
        "constants",
        #file_data("testdata/luac/constants.lua"),
        #file_data("testdata/luac/constants.luac"),
        #file_data("testdata/luac/constants.s.luac")
    )?
    expect_dump_corpus(
        t,
        "dump",
        #file_data("testdata/luac/dump.lua"),
        #file_data("testdata/luac/dump.luac"),
        #file_data("testdata/luac/dump.s.luac")
    )?
    expect_dump_corpus(
        t,
        "edges",
        #file_data("testdata/luac/edges.lua"),
        #file_data("testdata/luac/edges.luac"),
        #file_data("testdata/luac/edges.s.luac")
    )?
    expect_dump_corpus(
        t,
        "fixline",
        #file_data("testdata/luac/fixline.lua"),
        #file_data("testdata/luac/fixline.luac"),
        #file_data("testdata/luac/fixline.s.luac")
    )?
    expect_dump_corpus(
        t,
        "globals55",
        #file_data("testdata/luac/globals55.lua"),
        #file_data("testdata/luac/globals55.luac"),
        #file_data("testdata/luac/globals55.s.luac")
    )?
    expect_dump_corpus(
        t,
        "lines",
        #file_data("testdata/luac/lines.lua"),
        #file_data("testdata/luac/lines.luac"),
        #file_data("testdata/luac/lines.s.luac")
    )?
    expect_dump_corpus(
        t,
        "loops",
        #file_data("testdata/luac/loops.lua"),
        #file_data("testdata/luac/loops.luac"),
        #file_data("testdata/luac/loops.s.luac")
    )?
    expect_dump_corpus(
        t,
        "manyk",
        #file_data("testdata/luac/manyk.lua"),
        #file_data("testdata/luac/manyk.luac"),
        #file_data("testdata/luac/manyk.s.luac")
    )?
    expect_dump_corpus(
        t,
        "ops_misc",
        #file_data("testdata/luac/ops_misc.lua"),
        #file_data("testdata/luac/ops_misc.luac"),
        #file_data("testdata/luac/ops_misc.s.luac")
    )?
    expect_dump_corpus(
        t,
        "tables",
        #file_data("testdata/luac/tables.lua"),
        #file_data("testdata/luac/tables.luac"),
        #file_data("testdata/luac/tables.s.luac")
    )?
    expect_dump_corpus(
        t,
        "varargs55",
        #file_data("testdata/luac/varargs55.lua"),
        #file_data("testdata/luac/varargs55.luac"),
        #file_data("testdata/luac/varargs55.s.luac")
    )?
    return .Ok
}

/** A writer's non-zero result stops the dump: no more calls, not even the end's, and lua_dump gives it. */
a_writers_error_stops_the_dump #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    source :: strings.clone(text_of(#file_data("testdata/luac/bigk.lua"))) or_else abort_state("no memory")
    defer strings.free_string(source)
    capture := new_capture()
    defer free_capture(capture)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    testing.require(t, load_bytes(L, source, "@bigk.lua", "t") == LUA_OK, "the text loads")?
    _ = dump_into(L, capture, 0)
    whole_calls := capture.calls
    // room for 100 bytes only: the writer gives 1 at the block that doesn't fit
    capture.count = DUMP_BYTES - 100
    capture.calls = 0
    capture.ended = false
    status := test_ok(lua_dump(L, capture_dump, cast[rawptr](capture), 0))
    testing.expect_eq(t, status, 1, "the writer's result")
    testing.expect(t, !capture.ended, "the end isn't signalled after an error")
    testing.expect(t, capture.calls < whole_calls, "no calls after the error")
    return .Ok
}

/** C's output for testdata/luac/dump.lua. */
DUMP_LUA_OUTPUT :: string.[
    "15\t6\t1",
    "false\ttrue\tnil\t42\t-7\t9007199254740993\t-9223372036854775808\t1.5\t-0.0\t1e+300",
    "short\t60\ttrue\tshort\t0\t11",
    "after a gap of lines",
    "false\tdump.lua:185: attempt to index a nil value (local 'x')"
]

/** C's output for testdata/luac/dump.s.luac: dump.lua's, but for the stripped message. */
DUMP_LUA_STRIPPED_OUTPUT :: string.[
    "15\t6\t1",
    "false\ttrue\tnil\t42\t-7\t9007199254740993\t-9223372036854775808\t1.5\t-0.0\t1e+300",
    "short\t60\ttrue\tshort\t0\t11",
    "after a gap of lines",
    "false\t?:?: attempt to index a nil value"
]

/**
 * Runs chunk with mode in a new state with the libraries open, and checks what it printed is expected, line by line
 * (as expect_snippet), a failed load or a raise adding "ERROR: <message>". chunk is kept till the state is closed, as
 * a fixed buffer must be.
 */
expect_chunk_output :: fn(
    t : ptr[mut testing.T],
    chunk #escaping : string,
    mode #escaping : string,
    expected : string[],
    location := #caller_location
) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture", location)?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    L := state_for_tests() or_return testing.require(t, false, "a state", location)
    defer lua_close(L)
    lua_setwritef(L, snippet_write, capture)
    test_done(luaL_openlibs(L), location)
    status := load_bytes(L, chunk, "=chunk", mode)
    if status == LUA_OK {
        status = test_ok(lua_pcall(L, 0, 0, 0), location)
    }
    if status != LUA_OK {
        snippet_append(capture, "ERROR: ")
        snippet_append(capture, top_message(L))
        snippet_append(capture, "\n")
    }
    output := string_of(&capture.bytes[0], capture.count)
    line_start : usize = 0
    line : usize = 0
    for i in 0..<output.count {
        if output[i] == '\n' && line_start <= i {
            // Bounds: line_start is past an earlier newline, so at most i
            got := output[line_start..<i]
            if line < expected.count {
                testing.expect_eq(t, got, expected[line], "an output line", location)
            }
            else {
                testing.expect_eq(t, got, "", "no more lines than expected", location)
            }
            line += 1
            line_start = i + 1
        }
    }
    testing.expect_eq(t, line, expected.count, "as many lines as expected", location)
    return .Ok
}

/** luac's chunks of dump.lua run in the port as dump.lua does in C: every constant, upvalue and line as C's. */
c_made_chunks_run #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    whole :: strings.clone(text_of(#file_data("testdata/luac/dump.luac"))) or_else abort_state("no memory")
    defer strings.free_string(whole)
    bare :: strings.clone(text_of(#file_data("testdata/luac/dump.s.luac"))) or_else abort_state("no memory")
    defer strings.free_string(bare)
    expect_chunk_output(t, whole, "b", DUMP_LUA_OUTPUT[..])?
    expect_chunk_output(t, bare, "b", DUMP_LUA_STRIPPED_OUTPUT[..])?
    // a binary chunk in mode "t" doesn't load, upstream's checkmode
    expect_chunk_output(t, whole, "t", string.["ERROR: attempt to load a binary chunk (mode is 't')"])?
    return .Ok
}

/**
 * Round trips through string.dump and load inside the port, of every kind of function: upvalues (the first one
 * becomes the global table, the rest are fresh and nil, as upstream's load leaves them), nested functions, varargs,
 * constants of every type, short and long strings, debug information kept (lines and names in messages) and stripped.
 * Expected: C lua.exe's output for the same snippet.
 */
dump_and_load_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local up1, up2 = 1, 2
        \\local function k() return up1, up2 end
        \\local k2 = load(string.dump(k))
        \\local a, b = k2()
        \\print(a == _G, b)
        \\local function nest(x)
        \\  return function(y)
        \\    return function(...) return x, y, select("#", ...), ... end
        \\  end
        \\end
        \\local n2 = load(string.dump(nest))
        \\print(n2(1)(2)(3, nil, 5))
        \\local function consts(...)
        \\  local long = "a long string, longer than forty bytes, so it isn't interned"
        \\  return nil, true, false, 0, -1, 1 << 62, -(1 << 63), 0.5, -0.0, 1/0, "", "short", long, long .. "!", ...
        \\end
        \\print(load(string.dump(consts))("va", "rg"))
        \\print(load(string.dump(consts, true))())
        \\local function lines()
        \\  local x
        \\  return x.field
        \\end
        \\print(pcall(load(string.dump(lines))))
        \\print(pcall(load(string.dump(lines, true))))
        \\print(#string.dump(lines, true) < #string.dump(lines))
        \\local d = string.dump(nest)
        \\print(string.dump(load(d)) == d)
        \\print(pcall(string.dump, print))
        \\print(pcall(string.dump))
        \\local f = load("local a <const> = 'shared'; local shared = a; return shared, 'shared'")
        \\print(load(string.dump(f))())
    expected :: string.[
        "true\tnil",
        "1\t2\t3\t3\tnil\t5",
        "nil\ttrue\tfalse\t0\t-1\t4611686018427387904\t-9223372036854775808\t0.5\t-0.0\tinf\t\tshort\ta long string, longer than forty bytes, so it isn't interned\ta long string, longer than forty bytes, so it isn't interned!\tva\trg",
        "nil\ttrue\tfalse\t0\t-1\t4611686018427387904\t-9223372036854775808\t0.5\t-0.0\tinf\t\tshort\ta long string, longer than forty bytes, so it isn't interned\ta long string, longer than forty bytes, so it isn't interned!",
        "false\tsnippet:21: attempt to index a nil value (local 'x')",
        "false\t?:?: attempt to index a nil value",
        "true",
        "true",
        "false\tbad argument #1 to 'string.dump' (Lua function expected)",
        "false\tbad argument #1 to 'string.dump' (Lua function expected)",
        "shared\tshared"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * Malformed chunks give upstream's messages: every proper prefix is a truncated chunk; each header field changed is
 * its own mismatch; and hand-made bodies (after a real header) for an invalid constant tag, an index of a string not
 * loaded before, a null constant string, a varint past its limit, and an upvalue count unlike the closure's. Expected:
 * C lua.exe's output for the same snippet (the header's layout: signature 1-4, version 5, format 6, LUAC_DATA 7-12,
 * int 13-17, Instruction 18-22, lua_Integer 23-31, lua_Number 32-40, the main function's upvalue count 41).
 */
malformed_chunks_give_upstreams_messages #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function f(a, ...)
        \\  local s = "a long string, longer than forty bytes, so it isn't interned"
        \\  return a, s, ...
        \\end
        \\local d = string.dump(f)
        \\local bad = 0
        \\for n = 1, #d - 1 do
        \\  local g, m = load(d:sub(1, n))
        \\  if g or m ~= "binary string: bad binary format (truncated chunk)" then bad = bad + 1 end
        \\end
        \\print(#d > 100, bad)
        \\local function patch(i, b) return d:sub(1, i - 1) .. b .. d:sub(i + 1) end
        \\print(load(patch(2, "X"), "=patched"))
        \\print(load(patch(5, "\x54")))
        \\print(load(patch(6, "\1")))
        \\print(load(patch(7, "\0")))
        \\print(load(patch(12, "\r")))
        \\print(load(patch(13, "\8")))
        \\print(load(patch(14, "\0")))
        \\print(load(patch(18, "\8")))
        \\print(load(patch(19, "\0")))
        \\print(load(patch(23, "\4")))
        \\print(load(patch(24, "\0")))
        \\print(load(patch(32, "\4")))
        \\print(load(patch(33, "\1")))
        \\print(load(patch(41, "\9")))
        \\local H = d:sub(1, 40)
        \\local RET0 = "\x47\0\1\0"
        \\local prefix = H .. "\0\0\0\0\0\2\1\0" .. RET0
        \\local tail = "\0\0\0\0\0\0\0\0\0"
        \\print(type(load(prefix .. "\0" .. tail)))
        \\print(load(prefix .. "\1\99" .. tail))
        \\print(load(prefix .. "\1\4\0\5" .. tail))
        \\print(load(prefix .. "\1\4\0\0" .. tail))
        \\print(load(prefix .. "\1\3" .. string.rep("\xff", 10) .. tail))
        \\print(load(H .. "\0\0\0\0\0\2\x88\x80\x80\x80\0"))
        \\print(type(load(prefix .. "\1\3\x81\0" .. tail)))
        \\print(load(d, "@file.luac", "t"))
        \\print(load(d, "=file", "b")(1, 2))
    expected :: string.[
        "true\t0",
        "nil\tpatched: bad binary format (not a binary chunk)",
        "nil\tbinary string: bad binary format (version mismatch)",
        "nil\tbinary string: bad binary format (format mismatch)",
        "nil\tbinary string: bad binary format (corrupted chunk)",
        "nil\tbinary string: bad binary format (corrupted chunk)",
        "nil\tbinary string: bad binary format (int size mismatch)",
        "nil\tbinary string: bad binary format (int format mismatch)",
        "nil\tbinary string: bad binary format (instruction size mismatch)",
        "nil\tbinary string: bad binary format (instruction format mismatch)",
        "nil\tbinary string: bad binary format (Lua integer size mismatch)",
        "nil\tbinary string: bad binary format (Lua integer format mismatch)",
        "nil\tbinary string: bad binary format (Lua number size mismatch)",
        "nil\tbinary string: bad binary format (Lua number format mismatch)",
        "nil\tbinary string: bad binary format (corrupted chunk)",
        "function",
        "nil\tbinary string: bad binary format (invalid constant)",
        "nil\tbinary string: bad binary format (invalid string index)",
        "nil\tbinary string: bad binary format (bad format for constant string)",
        "nil\tbinary string: bad binary format (integer overflow)",
        "nil\tbinary string: bad binary format (integer overflow)",
        "function",
        "nil\tattempt to load a binary chunk (mode is 't')",
        "1\ta long string, longer than forty bytes, so it isn't interned\t2"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * Nested functions: a chunk nested 100 deep loads and runs, as in C. One nested 300 deep loads in C (its recursion
 * has no limit) but raises "C stack overflow" here, as the parser does for text that deep (`// Upstream` in
 * loadFunction): the native stack is never at risk.
 */
deep_nesting_is_bounded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local H = string.dump(function() end):sub(1, 40)
        \\local RET0 = "\x47\0\1\0"
        \\local function proto(depth, off)
        \\  local s = "\0\0\0\0\2\1"
        \\  off = off + #s
        \\  local pad = (4 - off % 4) % 4
        \\  s = s .. string.rep("\0", pad) .. RET0
        \\  off = off + pad + 4
        \\  local mid = "\0\0" .. (depth > 0 and "\1" or "\0")
        \\  s = s .. mid
        \\  off = off + #mid
        \\  if depth > 0 then
        \\    local inner
        \\    inner, off = proto(depth - 1, off)
        \\    s = s .. inner
        \\  end
        \\  return s .. "\0\0\0\0\0\0", off + 6
        \\end
        \\local g = assert(load(H .. "\0" .. (proto(100, 41))))
        \\print(#string.dump(g), select("#", g()))
        \\print(load(H .. "\0" .. (proto(300, 41))))
    expected :: string.["2261\t0", "nil\tC stack overflow"]
    return expect_snippet(t, code, expected)
}

/** Whether view's bytes are inside block's. */
inside :: fn[T](view : T[], block : string) -> bool {
    if view.count == 0 {
        return true
    }
    first := cast[uintptr](view.data)
    start := cast[uintptr](block.data)
    return first >= start && first + cast[uintptr](view.count * size_of(T)) <= start + cast[uintptr](block.count)
}

/**
 * Checks every function of p's tree (p and its nested functions) is fixed into block: PF_FIXED set, its code and line
 * information inside block, its long string constants fixed external strings over block's bytes, its short ones
 * interned copies.
 *
 * @return How many long strings were checked.
 */
expect_fixed_into :: fn(t : ptr[mut testing.T], p : ptr[Proto], block : string, location := #caller_location) -> i32 {
    longs : i32 = 0
    testing.expect(t, (p.flag & PF_FIXED) != 0, "PF_FIXED", location)
    testing.expect(t, inside(p.code, block), "the code is the buffer's", location)
    testing.expect(t, inside(p.lineinfo, block), "lineinfo is the buffer's", location)
    testing.expect(t, inside(p.abslineinfo, block), "abslineinfo is the buffer's", location)
    k := p.k
    for i in 0..<k.count {
        o := &k[i]
        if ttislngstring(o) {
            longs += 1
            testing.expect(t, isextstr(o) && tsvalue(o).shrlen == LSTRFIX, "a long string is a fixed one", location)
            testing.expect(t, inside(getstr(tsvalue(o)), block), "a long string's bytes are the buffer's", location)
        }
        else if ttisshrstring(o) && getstr(tsvalue(o)).count > 0 {
            testing.expect(t, !inside(getstr(tsvalue(o)), block), "a short string is copied", location)
        }
    }
    nested_protos := p.p
    for i in 0..<nested_protos.count {
        nested := nested_protos[i] or_else abort_state("a null nested function")
        longs += expect_fixed_into(t, nested, block, location)
    }
    return longs
}

/**
 * A chunk loaded from a fixed buffer (mode "B", which only the C API gives: load refuses it) keeps its code, line
 * information and long strings in the buffer, runs as the copied one does, survives a full collection, and is freed
 * with the state without freeing the buffer's parts. It also allocates less than the same chunk loaded as a copy, by
 * at least its code.
 */
fixed_buffers_are_not_copied #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // the buffers outlive the state (their defers run last); heap strings, aligned as the allocator aligns
    whole :: strings.clone(text_of(#file_data("testdata/luac/dump.luac"))) or_else abort_state("no memory")
    defer strings.free_string(whole)
    big :: strings.clone(text_of(#file_data("testdata/luac/bigk.luac"))) or_else abort_state("no memory")
    defer strings.free_string(big)
    expect_chunk_output(t, whole, "B", DUMP_LUA_OUTPUT[..])?
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    testing.require(t, load_bytes(L, whole, "=fixed", "bB") == LUA_OK, "the fixed chunk loads")?
    p := getproto(s2v(L, L.top.p - 1))
    longs := expect_fixed_into(t, p, whole)
    testing.expect_eq(t, longs, 1, "dump.lua's long string, in the main function")
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    testing.expect(t, inside(p.code, whole), "the code is still the buffer's after a collection")
    test_done(lua_settop(L, 0))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    /*
     * memory: bigk's chunk, fixed against copied, with the collector stopped (a step would free other garbage), after
     * a first load that interns its short strings and grows the string table, so both loads find them made
     */
    _ = test_ok(lua_gc(L, LUA_GCSTOP))
    testing.require(t, load_bytes(L, big, "=big", "b") == LUA_OK, "bigk's chunk loads")?
    test_done(lua_settop(L, 0))
    before := gettotalbytes(G(L))
    testing.require(t, load_bytes(L, big, "=big", "B") == LUA_OK, "bigk's chunk loads fixed")?
    fixed_cost := gettotalbytes(G(L)) - before
    code_bytes := cast[l_mem](getproto(s2v(L, L.top.p - 1)).code.count * size_of(Instruction))
    test_done(lua_settop(L, 0))
    before = gettotalbytes(G(L))
    testing.require(t, load_bytes(L, big, "=big", "b") == LUA_OK, "bigk's chunk loads copied")?
    copied_cost := gettotalbytes(G(L)) - before
    testing.expect(t, (getproto(s2v(L, L.top.p - 1)).flag & PF_FIXED) == 0, "a copied chunk isn't PF_FIXED")
    testing.note(t, "fixed % bytes, copied %, code %", fixed_cost, copied_cost, code_bytes)
    testing.expect(t, fixed_cost + code_bytes <= copied_cost, "the fixed load doesn't allocate the code")
    testing.end_note(t)
    return .Ok
}

/** A reader's state: a chunk given in two blocks, split at split. */
SplitChunk :: struct {
    chunk : string,
    split : usize,
    calls : i32,
}

/** A lua_Reader over a SplitChunk: its bytes before split, then the rest, then the end. */
read_split :: fn(L : ptr[mut lua_State], ud : rawptr, sz : ptr[mut usize]) -> Result[string, Thrown] #unrestricted {
    state := cast[ptr[mut SplitChunk]](ud)
    state.calls += 1
    chunk := state.chunk
    split := state.split
    if split > chunk.count {
        split = chunk.count
    }
    if state.calls == 1 {
        sz^ = split
        return .Ok(chunk[0..<split])
    }
    if state.calls == 2 && split < chunk.count {
        sz^ = chunk.count - split
        return .Ok(chunk[split..])
    }
    sz^ = 0
    return .Ok("")
}

/**
 * A fixed load needs each array whole in the reader's block: code split across two blocks raises "truncated fixed
 * buffer" (upstream's luaZ_getaddr), where a copying load reads across them. A buffer not aligned for an Instruction
 * raises "misaligned fixed buffer" (`// Upstream` in getaddr: C would read it misaligned).
 */
fixed_buffers_must_be_whole_and_aligned #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    whole :: strings.clone(text_of(#file_data("testdata/luac/dump.luac"))) or_else abort_state("no memory")
    defer strings.free_string(whole)
    // one byte more, the chunk from the second: its bytes start one past the allocator's alignment
    shifted_block :: strings.concat(string.[" ", whole]) or_else abort_state("no memory")
    defer strings.free_string(shifted_block)
    state := runtime.new(SplitChunk)
    defer runtime.free(state)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    // the header is 41 bytes, and the main function's code starts at 48: a split at 50 cuts it
    state.chunk = whole
    state.split = 50
    state.calls = 0
    status := test_ok(lua_load(L, read_split, cast[rawptr](state), "=split", "B"))
    testing.expect_eq(t, status, LUA_ERRSYNTAX, "a split code array, fixed")
    testing.expect_eq(t, top_message(L), "split: bad binary format (truncated fixed buffer)", "the message")
    test_done(lua_settop(L, 0))
    state.calls = 0
    status = test_ok(lua_load(L, read_split, cast[rawptr](state), "=split", "b"))
    testing.expect_eq(t, status, LUA_OK, "the same blocks, copied")
    test_done(lua_settop(L, 0))
    testing.require(t, shifted_block.count > 1, "the shifted copy")?
    shifted := shifted_block[1..]
    status = load_bytes(L, shifted, "=shifted", "B")
    testing.expect_eq(t, status, LUA_ERRSYNTAX, "a misaligned buffer, fixed")
    testing.expect_eq(t, top_message(L), "shifted: bad binary format (misaligned fixed buffer)", "the message")
    test_done(lua_settop(L, 0))
    testing.expect_eq(t, load_bytes(L, shifted, "=shifted", "b"), LUA_OK, "the same buffer, copied")
    return .Ok
}

/** A string's bytes as writable: for a test's own heap copy only. */
chunk_bytes_mut :: fn(s : string) -> mut u8[] {
    return lua_view[u8](cast[rawptr](s.data), s.count)
}

/**
 * A chunk loaded fixed ("B") dumps back as the bytes it was loaded from but for PF_FIXED in each function's flag byte
 * (upstream's dumpFunction writes f->flag whole); loaded again copied ("b", which drops PF_FIXED), it dumps as luac's.
 */
fixed_chunks_dump_back_as_luacs_but_for_pf_fixed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    whole :: strings.clone(text_of(#file_data("testdata/luac/bigk.luac"))) or_else abort_state("no memory")
    defer strings.free_string(whole)
    capture := new_capture()
    defer free_capture(capture)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    testing.require(t, load_bytes(L, whole, "=c", "B") == LUA_OK, "bigk.luac loads fixed")?
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    _ = dump_into(L, capture, 0)
    redumped := dump_bytes_of(capture)
    original := string_bytes(whole)
    testing.require(t, redumped.count == original.count, "the same size")?
    flags := 0
    for i in 0..<original.count {
        if i < redumped.count && redumped[i] != original[i] {
            testing.expect_eq(t, redumped[i], original[i] | cast[u8](PF_FIXED), "only PF_FIXED differs")
            flags += 1
        }
    }
    testing.expect(t, flags > 0, "the flag bytes carry PF_FIXED")
    again :: strings.clone(text_of(redumped)) or_else abort_state("no memory")
    defer strings.free_string(again)
    test_done(lua_settop(L, 0))
    testing.require(t, load_bytes(L, again, "=c", "b") == LUA_OK, "the re-dump loads copied")?
    _ = dump_into(L, capture, 0)
    _ = expect_same_bytes(t, dump_bytes_of(capture), #file_data("testdata/luac/bigk.luac"), "dumped again")
    return .Ok
}

/** PF_FIXED in a copied chunk's flag byte is dropped (upstream's mask), so its arrays are freed with it. */
pf_fixed_from_a_copied_chunk_is_masked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    original :: text_of(#file_data("testdata/luac/dump.luac"))
    copy :: strings.clone(original) or_else abort_state("no memory")
    defer strings.free_string(copy)
    // header 40, upvalue count 41, linedefined 42, lastlinedefined 43, numparams 44, flag 45 (1-based)
    flagged := chunk_bytes_mut(copy)
    testing.require(t, flagged.count > 45, "the chunk")?
    testing.require(t, (flagged[44] & cast[u8](PF_FIXED)) == 0, "luac's flag byte has no PF_FIXED")?
    flagged[44] = flagged[44] | cast[u8](PF_FIXED)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    testing.require(t, load_bytes(L, copy, "=c", "b") == LUA_OK, "the flagged chunk loads")?
    p := getproto(s2v(L, L.top.p - 1))
    testing.expect(t, (p.flag & PF_FIXED) == 0, "PF_FIXED is dropped")
    return .Ok
}

/**
 * A fixed long string whose '\0' (the byte after its contents in the chunk) isn't '\0': the port's strings are views,
 * so conversions and the string library stop at its count. Upstream reads on to a '\0' in the buffer.
 */
fixed_long_string_without_its_zero #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    source :: "local s = '  1234567890123456789012345678901234567890123456789  ' return s + 0, #s, s:find('9  $')"
    capture := new_capture()
    defer free_capture(capture)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    testing.require(t, load_bytes(L, source, "=s", "t") == LUA_OK, "the text loads")?
    _ = dump_into(L, capture, 1)
    test_done(lua_settop(L, 0))
    dumped := dump_bytes_of(capture)
    // the string's last bytes, "9  ", then its '\0'
    at : usize = 0
    for i in 0..<dumped.count - 3 {
        if dumped[i] == '9' && dumped[i + 1] == ' ' && dumped[i + 2] == ' ' && dumped[i + 3] == 0 {
            at = i + 3
        }
    }
    testing.require(t, at > 0, "the string's '\\0' in the dump")?
    chunk :: strings.clone(text_of(dumped)) or_else abort_state("no memory")
    defer strings.free_string(chunk)
    target := chunk_bytes_mut(chunk)
    testing.require(t, at < target.count, "the '\\0' in the copy")?
    target[at] = cast[u8](0x58)
    testing.require(t, load_bytes(L, chunk, "=f", "B") == LUA_OK, "the chunk loads fixed")?
    status := test_ok(lua_pcall(L, 0, 3, 0))
    testing.expect_eq(t, status, LUA_OK, "it runs")
    testing.expect_eq(t, test_ok(lua_tostring(L, 1)) or_else "", "1.2345678901234568e+48", "s + 0")
    testing.expect_eq(t, test_ok(lua_tostring(L, 2)) or_else "", "53", "#s")
    testing.expect_eq(t, test_ok(lua_tostring(L, 3)) or_else "", "51", "find")
    return .Ok
}

/**
 * Makes a main function with no code at all (sizecode 0, nocode's chunk), and its twin with one instruction, a RETURN0
 * (onecode's); loads the first, and returns it, its message and the second.
 */
NO_CODE_CHUNK : string :
    \\local H = string.dump(function() end):sub(1, 40)
    \\-- no upvalues; linedefined, lastlinedefined, numparams, flag 0, maxstacksize 2; sizecode, a byte of padding, the
    \\-- code; no constants, upvalues, protos, source, line information, locals or upvalue names
    \\local nocode = H .. "\0" .. "\0\0\0\0\2" .. "\0\0" .. ("\0"):rep(9)
    \\local onecode = H .. "\0" .. "\0\0\0\0\2" .. "\1\0" .. "\x47\0\1\0" .. ("\0"):rep(9)
    \\local g, m = load(nocode, "=nocode", "b")
    \\return nocode, m, onecode

/**
 * A function with no code doesn't load (lverify.hsc: its first fetch would be past its code); upstream's release build
 * loads it, and its assert build stops when it's dumped, at dumpCode's lua_assert(f->code != NULL). ldump still
 * handles one: onecode's function, its code made empty (as lfunc's luaF_newproto leaves a function), dumps as
 * upstream's release build dumps nocode's, the bytes it was loaded from (57). Through lua_dump, the writer's only
 * block of 0 bytes is the last, null one (Upstream: the code's NULL block of 0 bytes comes first, mid-dump).
 */
a_function_without_code_is_rejected_but_dumps #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    capture := new_capture()
    defer free_capture(capture)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    status := run_chunk(L, NO_CODE_CHUNK, 3)
    testing.require(t, status == LUA_OK, top_message(L))?
    nocode := test_ok(lua_tostring(L, 1)) or_else ""
    testing.expect_eq(t, nocode.count, 57, "nocode's size")
    message := test_ok(lua_tostring(L, 2)) or_else ""
    testing.expect_eq(t, message, "nocode: bad binary format (function without code)", "its load")
    onecode := test_ok(lua_tostring(L, 3)) or_else ""
    testing.require(t, load_bytes(L, onecode, "=onecode", "b") == LUA_OK, top_message(L))?
    p := getproto(s2v(L, L.top.p - 1))
    code := p.code
    p.code = lua_view[Instruction](null, 0)
    p.sizecode = 0
    dumped := dump_into(L, capture, 0)
    p.code = code
    p.sizecode = 1
    testing.expect_eq(t, dumped, 0, "lua_dump's status")
    _ = expect_same_bytes(t, dump_bytes_of(capture), string_bytes(nocode), "lua_dump")
    testing.expect_eq(t, capture.empty_blocks, 1, "one block of 0 bytes")
    testing.expect(t, capture.ended, "the last, null")
    return .Ok
}

/**
 * The writer's blocks: none of 0 bytes but the last, null one, whole or stripped (Upstream: a stripped dump gives one
 * of 0 bytes for each function's line information, which the port doesn't write; ldump.hsc's dumpVector).
 */
dump_writer_blocks_of_zero_bytes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    source :: strings.clone(text_of(#file_data("testdata/luac/closures.lua"))) or_else abort_state("no memory")
    defer strings.free_string(source)
    capture := new_capture()
    defer free_capture(capture)
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    testing.require(t, load_bytes(L, source, "@closures.lua", "t") == LUA_OK, "the text loads")?
    for strip in 0..<2 {
        testing.expect_eq(t, dump_into(L, capture, cast[i32](strip)), 0, "lua_dump's status")
        testing.expect_eq(t, capture.empty_blocks, 1, "one block of 0 bytes")
        testing.expect(t, capture.ended, "the last, null")
        testing.expect(t, capture.calls > 10, "many blocks")
    }
    _ = expect_same_bytes(t, dump_bytes_of(capture), #file_data("testdata/luac/closures.s.luac"), "stripped")
    return .Ok
}

/**
 * memfuzz.lua's sweep over global `chunk`, luac's (with -s when global `strip` is true): loads it with T.alloccount(n)
 * letting only n allocations succeed, for n from 0 up to the first load that works, raising unless each failed load
 * gives "not enough memory"; then loads 12 copies with one byte changed past the header, each under 31 limits, raising
 * unless each load gives the function, "not enough memory", or the error its load without a limit gives. Returns the
 * count of loads that failed for memory and whether the load that worked dumps back as the chunk (string.dump with
 * `strip`: a stripped chunk dumped whole has its upvalues' names, null, upstream's too).
 *
 * Upstream: memfuzz.lua sets the limit around pcall(load, ...), so pcall's own call, unprotected, can fail for memory
 * (a CallInfo or the stack growing, after the collection freed spare ones); here the limit is set inside the pcall.
 */
ALLOC_SWEEP_CHUNK : string :
    \\local function limited(n, d)
    \\  T.alloccount(n)
    \\  local g, msg = load(d, "=m", "b")
    \\  T.alloccount()
    \\  return g, msg
    \\end
    \\local function try(n, d)
    \\  collectgarbage()
    \\  local ok, g, msg = pcall(limited, n, d)
    \\  T.alloccount()
    \\  if ok and g then return g end
    \\  return nil, ok and msg or g
    \\end
    \\local d = chunk
    \\local n = 0
    \\while true do
    \\  local g, e = try(n, d)
    \\  if g then break end
    \\  if e ~= "not enough memory" then error("at " .. n .. ": " .. tostring(e)) end
    \\  n = n + 1
    \\end
    \\local same = string.dump(load(d, "=m", "b"), strip) == d
    \\for m = 1, 12 do
    \\  local p = 42 + (m * 37) % (#d - 41)
    \\  local md = d:sub(1, p - 1) .. string.char((m * 91) % 256) .. d:sub(p + 1)
    \\  local clean = select(2, load(md, "=m", "b"))
    \\  for k = 0, 30 do
    \\    local g, e = try(k, md)
    \\    if not g and e ~= "not enough memory" and e ~= clean then
    \\      error("mutation " .. m .. " at " .. k .. ": " .. tostring(e) .. " vs " .. tostring(clean))
    \\    end
    \\  end
    \\end
    \\return n, same

/** Runs ALLOC_SWEEP_CHUNK over chunk, named name, in a state on the debug allocator with T, and checks its results. */
expect_alloc_sweep :: fn(
    t : ptr[mut testing.T],
    chunk : u8[],
    stripped : bool,
    name : string,
    location := #caller_location
) {
    L := t_state() or_else {
        testing.fail(t, "a state", location)
        return void
    }
    defer lua_close(L)
    bytes := text_of(chunk)
    _ = test_ok(lua_pushlstring(L, bytes, bytes.count))
    test_done(lua_setglobal(L, "chunk"))
    lua_pushboolean(L, if stripped { 1 } else { 0 })
    test_done(lua_setglobal(L, "strip"))
    status := run_chunk(L, ALLOC_SWEEP_CHUNK, 2)
    if status != LUA_OK {
        testing.expect_eq(t, top_message(L), "", name, location)
        return void
    }
    testing.expect_gt(t, lua_tointeger(L, 1), 10, name, location)
    testing.expect(t, lua_toboolean(L, 2) != 0, name, location)
}

/**
 * memfuzz.lua's sweep (ALLOC_SWEEP_CHUNK) over chunks with long and short strings, nested functions, and debug
 * information or none: every allocation the loader makes may fail, and each failure gives "not enough memory" (the
 * loader leaves nothing half made for the collector, and the debug allocator's checks hold, checkfinalmem at the close
 * included), as upstream's ltests build does.
 */
alloccount_sweep_over_an_undump #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_alloc_sweep(t, #file_data("testdata/luac/bigk.luac"), false, "bigk.luac")
    expect_alloc_sweep(t, #file_data("testdata/luac/closures.luac"), false, "closures.luac")
    expect_alloc_sweep(t, #file_data("testdata/luac/dump.luac"), false, "dump.luac")
    expect_alloc_sweep(t, #file_data("testdata/luac/dump.s.luac"), true, "dump.s.luac")
    return .Ok
}
