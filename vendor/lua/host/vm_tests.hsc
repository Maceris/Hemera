package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import lua from "vendor:lua"

/*
 * Tests of the Vm, Refs, Values, loading, the memory cap and the warning sink. Expectations are Lua's documented
 * behaviour; a counting allocator checks that a closed Vm gives back every byte.
 */

/** An allocator over another, counting the bytes and blocks it holds: what it gave and wasn't given back. */
CountingAllocator :: struct {
    inner : runtime.Allocator,
    bytes : i64,
    blocks : i64,
}

/** CountingAllocator's function: passes every call to inner, and counts what succeeds. */
counting_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    counter := cast[ptr[mut CountingAllocator]](allocator_data)
    result, error :: counter.inner.function(counter.inner.data, size, alignment, old_memory, old_size, location)
    if error == null {
        if old_memory != null {
            counter.bytes -= cast[i64](old_size)
            counter.blocks -= 1
        }
        if size > 0 {
            counter.bytes += cast[i64](size)
            counter.blocks += 1
        }
    }
    return result, error
}

/** An allocator counting into counter (reset), over the context's. */
counting_allocator :: fn(counter #escaping : ptr[mut CountingAllocator]) -> runtime.Allocator {
    counter^ = CountingAllocator.{inner = context.allocator}
    return runtime.Allocator.{counting_function, cast[rawptr](counter)}
}

/** Records error's kind and text as a test failure, and releases it. */
fail_with :: fn(t : ptr[mut testing.T], error : HostError, what : string, location := #caller_location) {
    testing.note(t, "%: % error: %\n%", what, error.kind, error.message, error.traceback)
    testing.fail(t, what, location)
    release_host_error(error)
}

/** result's value, or the test stopped with its error. */
require_ok :: fn[V](
    t : ptr[mut testing.T],
    result #escaping : Result[V, HostError],
    what : string,
    location := #caller_location
) -> Result[V, testing.Stopped] {
    held := result
    match compiler.take(&held) {
        case Ok(value) => {
            kept := value
            return .Ok(compiler.take(&kept)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
        }
        case Error(error) => {
            fail_with(t, error, what, location)
            return .Error(.Failed)
        }
    }
}

/** Ok, or the test stopped with result's error. */
require_done :: fn(
    t : ptr[mut testing.T],
    result : Result[void, HostError],
    what : string,
    location := #caller_location
) -> testing.Outcome {
    held := result
    match compiler.take(&held) {
        case Ok => return .Ok
        case Error(error) => {
            fail_with(t, error, what, location)
            return .Error(.Failed)
        }
    }
}

/** result's error, or the test stopped when it succeeded (its value released with release). */
require_failure :: fn[V](
    t : ptr[mut testing.T],
    result #escaping : Result[V, HostError],
    release : (fn(value : V)),
    what : string,
    location := #caller_location
) -> Result[HostError, testing.Stopped] {
    held := result
    match compiler.take(&held) {
        case Ok(value) => {
            kept := value
            release(kept)
            testing.fail(t, what, location)
            return .Error(.Failed)
        }
        case Error(error) => {
            kept := error
            return .Ok(compiler.take(&kept)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
        }
    }
}

/** A Vm, with a fixed seed unless options say otherwise, or the test stopped. */
test_vm :: fn(t : ptr[mut testing.T], options : VmOptions = VmOptions.{seed = 7}) -> Result[Vm, testing.Stopped] {
    return require_ok(t, open_vm(options), "open_vm")
}

/** Calls function with arguments, released after: its results, or the test stopped. */
call_with :: fn(
    t : ptr[mut testing.T],
    vm : ptr[mut Vm],
    function : ptr[Ref],
    arguments #escaping : Value[..]
) -> Result[Value[..], testing.Stopped] {
    results := call(vm, function, arguments)
    release_values(arguments)
    return require_ok(t, results, "call")
}

/** Loads code as text named "test" and calls it with no arguments: its results, or the test stopped. */
run_code :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm], code : string) -> Result[Value[..], testing.Stopped] {
    function := require_ok(t, load_text(vm, code, "test"), "load_text")?
    none : Value[..]
    results := call(vm, &function, none)
    release_values(none)
    release_ref(function)
    return require_ok(t, results, "call")
}

/** Runs code for its effects, releasing its results. */
run_only :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm], code : string) -> testing.Outcome {
    results := run_code(t, vm, code)?
    release_values(results)
    return .Ok
}

/** Calls function with no arguments, expecting it to fail: the error, or the test stopped. */
call_failing :: fn(
    t : ptr[mut testing.T],
    vm : ptr[mut Vm],
    function : ptr[Ref]
) -> Result[HostError, testing.Stopped] {
    none : Value[..]
    held := call(vm, function, none)
    release_values(none)
    match compiler.take(&held) {
        case Ok(values) => {
            kept := values
            release_values(kept)
            testing.fail(t, "an error")
            return .Error(.Failed)
        }
        case Error(error) => return .Ok(failed_error(error))
    }
}

/** error, moved out of a match binding. */
failed_error :: fn(error : HostError) -> HostError {
    return error
}

/** Whether values[index] is the integer n. */
is_int :: fn(values : Value[], index : usize, n : lua.lua_Integer) -> bool {
    if index >= values.count {
        return false
    }
    match values[index] {
        case Int(i) => return i == n
        case _ => return false
    }
}

/** Whether values[index] is a string with text. */
is_string :: fn(values : Value[], index : usize, text : string) -> bool {
    if index >= values.count {
        return false
    }
    match values[index] {
        case String(copy) => return copy.text == text
        case _ => return false
    }
}

/** Whether values[index] is of Lua type kind (lua.LUA_TTABLE and the rest), as value_type says. */
is_type :: fn(values : Value[], index : usize, kind : i32) -> bool {
    if index >= values.count {
        return false
    }
    return value_type(&values[index]) == kind
}

/** A new Ref to values[index]'s value, or the test stopped when it isn't a Ref. */
ref_at :: fn(t : ptr[mut testing.T], values : Value[], index : usize) -> Result[Ref, testing.Stopped] {
    testing.require(t, index < values.count, "a value there")?
    if index >= values.count {
        return .Error(.Failed)
    }
    return require_ok(t, ref_of_value(&values[index]), "a Ref")
}

/* Many Vms opened, used and closed give back every byte: the state, the HostState, the libraries and every Ref. */
vms_open_and_close_without_leaks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(CountingAllocator)
    defer runtime.free(counter)
    allocator := counting_allocator(counter)
    for round in 0..<200 {
        vm := test_vm(t, VmOptions.{allocator = allocator, seed = cast[u32](round)})?
        results := run_code(t, &vm, "local t = {} for i = 1, 100 do t[i] = {i, 'k' .. i} end return t, 'text', 3")?
        testing.expect_eq(t, results.count, 3, "three results")
        testing.expect(t, is_type(results, 0, lua.LUA_TTABLE) && is_string(results, 1, "text"), "the results")
        release_values(results)
        testing.expect_eq(t, vm.host.live_refs, 0, "every Ref released")
        close_vm(vm)
    }
    testing.expect_eq(t, counter.bytes, 0, "every byte given back")
    testing.expect_eq(t, counter.blocks, 0, "every block given back")
    return .Ok
}

/* Values cross both ways: nil, booleans, integers, floats, strings (copied, '\0's kept), and Refs for the rest. */
values_cross_both_ways #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    results := run_code(t, &vm, "return nil, true, false, 42, 1.5, 'a\\0b', {}, print, coroutine.create(print), 2^53")?
    defer release_values(results)
    testing.require_eq(t, results.count, 10, "ten results")?
    testing.expect(t, is_type(results, 0, lua.LUA_TNIL), "nil")
    if results.count == 10 {
        match results[1] {
            case Bool(b) => testing.expect(t, b, "true")
            case _ => testing.fail(t, "true")
        }
        match results[2] {
            case Bool(b) => testing.expect(t, !b, "false")
            case _ => testing.fail(t, "false")
        }
        match results[4] {
            case Float(f) => testing.expect_eq(t, f, 1.5, "1.5")
            case _ => testing.fail(t, "1.5 a float")
        }
        match results[9] {
            case Float(f) => testing.expect_eq(t, f, 9007199254740992.0, "2^53 a float")
            case _ => testing.fail(t, "2^53 a float")
        }
    }
    testing.expect(t, is_int(results, 3, 42), "42 an integer")
    testing.expect(t, is_string(results, 5, "a\u{0}b"), "a string with its '\\0'")
    testing.expect(t, is_type(results, 6, lua.LUA_TTABLE), "a table as a Ref")
    testing.expect(t, is_type(results, 7, lua.LUA_TFUNCTION), "a function as a Ref")
    testing.expect(t, is_type(results, 8, lua.LUA_TTHREAD), "a thread as a Ref")

    // and back: each value given to a function that describes it
    describe := run_code(
        t,
        &vm,
        "return function(...) local out = {} for i = 1, select('#', ...) do local v = select(i, ...) out[i] = math.type(v) or type(v) end out[#out + 1] = select(5, ...) return table.concat(out, ' ') end"
    )?
    defer release_values(describe)
    function := ref_at(t, describe, 0)?
    defer release_ref(function)
    arguments : Value[..]
    runtime.array_add(&arguments, Value.Nil)
    runtime.array_add(&arguments, Value.Bool(true))
    runtime.array_add(&arguments, Value.Int(-3))
    runtime.array_add(&arguments, Value.Float(0.25))
    text := require_ok(t, string_value("x\u{0}y"), "a string")?
    runtime.array_add(&arguments, compiler.take(&text))
    table := ref_at(t, results, 6)?
    table_value : Value = .Ref(compiler.take(&table))
    runtime.array_add(&arguments, compiler.take(&table_value))
    described := call_with(t, &vm, &function, arguments)?
    defer release_values(described)
    testing.expect(t, is_string(described, 0, "nil boolean integer float string table x\u{0}y"), "each value as itself")
    // copy_value copies strings and Refs
    if results.count == 10 {
        copied := require_ok(t, copy_value(&results[5]), "a string's copy")?
        testing.expect_eq(t, value_type(&copied), lua.LUA_TSTRING, "a string")
        release_value(copied)
        second := require_ok(t, copy_value(&results[6]), "a Ref's copy")?
        testing.expect_eq(t, value_type(&second), lua.LUA_TTABLE, "the table")
        release_value(second)
    }
    return .Ok
}

/* A chunk that doesn't compile is a Syntax error naming the chunk and the line; nothing is pinned or left behind. */
syntax_errors_name_the_chunk #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    top := lua.lua_gettop(vm.L)
    error := require_failure(t, load_text(&vm, "local x = 1\nx = = 2", "widget.lua"), release_ref, "a syntax error")?
    defer release_host_error(error)
    testing.expect_eq(t, error.kind, HostErrorKind.Syntax, "its kind")
    testing.expect_eq(t, error.message, "widget.lua:2: unexpected symbol near '='", "Lua's message")
    testing.expect_eq(t, error.traceback, "", "no traceback")
    testing.expect_eq(t, lua.lua_gettop(vm.L), top, "the stack as it was")
    testing.expect_eq(t, vm.host.live_refs, 0, "nothing pinned")
    return .Ok
}

/* A runtime error in a call has the chunk's name and line, and a traceback; the Vm goes on. */
runtime_errors_carry_a_traceback #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    top := lua.lua_gettop(vm.L)
    function := require_ok(t, load_text(&vm, "local function inner() error('boom') end\ninner()", "script"), "load")?
    defer release_ref(function)
    error := call_failing(t, &vm, &function)?
    defer release_host_error(error)
    testing.expect_eq(t, error.kind, HostErrorKind.Runtime, "its kind")
    testing.expect_eq(t, error.message, "script:1: boom", "Lua's message, with the line")
    testing.expect(t, testing.contains(error.traceback, "stack traceback:"), "a traceback")
    testing.expect(t, testing.contains(error.traceback, "script:1: in local 'inner'"), "naming the function")
    testing.expect_eq(t, lua.lua_gettop(vm.L), top, "the stack as it was")
    // a non-string error object, and one with __tostring
    tabled := require_ok(t, load_text(&vm, "error({})", "t"), "load")?
    defer release_ref(tabled)
    other := call_failing(t, &vm, &tabled)?
    defer release_host_error(other)
    testing.expect_eq(t, other.message, "(error object is a table value)", "a table error object")
    shown := require_ok(
        t,
        load_text(&vm, "error(setmetatable({}, {__tostring = function() return 'shown' end}))", "t"),
        "load"
    )?
    defer release_ref(shown)
    third := call_failing(t, &vm, &shown)?
    defer release_host_error(third)
    testing.expect_eq(t, third.message, "shown", "__tostring's text")
    // the Vm goes on
    results := run_code(t, &vm, "return 1 + 1")?
    defer release_values(results)
    testing.expect(t, is_int(results, 0, 2), "a call after the errors")
    return .Ok
}

/* load_text refuses binary chunks; load_binary takes string.dump's, verified, and refuses text and damaged chunks. */
binary_chunks_only_through_load_binary #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    dumped := run_code(t, &vm, "return string.dump(function(a) return (a or 6) * 7 end)")?
    defer release_values(dumped)
    chunk := ""
    if dumped.count > 0 {
        match dumped[0] {
            case String(copy) => chunk = copy.text
            case _ => {}
        }
    }
    testing.require(t, chunk.count > 10, "a dump")?
    error := require_failure(t, load_text(&vm, chunk, "dumped"), release_ref, "a binary chunk as text")?
    defer release_host_error(error)
    testing.expect_eq(t, error.kind, HostErrorKind.Syntax, "refused as a syntax error")
    testing.expect_eq(t, error.message, "attempt to load a binary chunk (mode is 't')", "Lua's message")
    function := require_ok(t, load_binary(&vm, chunk, "dumped"), "the binary chunk")?
    defer release_ref(function)
    none : Value[..]
    results := call_with(t, &vm, &function, none)?
    defer release_values(results)
    testing.expect(t, is_int(results, 0, 42), "it runs")
    text := require_failure(t, load_binary(&vm, "return 1", "text"), release_ref, "text as binary")?
    defer release_host_error(text)
    testing.expect_eq(t, text.message, "attempt to load a text chunk (mode is 'b')", "Lua's message")
    // a damaged chunk is refused, not run
    bytes := string_bytes(chunk)
    if bytes.count < 3 {
        return .Ok
    }
    cut := bytes_string(bytes[..<bytes.count - 3])
    truncated := require_failure(t, load_binary(&vm, cut, "cut"), release_ref, "a cut chunk")?
    defer release_host_error(truncated)
    testing.expect_eq(t, truncated.kind, HostErrorKind.Syntax, "refused")
    return .Ok
}

/* A chunk loaded with an env sees only that env as its globals. */
chunks_load_with_an_env #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    made := run_code(t, &vm, "return {x = 5}")?
    defer release_values(made)
    env := ref_at(t, made, 0)?
    defer release_ref(env)
    function := require_ok(t, load_text(&vm, "y = x * 2 return y, print", "sandboxed", &env), "load")?
    defer release_ref(function)
    none : Value[..]
    results := call_with(t, &vm, &function, none)?
    defer release_values(results)
    testing.expect(t, is_int(results, 0, 10), "x from the env")
    testing.expect(t, is_type(results, 1, lua.LUA_TNIL), "no print in the env")
    globals := run_code(t, &vm, "return y")?
    defer release_values(globals)
    testing.expect(t, is_type(globals, 0, lua.LUA_TNIL), "the global table untouched")
    return .Ok
}

/*
 * A Ref keeps its value through full collections; once released, the value is collected (its __gc runs).
 */
refs_survive_collections_until_released #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    made := run_code(
        t,
        &vm,
        "collected = 0 return setmetatable({n = 5}, {__gc = function() collected = collected + 1 end})"
    )?
    ref := ref_at(t, made, 0)?
    release_values(made)
    for round in 0..<3 {
        require_done(t, collect_garbage(&vm), "collect")?
        run_only(t, &vm, "local junk = {} for i = 1, 1000 do junk[i] = {} end")?
    }
    reader := require_ok(t, load_text(&vm, "local t = ... return collected, t.n", "reader"), "load")?
    defer release_ref(reader)
    arguments : Value[..]
    copy := require_ok(t, copy_ref(&ref), "a copy")?
    copy_value : Value = .Ref(compiler.take(&copy))
    runtime.array_add(&arguments, compiler.take(&copy_value))
    seen := call_with(t, &vm, &reader, arguments)?
    defer release_values(seen)
    testing.expect(t, is_int(seen, 0, 0), "not collected while pinned")
    testing.expect(t, is_int(seen, 1, 5), "the value intact")
    testing.expect_eq(t, vm.host.live_refs, 2, "the Ref and the reader")
    release_ref(ref)
    require_done(t, collect_garbage(&vm), "collect")?
    after := run_code(t, &vm, "return collected")?
    defer release_values(after)
    testing.expect(t, is_int(after, 0, 1), "collected once released")
    return .Ok
}

/* Once its last Ref is released, a value is collected. */
released_refs_let_values_go #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    made := run_code(
        t,
        &vm,
        "collected = 0 return setmetatable({}, {__gc = function() collected = collected + 1 end})"
    )?
    ref := ref_at(t, made, 0)?
    second := require_ok(t, copy_ref(&ref), "a second Ref")?
    release_values(made)
    require_done(t, collect_garbage(&vm), "collect")?
    release_ref(ref)
    require_done(t, collect_garbage(&vm), "collect")?
    held := run_code(t, &vm, "return collected")?
    defer release_values(held)
    testing.expect(t, is_int(held, 0, 0), "kept by the second Ref")
    release_ref(second)
    require_done(t, collect_garbage(&vm), "collect")?
    after := run_code(t, &vm, "return collected")?
    defer release_values(after)
    testing.expect(t, is_int(after, 0, 1), "collected once the last Ref is released")
    testing.expect_eq(t, vm.host.live_refs, 0, "no Ref alive")
    return .Ok
}

/* host_of and vm_of find the Vm from a host function, on the main thread and in a coroutine. */
host_functions_find_their_vm #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    marker := runtime.new(i32)
    defer runtime.free(marker)
    vm := test_vm(t, VmOptions.{app = cast[rawptr](marker)})?
    defer close_vm(vm)
    require_done(t, protected(vm.L, register_where, null), "register")?
    results := run_code(
        t,
        &vm,
        "local a = where() local co = coroutine.wrap(function() return where() end) return a, co()"
    )?
    defer release_values(results)
    testing.expect(t, is_int(results, 0, 1), "the main thread's Vm")
    testing.expect(t, is_int(results, 1, 1), "a coroutine's Vm")
    return .Ok
}

/** Sets the global where to host_where. */
register_where :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_pushcfunction(L, host_where)
    return lua.lua_setglobal(L, "where")
}

/** A host function: 1 when vm_of(L) is a Vm with an app, whose main thread is the registry's. */
host_where :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    vm := vm_of(L)
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, lua.LUA_RIDX_MAINTHREAD)
    main := lua.lua_tothread(L, -1)
    good := vm.host.app != null
        && main is_some
        && bit_cast[ptr[mut lua.lua_State]](main) == vm.L
        && host_of(L) == vm.host
    lua.lua_pushinteger(L, if good { 1 } else { 0 })
    return .Ok(1)
}

/*
 * The memory cap: a script that allocates past it gets "not enough memory" (pcall catches it), the host a Memory
 * error; usage never passes the cap; the Vm recovers and goes on, and lifting the cap lets it grow.
 */
memory_cap_is_hit_and_recovered #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    testing.expect(t, memory_cap(&vm) is_none, "no cap by default")
    cap := memory_usage(&vm) + 256 * 1024
    set_memory_cap(&vm, cap)
    testing.expect_eq(t, memory_cap(&vm) or_else 0, cap, "the cap set")
    caught := run_code(
        t,
        &vm,
        "local ok, e = pcall(function() local t = {} for i = 1, 1e7 do t[i] = {} end end) return ok, e"
    )?
    defer release_values(caught)
    testing.expect(t, is_string(caught, 1, "not enough memory"), "pcall catches it")
    testing.expect_le(t, memory_usage(&vm), cap, "never past the cap")
    hog := require_ok(
        t,
        load_text(&vm, "local hog = {} for i = 1, 1e7 do hog[i] = string.rep('x', 100) .. i end", "hog"),
        "load"
    )?
    defer release_ref(hog)
    error := call_failing(t, &vm, &hog)?
    defer release_host_error(error)
    testing.expect_eq(t, error.kind, HostErrorKind.Memory, "a Memory error")
    testing.expect_eq(t, error.message, "not enough memory", "Lua's message")
    testing.expect_le(t, memory_usage(&vm), cap, "never past the cap")
    // recovery: the hog's table is garbage now, freed by the next allocation's emergency collection
    after := run_code(t, &vm, "local t = {} for i = 1, 1000 do t[i] = i end return #t")?
    defer release_values(after)
    testing.expect(t, is_int(after, 0, 1000), "runs again")
    set_memory_cap(&vm, null)
    testing.expect(t, memory_cap(&vm) is_none, "the cap lifted")
    run_only(t, &vm, "local hog = {} for i = 1, 20000 do hog[i] = string.rep('x', 100) .. i end")?
    // live data filling the cap: nothing loads until the cap is raised (a host's way out), then the data can go
    set_memory_cap(&vm, memory_usage(&vm) + 64 * 1024)
    /*
     * A chain of small tables, so no allocation is bigger than one of them and the cap is reached to within a table's
     * size (a growing array would fail on a doubling and could leave half of it free).
     */
    run_only(t, &vm, "kept = false pcall(function() while true do kept = {kept} end end)")?
    full := require_failure(t, load_text(&vm, "kept = nil", "free"), release_ref, "nothing loads while full")?
    defer release_host_error(full)
    testing.expect_eq(t, full.kind, HostErrorKind.Memory, "a Memory error")
    set_memory_cap(&vm, memory_usage(&vm) + 64 * 1024)
    run_only(t, &vm, "kept = nil collectgarbage()")?
    set_memory_cap(&vm, null)
    // a cap too small for the libraries fails open_vm
    too_small := require_failure(
        t,
        open_vm(VmOptions.{memory_cap = 1024, seed = 1}),
        close_vm,
        "a cap too small to open"
    )?
    defer release_host_error(too_small)
    testing.expect_eq(t, too_small.kind, HostErrorKind.Memory, "a Memory error")
    return .Ok
}

/** What capture_log has seen: each line it was given, one after another. */
LogCapture :: struct {
    text : u8[4096],
    count : usize,
}

/** A LogFunction for every level, appending each message and a newline to the LogCapture in context.logger.data. */
capture_log : runtime.LogFunction : fn(format_string : string, params : any..., location := #caller_location) {
    capture := cast[ptr[mut LogCapture]](context.logger.data)
    storage : u8[1024]
    line := text_buffer.make(storage)
    text_buffer.append_format(&line, format_string, params)
    text_buffer.append_byte(&line, cast[u8]('\n'))
    for b in string_bytes(text_buffer.as_string(&line)) {
        if capture.count < capture.text.count {
            capture.text[capture.count] = b
            capture.count += 1
        }
    }
}

/*
 * Warnings reach context.logger whole, as Lua puts them together; "@off" and "@on" switch them, and so does the option.
 */
warnings_reach_the_logger #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    capture := runtime.new(LogCapture)
    defer runtime.free(capture)
    capture.count = 0
    logger := runtime.new(runtime.Logger)
    defer runtime.free(logger)
    logger^ = runtime.Logger.{
        data = cast[rawptr](capture),
        trace = capture_log,
        debug = capture_log,
        info = capture_log,
        warn = capture_log,
        error = capture_log,
        fatal = capture_log,
        name = "capture",
    }
    outcome : testing.Outcome = .Ok
    push_context capturing (logger = logger, log_level = .TRACE) {
        outcome = warn_in_two_vms(t)
    }
    outcome?
    testing.expect_eq(
        t,
        string_of(&capture.text[0], capture.count),
        "Lua warning: one\nLua warning: two pieces whole\nLua warning: back\nLua warning: error in __gc (test:1: in gc)\nLua warning: shown\n",
        "each warning whole, in order"
    )
    return .Ok
}

/** warnings_reach_the_logger's Lua side: a Vm with warnings on, then one with them off. */
warn_in_two_vms :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    run_only(
        t,
        &vm,
        "warn('one') warn('two', ' pieces', ' whole') warn('@off') warn('hidden') warn('@on') warn('@unknown') warn('back')"
    )?
    // a finalizer's error is a warning too
    run_only(t, &vm, "setmetatable({}, {__gc = function() error('in gc') end}) collectgarbage()")?
    quiet := test_vm(t, VmOptions.{warnings = false})?
    defer close_vm(quiet)
    run_only(t, &quiet, "warn('not shown') warn('@on') warn('shown')")?
    return .Ok
}

/* A ScriptContext is an extension: found where it's pushed, null elsewhere. */
script_context_is_found_where_pushed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    testing.expect(t, script_context() is_none, "none outside a run")
    holder := runtime.new(ScriptContext)
    defer runtime.free(holder)
    holder^ = ScriptContext.{vm = vm_of(vm.L), thread = vm.L, script = null, app = null}
    node := runtime.extension_node(holder)
    push_context running (extensions = &node) {
        found := script_context()
        testing.expect(t, found is_some && bit_cast[ptr[ScriptContext]](found).vm == vm_of(vm.L), "found in the run")
    }
    return .Ok
}

/*
 * Values are read and pinned from any thread: a suspended coroutine's yielded table (moved to the main thread to be
 * pinned), and pushed onto it to resume it (push_values).
 */
values_cross_from_a_suspended_thread #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    made := run_code(
        t,
        &vm,
        "return coroutine.create(function() local got = coroutine.yield({k = 1}) return got .. '!' end)"
    )?
    defer release_values(made)
    thread_ref := ref_at(t, made, 0)?
    defer release_ref(thread_ref)
    push_ref(vm.L, &thread_ref)
    co := testing.require_some(t, lua.lua_tothread(vm.L, -1), "a thread")?
    restore_top(vm.L, -2) // the thread stays pinned by thread_ref
    count : i32 = 0
    status := lua.LUA_ERRRUN
    match lua.lua_resume(co, vm.L, 0, &count) {
        case Ok(result) => status = result
        case Error(thrown) => lua.Thrown_release(thrown)
    }
    testing.require_eq(t, status, lua.LUA_YIELD, "it yields")?
    testing.expect_eq(t, count, 1, "one value")
    yielded := require_ok(t, read_values(co, lua.lua_gettop(co) - count + 1), "read on the suspended thread")?
    defer release_values(yielded)
    testing.expect(t, is_type(yielded, 0, lua.LUA_TTABLE), "the table pinned")
    restore_top(co, lua.lua_gettop(co) - count)
    // the reply pushed onto the suspended thread, and the result read once it's finished
    reply : Value[..]
    text := require_ok(t, string_value("done"), "a string")?
    runtime.array_add(&reply, compiler.take(&text))
    pushed := push_values(&vm, co, reply)
    release_values(reply)
    require_done(t, pushed, "pushed")?
    match lua.lua_resume(co, vm.L, 1, &count) {
        case Ok(result) => status = result
        case Error(thrown) => lua.Thrown_release(thrown)
    }
    testing.require_eq(t, status, lua.LUA_OK, "it finishes")?
    finished := require_ok(t, read_values(co, lua.lua_gettop(co) - count + 1), "read on the finished thread")?
    defer release_values(finished)
    testing.expect(t, is_string(finished, 0, "done!"), "its result")
    return .Ok
}

/* What a Vm costs: its state's bytes with the default libraries and with none, noted for the report. */
vm_size_is_noted #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(CountingAllocator)
    defer runtime.free(counter)
    allocator := counting_allocator(counter)
    full := test_vm(t, VmOptions.{allocator = allocator, seed = 1})?
    full_usage := memory_usage(&full)
    full_bytes := counter.bytes
    close_vm(full)
    bare := test_vm(t, VmOptions.{allocator = allocator, seed = 1, libraries = 0})?
    bare_usage := memory_usage(&bare)
    close_vm(bare)
    runtime.log_info(
        "a Vm holds % bytes in Lua with the default libraries (% with the HostState), % with none",
        full_usage,
        full_bytes,
        bare_usage
    )
    testing.expect_lt(t, full_usage, 64 * 1024, "a Vm with the libraries stays small")
    testing.expect_lt(t, bare_usage, full_usage, "the libraries cost")
    return .Ok
}

/** MANY_RESULTS' source: n (its argument) new tables, given back as n results. */
MANY_RESULTS :: "local n = ... local t = {} for i = 1, n do t[i] = {} end return table.unpack(t, 1, n)"

/** Calls MANY_RESULTS with n, and checks that n tables come back, each its own Ref. */
expect_many_results :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm], n : i64) -> testing.Outcome {
    function := require_ok(t, load_text(vm, MANY_RESULTS, "many"), "load")?
    defer release_ref(function)
    top := lua.lua_gettop(vm.L)
    arguments : Value[..]
    runtime.array_add(&arguments, Value.Int(n))
    results := call_with(t, vm, &function, arguments)?
    defer release_values(results)
    testing.expect_eq(t, results.count, cast[usize](n), "every result")
    testing.expect(t, is_type(results, 0, lua.LUA_TTABLE), "the first a table")
    testing.expect(t, is_type(results, results.count - 1, lua.LUA_TTABLE), "the last a table")
    testing.expect_eq(t, vm.host.live_refs, cast[int](n) + 1, "a Ref for each, and the function")
    testing.expect_eq(t, lua.lua_gettop(vm.L), top, "the main stack as it was")
    return .Ok
}

/*
 * A call giving back more tables than a frame has room for: each result is pinned (new_ref makes room on the main
 * thread, whose frame ends at the results' top after a LUA_MULTRET call). Review api #1 (crash_call_30): 30 tables
 * ended the program (api_check "stack overflow").
 */
calls_give_back_any_number_of_tables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    for n in i64.[20, 30, 255, 5000] {
        expect_many_results(t, &vm, n)?
    }
    return .Ok
}

/** What frame_filler saw, through VmOptions.app: how each lua_host call it made went. */
FrameFillerSeen :: struct {
    /** The number of values the nested call gave back; -1 if it failed. */
    nested_results   : i64,
    pinned           : bool,
    loaded           : bool,
    pushed           : bool,
    called_with_many : bool,
    /** The Lua type of the Ref filler pinned, read back through ref_type. */
    pinned_type : i32,
}

/** The nested call frame_filler makes: 300 tables back. */
NESTED_RESULTS :: 300

/**
 * A host function that fills its own frame (LUA_MINSTACK values) and then uses lua_host on its thread: pins its first
 * argument (a table), loads a chunk, pushes values onto its own thread, and calls a function giving back 300 tables.
 * Each must make its own room. Records how each went in the FrameFillerSeen the app points at; gives back true.
 */
frame_filler :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    seen := cast[ptr[mut FrameFillerSeen]](host_of(L).app)
    vm := vm_of(L)
    top := lua.lua_gettop(L)
    for i in 0..<lua.LUA_MINSTACK {
        lua.lua_pushinteger(L, cast[lua.lua_Integer](i))
    }
    match new_ref(L, 1) {
        case Ok(made) => {
            ref := made
            seen.pinned = true
            seen.pinned_type = ref_type(&ref)
            release_ref(ref)
        }
        case Error(error) => release_host_error(error)
    }
    many := MANY_RESULTS
    match load_text(vm, many, "nested") {
        case Ok(loaded) => {
            function := loaded
            seen.loaded = true
            arguments : Value[..]
            runtime.array_add(&arguments, Value.Int(NESTED_RESULTS))
            result := call(vm, &function, arguments)
            release_values(arguments)
            match compiler.take(&result) {
                case Ok(values) => {
                    seen.nested_results = cast[i64](values.count)
                    release_values(values)
                }
                case Error(error) => {
                    seen.nested_results = -1
                    release_host_error(error)
                }
            }
            // 40 arguments: more than the main thread's frame has room for, if call didn't make it
            forty : Value[..]
            add_ints(&forty, 40)
            second := call(vm, &function, forty)
            release_values(forty)
            match compiler.take(&second) {
                case Ok(values) => {
                    seen.called_with_many = values.count == 0
                    release_values(values)
                }
                case Error(error) => release_host_error(error)
            }
            release_ref(function)
        }
        case Error(error) => release_host_error(error)
    }
    values : Value[..]
    add_ints(&values, 30)
    pushed := push_values(vm, L, values)
    release_values(values)
    match compiler.take(&pushed) {
        case Ok => seen.pushed = lua.lua_gettop(L) == top + lua.LUA_MINSTACK + 30
        case Error(error) => release_host_error(error)
    }
    restore_top(L, top)
    lua.lua_pushboolean(L, 1)
    return .Ok(1)
}

/** Adds the integers 0 to count - 1 to values. */
add_ints :: fn(values : ptr[mut Value[..]], count : int) {
    for i in 0..<count {
        item := Value.Int(cast[lua.lua_Integer](i))
        runtime.array_add(values, compiler.take(&item)) // Hemera: a union literal to array_add (hemera_issues)
    }
}

/** Sets the global fill to frame_filler. */
register_frame_filler :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_pushcfunction(L, frame_filler)
    return lua.lua_setglobal(L, "fill")
}

/*
 * lua_host called from a host function whose frame is full: every protected step makes its own room (new_ref's push
 * and xmove, load_step, push_values, call's arguments and results), so none ends the program. Review api #1 and its
 * "cpcall steps share the caller's frame".
 */
host_functions_with_full_frames_use_lua_host #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    seen := runtime.new(FrameFillerSeen)
    defer runtime.free(seen)
    vm := test_vm(t, VmOptions.{seed = 7, app = cast[rawptr](seen)})?
    defer close_vm(vm)
    require_done(t, protected(vm.L, register_frame_filler, null), "register")?
    results := run_code(t, &vm, "return fill({})")?
    defer release_values(results)
    testing.expect(t, seen.pinned, "pinned its argument")
    testing.expect_eq(t, seen.pinned_type, lua.LUA_TTABLE, "the table, read back")
    testing.expect(t, seen.loaded, "loaded a chunk")
    testing.expect_eq(t, seen.nested_results, NESTED_RESULTS, "a nested call's results")
    testing.expect(t, seen.called_with_many, "a nested call with 40 arguments")
    testing.expect(t, seen.pushed, "pushed 30 values onto its own thread")
    testing.expect_eq(t, vm.host.live_refs, 0, "every Ref released")
    // and in a coroutine, where the host function's thread isn't the main one
    seen^ = FrameFillerSeen.{}
    in_coroutine := run_code(t, &vm, "return coroutine.wrap(function() return fill({}) end)()")?
    defer release_values(in_coroutine)
    testing.expect(t, seen.pinned && seen.loaded && seen.pushed, "pinned, loaded and pushed from a coroutine")
    testing.expect_eq(t, seen.nested_results, NESTED_RESULTS, "a nested call's results from a coroutine")
    return .Ok
}

/*
 * call puts the state's budget aside: a spent budget (as inside a script's run) doesn't make the trusted code's
 * library calls raise "budget exceeded", and the budget is as it was after. Review api #5.
 */
calls_run_without_the_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := test_vm(t)?
    defer close_vm(vm)
    scan := require_ok(
        t,
        load_text(&vm, "local s = string.rep('a', 100000) return s:find('b', 1, true), #s", "scan"),
        "load"
    )?
    defer release_ref(scan)
    failing := require_ok(t, load_text(&vm, "error('no')", "failing"), "load")?
    defer release_ref(failing)
    // set only now: the host's own work (loading, pinning) is charged to a budget too
    lua.lua_setbudget(vm.L, 5)
    none : Value[..]
    results := call_with(t, &vm, &scan, none)?
    defer release_values(results)
    testing.expect(t, is_type(results, 0, lua.LUA_TNIL) && is_int(results, 1, 100000), "the scan ran to its end")
    testing.expect_eq(t, lua.lua_getbudget(vm.L), 5, "the budget given back as it was")
    // an error in the call gives the budget back too
    error := call_failing(t, &vm, &failing)?
    release_host_error(error)
    testing.expect_eq(t, lua.lua_getbudget(vm.L), 5, "the budget given back after an error")
    lua.lua_setbudget(vm.L, lua.LUA_NOBUDGET)
    return .Ok
}

/** A handle type, released through the app (VmAppCount) its ScriptContext reaches. */
VmTestNode :: struct {
    index : u32,
}

/** What the app counts: VmTestNode releases that reached it, and calls of app_seen that found it. */
VmAppCount :: struct {
    released : int,
    seen : int,
}

/**
 * VmTestNode's release function: counts itself in the app it's given when the innermost ScriptContext names the same
 * app (so code run from a release function reaches it too).
 */
vm_test_node_release :: fn(app : rawptr, node : VmTestNode) {
    found := script_context() or_return void
    if app == null || found.app != app {
        return void
    }
    cast[ptr[mut VmAppCount]](app).released += 1
}

/** A host function: counts a call that finds the app through script_context(), and gives back whether it did. */
app_seen :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    found := script_context()
    reached := found is_some && bit_cast[ptr[ScriptContext]](found).app == host_of(L).app
    if reached {
        cast[ptr[mut VmAppCount]](host_of(L).app).seen += 1
    }
    lua.lua_pushboolean(L, if reached { 1 } else { 0 })
    return .Ok(1)
}

/** Pushes a VmTestNode handle and drops it, and sets another as the global kept. */
push_nodes_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    push_handle(L, VmTestNode.{index = 1})?
    lua.lua_pop(L, 1)?
    push_handle(L, VmTestNode.{index = 2})?
    return lua.lua_setglobal(L, "kept")
}

/** Sets the global app_seen. */
register_app_seen :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_pushcfunction(L, app_seen)
    return lua.lua_setglobal(L, "app_seen")
}

/*
 * The app is reachable outside a script's run: from a host function a call reaches, and from release functions run
 * by collect_garbage and by close_vm (a handle alive at close). Review api #7.
 */
the_app_is_reached_outside_runs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    count := runtime.new(VmAppCount)
    defer runtime.free(count)
    vm := test_vm(t, VmOptions.{seed = 7, app = cast[rawptr](count)})?
    require_done(t, protected(vm.L, register_app_seen, null), "register")?
    no_methods : lua.luaL_Reg[]
    testing.require_ok(t, register_handle_type(&vm, VmTestNode, no_methods, vm_test_node_release), "handle type")?
    seen := run_code(t, &vm, "return app_seen()")?
    testing.expect(t, is_type(seen, 0, lua.LUA_TBOOLEAN) && count.seen == 1, "a call's host function finds the app")
    release_values(seen)
    require_done(t, protected(vm.L, push_nodes_step, null), "push handles")?
    require_done(t, collect_garbage(&vm), "collect")?
    testing.expect_eq(t, count.released, 1, "the dropped handle released with the app reachable")
    close_vm(vm)
    testing.expect_eq(t, count.released, 2, "the kept handle released at close_vm with the app reachable")
    return .Ok
}

/** What trusted_scan keeps: the function it calls, and how the call went. */
TrustedScan :: struct #owned(forget_trusted_scan) {
    scan : Ref,
    /** 1 when the call ran to its end, 0 when it failed. */
    finished : i32,
}

/** TrustedScan's release function, never called: it lives on the heap, and its Ref is released by hand. */
forget_trusted_scan :: fn(holder : TrustedScan) {
    compiler.forget(holder)
}

/** A host function making a trusted call (call) from inside a script's run; gives back whether it ran to its end. */
trusted_scan :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    holder := cast[ptr[mut TrustedScan]](host_of(L).app)
    none : Value[]
    result := call(vm_of(L), &holder.scan, none)
    match compiler.take(&result) {
        case Ok(values) => {
            holder.finished = 1
            release_values(values)
        }
        case Error(error) => {
            holder.finished = 0
            release_host_error(error)
        }
    }
    lua.lua_pushboolean(L, holder.finished)
    return .Ok(1)
}

/** Sets the global scan to trusted_scan. */
register_trusted_scan :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_pushcfunction(L, trusted_scan)
    return lua.lua_setglobal(L, "scan")
}

/*
 * A trusted call made by a host function inside a script's budgeted run runs to its end, outside the budget, and the
 * script goes on under its own. Review api #5 (review_call_inside_a_run): the call failed with "budget exceeded".
 */
calls_inside_a_budgeted_run_run_to_their_end #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    holder := runtime.new(TrustedScan)
    defer runtime.free(holder)
    holder.finished = -1
    vm := test_vm(t, VmOptions.{seed = 7, app = cast[rawptr](holder)})?
    defer close_vm(vm)
    require_done(t, protected(vm.L, register_trusted_scan, null), "register")?
    holder.scan = require_ok(
        t,
        load_text(&vm, "local s = string.rep('a', 1000000) return s:find('b', 1, true)", "scan"),
        "load"
    )?
    defer release_ref(compiler.take(&holder.scan))
    chunk := require_ok(
        t,
        load_text(&vm, "local ok = scan() local n = 0 for i = 1, 10 do n = n + i end return ok, n", "caller"),
        "load"
    )?
    defer release_ref(chunk)
    id := require_ok(t, new_script(&vm, &chunk), "script")?
    step := require_ok(t, run(&vm, id, 1000), "run")?
    match step {
        case Finished(values) => {
            testing.expect(t, is_int(values, 1, 55), "the script went on after the call")
        }
        case _ => testing.fail(t, "the script finished")
    }
    release_step(step)
    testing.expect_eq(t, holder.finished, 1, "the trusted call ran to its end")
    testing.expect_eq(t, lua.lua_getbudget(vm.L), lua.LUA_NOBUDGET, "no budget once the run is over")
    require_done(t, close_script(&vm, id), "close")?
    return .Ok
}
