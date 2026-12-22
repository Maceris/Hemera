package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * Tests of the reflection converter (convert.hsc): every row of plan.md 3.4 both ways, strict reading's errors with
 * their paths, defaults, the cache, refusing unconvertible types, and recursion.
 */

/** An enum, converted by member name. */
TestKind :: enum {
    Circle,
    Square,
}

/** A struct with fields' defaults. */
TestInner :: struct {
    a : int = 7,
    label : string = "x",
}

/** A tagged union with a variant of no values, one value, two values, and a struct. */
TestShape :: union {
    Empty,
    Circle(f64),
    Rect(f64, f64),
    Named(TestInner),
}

/** One field of every convertible kind. */
TestEverything :: struct {
    flag    : bool,
    small   : u8,
    signed  : i16,
    big     : i64,
    ratio   : f32,
    precise : f64,
    name    : string,
    kind    : TestKind,
    inner   : TestInner,
    maybe   : int?,
    nothing : int?,
    fixed   : int[3],
    view    : string[],
    dynamic : TestInner[..],
    shape   : TestShape,
    plain   : TestShape,
}

/** A struct holding a function, which can't be converted. */
TestBad :: struct {
    ok : int,
    callback : fn() -> int,
}

/** A struct holding an any, which can't be converted. */
TestHoldsAny :: struct {
    value : any,
}

/** A type that holds itself through an array. */
TestNode :: struct {
    name : string,
    children : TestNode[..],
}

/** A struct with a default, held only in a dynamic array. */
TestDefaulted :: struct {
    n : int = 5,
}

/** Holds TestDefaulted only where it's made fresh. */
TestHolder :: struct {
    items : TestDefaulted[..],
}

/** An optional of an optional, which nil can't tell apart. */
TestTwiceOptional :: struct {
    maybe : Optional[int?],
}

/** A Lua chunk giving a value, and how reading it should fail. */
TestCase :: struct {
    /** The chunk, which returns the value. */
    code : string,
    /** The error's kind. */
    kind : ConvertErrorKind,
    /** What the error's message starts with. */
    message : string,
}

/** A Vm with every library, for a test. */
open_test_vm :: fn(t : ptr[mut testing.T]) -> Result[Vm, testing.Stopped] {
    match open_vm() {
        case Ok(vm) => {
            return .Ok(vm)
        }
        case Error(error) => {
            testing.fail(t, "a Vm opens")
            compiler.release(error)
            return .Error(.Failed)
        }
    }
}

/**
 * Run Lua code on a thread, protected, failing the test with Lua's message if it raises.
 *
 * @param t The test.
 * @param L The thread.
 * @param code The chunk.
 * @return Ok when it ran without an error.
 */
run_lua :: fn(t : ptr[mut testing.T], L : ptr[mut lua.lua_State], code #escaping : string) -> testing.Outcome {
    status := lua.LUA_ERRRUN
    match lua.luaL_loadstring(L, code) {
        case Ok(loaded) => status = loaded
        case Error(thrown) => lua.Thrown_release(thrown)
    }
    if status == lua.LUA_OK {
        match lua.lua_pcall(L, 0, 0, 0) {
            case Ok(ran) => status = ran
            case Error(thrown) => lua.Thrown_release(thrown)
        }
    }
    if status != lua.LUA_OK {
        testing.fail(t, lua_string_at(L, -1))
        restore_top(L, -2)
        return .Error(.Failed)
    }
    return .Ok
}

/** Set the value on top of L's stack as a global, popping it. */
set_global :: fn(t : ptr[mut testing.T], L : ptr[mut lua.lua_State], name : string) -> testing.Outcome {
    match lua.lua_setglobal(L, name) {
        case Ok => return .Ok
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "setting a global")
            return .Error(.Failed)
        }
    }
}

/** Push a global onto L's stack. */
get_global :: fn(t : ptr[mut testing.T], L : ptr[mut lua.lua_State], name : string) -> testing.Outcome {
    match lua.lua_getglobal(L, name) {
        case Ok => return .Ok
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "getting a global")
            return .Error(.Failed)
        }
    }
}

/**
 * Check that a conversion failed as expected.
 *
 * @param t The test.
 * @param result The conversion's result.
 * @param kind The kind it should have failed with.
 * @param message What its message should start with.
 */
expect_failure :: fn[V](
    t : ptr[mut testing.T],
    result : Result[V, ConvertError],
    kind : ConvertErrorKind,
    message : string,
    location := #caller_location
) {
    match result {
        case Ok => testing.fail(t, "the conversion should fail", location)
        case Error(error) => {
            held := error
            text :: convert_error_message(&held)
            testing.expect_eq(t, held.kind, kind, "the error's kind", location)
            starts := text.count >= message.count
            if starts {
                for at in 0..<message.count {
                    if at < text.count && text[at] != message[at] {
                        starts = false
                    }
                }
            }
            testing.expect(t, starts, text, location)
        }
    }
}

/** What push_test pushes, through its protected step. */
TestPush :: struct #scoped {
    value : any,
}

/** push_test's step. */
test_push_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    return push_typed(L, cast[ptr[TestPush]](data).value)
}

/**
 * push_typed run protected, as a host function's is: the value pushed on success; a conversion error or a raise as a
 * HostError.
 */
push_test :: fn(L : ptr[mut lua.lua_State], value : any) -> Result[void, HostError] {
    request := TestPush.{value = value}
    return protected(L, test_push_step, cast[rawptr](&request))
}

/** Check that push_test fails, with a message starting as expected (after any position). */
expect_push_failure :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua.lua_State],
    value : any,
    message : string,
    location := #caller_location
) {
    result := push_test(L, value)
    match compiler.take(&result) {
        case Ok => {
            testing.fail(t, "the push should fail", location)
            restore_top(L, -2)
        }
        case Error(error) => {
            testing.expect(t, starts_with(error.message, message), error.message, location)
            release_host_error(error)
        }
    }
}

/** Whether text starts with prefix. */
starts_with :: fn(text : string, prefix : string) -> bool {
    if text.count < prefix.count {
        return false
    }
    for at in 0..<prefix.count {
        if at < text.count && text[at] != prefix[at] {
            return false
        }
    }
    return true
}

/** Whether text holds part. */
contains :: fn(text : string, part : string) -> bool {
    if part.count == 0 {
        return true
    }
    if text.count < part.count {
        return false
    }
    for start in 0..=(text.count - part.count) {
        found := true
        for at in 0..<part.count {
            if start + at < text.count && text[start + at] != part[at] {
                found = false
                break
            }
        }
        if found {
            return true
        }
    }
    return false
}

/* Every row of the table, pushed, and seen from Lua as it should be. */
push_typed_converts_every_row #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    views : string[] = string.["a", "b"]
    dynamic : TestInner[..]
    array_add(&dynamic, TestInner.{a = 1, label = "d1"})
    array_add(&dynamic, TestInner.{})
    defer runtime.array_free(&dynamic)
    value := TestEverything.{
        flag = true,
        small = 200,
        signed = -5,
        big = 0x7FFF_FFFF_FFFF_FFFF,
        ratio = 0.5,
        precise = 2.25,
        name = "hello",
        kind = .Square,
        maybe = 3,
        fixed = int.[10, 20, 30],
        view = views,
        dynamic = dynamic,
        shape = .Rect(3, 4),
        plain = .Empty,
    }
    require_done(t, push_test(L, value), "it pushes")?
    set_global(t, L, "v")?
    run_lua(
        t,
        L,
        "assert(v.flag == true and v.small == 200 and v.signed == -5) assert(math.type(v.big) == 'integer' and v.big == math.maxinteger) assert(v.ratio == 0.5 and math.type(v.ratio) == 'float' and v.precise == 2.25) assert(v.name == 'hello' and v.kind == 'Square') assert(v.inner.a == 7 and v.inner.label == 'x') assert(v.maybe == 3 and v.nothing == nil) assert(#v.fixed == 3 and v.fixed[1] == 10 and v.fixed[3] == 30) assert(#v.view == 2 and v.view[2] == 'b') assert(#v.dynamic == 2 and v.dynamic[1].label == 'd1' and v.dynamic[2].a == 7) assert(v.shape.kind == 'Rect' and v.shape.value[1] == 3 and v.shape.value[2] == 4) assert(v.plain == 'Empty') local count = 0 for k in pairs(v) do count = count + 1 end assert(count == 15, count)"
    )?
    shapes : TestShape[4] = TestShape.[.Empty, .Circle(1.5), .Rect(1, 2), .Named(TestInner.{a = 9})]
    require_done(t, push_test(L, shapes), "a static array of unions pushes")?
    set_global(t, L, "s")?
    run_lua(
        t,
        L,
        "assert(s[1] == 'Empty') assert(s[2].kind == 'Circle' and s[2].value == 1.5) assert(s[3].kind == 'Rect' and s[3].value[2] == 2) assert(s[4].kind == 'Named' and s[4].value.a == 9 and s[4].value.label == 'x')"
    )?
    return .Ok
}

/* Every row read back from Lua, and strings as views or copies. */
read_as_reads_every_row #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    run_lua(
        t,
        L,
        "w = { flag = true, small = 255, signed = -32768, big = 3.0, ratio = 2, precise = 0.125, name = 'text', kind = 'Circle', inner = {label = 'set'}, maybe = 4, fixed = {1, 2, 3}, view = {'p', 'q', 'r'}, dynamic = {{a = 1}, {}}, shape = {kind = 'Named', value = {a = 3}}, plain = 'Empty', }"
    )?
    get_global(t, L, "w")?
    top :: lua.lua_gettop(L)
    value := testing.require_ok(t, read_as[TestEverything](L, -1), "it reads")?
    testing.expect_eq(t, lua.lua_gettop(L), top, "the stack is as it was")
    testing.expect(t, value.flag, "flag")
    testing.expect_eq(t, value.small, 255, "small")
    testing.expect_eq(t, value.signed, -32768, "signed")
    testing.expect_eq(t, value.big, 3, "an integral float reads as an integer")
    testing.expect_eq(t, value.ratio, 2, "an integer reads as a float")
    testing.expect_eq(t, value.precise, 0.125, "precise")
    testing.expect_eq(t, value.name, "text", "name")
    testing.expect(t, value.kind == .Circle, "kind")
    testing.expect_eq(t, value.inner.a, 7, "a missing field keeps its default")
    testing.expect_eq(t, value.inner.label, "set", "label")
    testing.expect_eq(t, value.maybe or_else 0, 4, "maybe")
    testing.expect(t, value.nothing is_none, "nothing")
    testing.expect_eq(t, value.fixed[2], 3, "fixed")
    testing.expect_eq(t, value.view.count, 3, "view's count")
    if value.view.count == 3 {
        testing.expect_eq(t, value.view[2], "r", "view")
    }
    dynamic :: value.dynamic
    testing.expect_eq(t, dynamic.count, 2, "dynamic's count")
    if dynamic.count == 2 {
        testing.expect_eq(t, dynamic[0].a, 1, "dynamic[1].a")
        testing.expect_eq(t, dynamic[1].a, 7, "a new element starts with its defaults")
        testing.expect_eq(t, dynamic[1].label, "x", "a new element's string default")
    }
    match value.shape {
        case Named(inner) => testing.expect_eq(t, inner.a, 3, "the union's struct value")
        case _ => testing.fail(t, "shape is Named")
    }
    testing.expect(t, value.plain == .Empty, "a bare name reads as a variant without values")
    free_typed(L, &value)
    testing.expect_eq(t, value.dynamic.count, 0, "freed arrays are emptied")
    // Copies outlive the Lua strings
    copied := testing.require_ok(t, read_as[TestEverything](L, -1, ReadOptions.{copy_strings = true}), "copies")?
    restore_top(L, top - 1)
    run_lua(t, L, "w = nil collectgarbage() collectgarbage()")?
    testing.expect_eq(t, copied.name, "text", "a copied string")
    if copied.view.count > 0 {
        testing.expect_eq(t, copied.view[0], "p", "a copied string in an array")
    }
    free_typed(L, &copied, ReadOptions.{copy_strings = true})
    return .Ok
}

/* Strict reading: each kind of mistake, with the path to it. */
read_errors_name_the_path #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    cases : TestCase[] = TestCase.[
        TestCase.{"return {small = 300}", .OUT_OF_RANGE, "TestEverything.small: value 300 doesn't fit u8"},
        TestCase.{"return {signed = -40000}", .OUT_OF_RANGE, "TestEverything.signed: value -40000 doesn't fit i16"},
        TestCase.{"return {name = 5}", .WRONG_TYPE, "TestEverything.name: expected string, got number"},
        TestCase.{"return {name = '5', flag = 1}", .WRONG_TYPE, "TestEverything.flag: expected boolean, got number"},
        TestCase.{
            "return {nmae = 'x'}",
            .UNKNOWN_KEY,
            "TestEverything: unknown field \"nmae\"; TestEverything's fields: flag,"
        },
        TestCase.{
            "return {[1] = 'x'}",
            .UNKNOWN_KEY,
            "TestEverything: a key of type number isn't a field of TestEverything"
        },
        TestCase.{
            "return {kind = 'Triangle'}",
            .UNKNOWN_NAME,
            "TestEverything.kind: unknown name \"Triangle\" for a TestKind; valid: Circle, Square"
        },
        TestCase.{"return {fixed = {1, 2}}", .WRONG_LENGTH, "TestEverything.fixed: expected 3 elements, got 2"},
        TestCase.{"return {big = 1.5}", .OUT_OF_RANGE, "TestEverything.big: number has no integer representation"},
        TestCase.{"return {big = '1'}", .WRONG_TYPE, "TestEverything.big: expected integer, got string"},
        TestCase.{
            "return {dynamic = {{}, {a = 'x'}}}",
            .WRONG_TYPE,
            "TestEverything.dynamic[2].a: expected integer, got string"
        },
        TestCase.{"return {inner = 3}", .WRONG_TYPE, "TestEverything.inner: expected table, got number"},
        TestCase.{
            "return {shape = {kind = 'Rect', value = {1}}}",
            .WRONG_LENGTH,
            "TestEverything.shape.Rect: expected a sequence of 2 values"
        },
        TestCase.{"return {shape = 'Circle'}", .WRONG_LENGTH, "TestEverything.shape: variant Circle needs a value"},
        TestCase.{
            "return {shape = {kind = 'Empty', value = 1}}",
            .WRONG_LENGTH,
            "TestEverything.shape: variant Empty has no value"
        },
        TestCase.{
            "return {shape = {kind = 'Square'}}",
            .UNKNOWN_NAME,
            "TestEverything.shape: unknown name \"Square\" for a TestShape; valid: Empty, Circle, Rect, Named"
        },
        TestCase.{
            "return {shape = {kind = 'Empty', extra = 1}}",
            .UNKNOWN_KEY,
            "TestEverything.shape: a TestShape table holds only"
        },
        TestCase.{"return {shape = {kind = 2}}", .WRONG_TYPE, "TestEverything.shape.kind: expected string, got number"},
        TestCase.{"return 'nope'", .WRONG_TYPE, "TestEverything: expected table, got string"},
        TestCase.{"return {maybe = 'x'}", .WRONG_TYPE, "TestEverything.maybe: expected integer, got string"}
    ]
    for &test in cases {
        top :: lua.lua_gettop(L)
        match lua.luaL_loadstring(L, test.code) {
            case Ok => {}
            case Error(thrown) => lua.Thrown_release(thrown)
        }
        match lua.lua_pcall(L, 0, 1, 0) {
            case Ok => {}
            case Error(thrown) => lua.Thrown_release(thrown)
        }
        expect_failure(t, read_as[TestEverything](L, -1), test.kind, test.message)
        testing.expect_eq(t, lua.lua_gettop(L), top + 1, "the stack is as it was")
        restore_top(L, top)
    }
    // Reading into a value that held arrays frees only what the failed read made
    run_lua(t, L, "bad = {dynamic = {{}, {}}, view = {'a', 7}}")?
    get_global(t, L, "bad")?
    out := TestEverything.{}
    expect_failure(t, read_typed(L, -1, &out), .WRONG_TYPE, "TestEverything.view[2]: expected string, got number")
    restore_top(L, -2)
    return .Ok
}

/* Pushing what doesn't fit Lua, or an enum value that's no member. */
push_errors_name_the_path #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    top :: lua.lua_gettop(L)
    huge : u64 = 0xFFFF_FFFF_FFFF_FFFF
    expect_push_failure(t, L, huge, "u64: value doesn't fit a Lua integer (i64)")
    odd := TestEverything.{kind = cast[TestKind](7)}
    expect_push_failure(t, L, odd, "TestEverything.kind: value isn't a member of TestKind")
    testing.expect_eq(t, lua.lua_gettop(L), top, "nothing is left pushed")
    // From the host's top level, typed_value gives the same as a HostError
    converted := typed_value(&vm, odd)
    match compiler.take(&converted) {
        case Ok(value) => {
            testing.fail(t, "typed_value refuses it")
            release_value(value)
        }
        case Error(error) => {
            testing.expect_eq(t, error.message, "TestEverything.kind: value isn't a member of TestKind", "its message")
            release_host_error(error)
        }
    }
    return .Ok
}

/* A type that can't be converted is refused as its converter is built, and nothing of the attempt is kept. */
unconvertible_types_are_refused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    state :: convert_state_of(L)
    made :: state.made.count
    expect_failure(t, prepare_type[TestBad](&vm), .UNCONVERTIBLE, "TestBad.callback: functions can't be converted")
    testing.expect_eq(t, state.made.count, made, "the attempt's converters are undone")
    testing.expect_eq(t, state.converters.count, made, "and taken out of the cache")
    bad := TestBad.{ok = 1}
    expect_push_failure(t, L, bad, "TestBad.callback: functions can't be converted")
    pointer : rawptr = null
    expect_push_failure(t, L, pointer, "pointer: pointers can't be converted")
    // An any given to push_typed is the value it holds; one held in a struct is refused
    wrapped := TestHoldsAny.{value = 3}
    expect_push_failure(t, L, wrapped, "TestHoldsAny.value: any can't be converted")
    expect_failure(t, prepare_type[TestTwiceOptional](&vm), .UNCONVERTIBLE, "TestTwiceOptional.maybe: T?? can't")
    return .Ok
}

/* Converters are built once per type and found in the cache after. */
converters_are_cached #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    state :: convert_state_of(L)
    first := testing.require_ok(t, converter_for(state, type_info_of(TestEverything)), "built")?
    made :: state.made.count
    second := testing.require_ok(t, converter_for(state, type_info_of(TestEverything)), "found")?
    testing.expect(t, first == second, "the same converter")
    testing.expect_eq(t, state.made.count, made, "nothing more is built")
    inner := testing.require_ok(t, converter_for(state, type_info_of(TestInner)), "a held type is cached too")?
    testing.expect_eq(t, state.made.count, made, "built with the type holding it")
    testing.expect(t, inner.kind == .STRUCT && inner.needs_defaults, "TestInner needs its defaults")
    return .Ok
}

/* Defaults: kept by read_typed's out, made by read_as, and refused where neither gave them. */
defaults_of_fresh_structs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    run_lua(t, L, "h = {items = {{}, {n = 2}}}")?
    get_global(t, L, "h")?
    holder := TestHolder.{}
    expect_failure(
        t,
        read_typed(L, -1, &holder),
        .NEEDS_DEFAULTS,
        "TestHolder.items: the defaults of TestDefaulted aren't known"
    )
    read := testing.require_ok(t, read_as[TestHolder](L, -1), "read_as records them")?
    items :: read.items
    testing.expect_eq(t, items.count, 2, "two items")
    if items.count == 2 {
        testing.expect_eq(t, items[0].n, 5, "the default")
        testing.expect_eq(t, items[1].n, 2, "the value")
    }
    free_typed(L, &read)
    testing.require_ok(t, read_typed(L, -1, &holder), "read_typed works once they're recorded")?
    testing.expect_eq(t, holder.items.count, 2, "two items")
    free_typed(L, &holder)
    restore_top(L, -2)
    return .Ok
}

/* A type holding itself through an array converts both ways, and a table holding itself stops at the depth limit. */
recursive_types #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    run_lua(t, L, "tree = {name = 'root', children = {{name = 'a', children = {{name = 'b'}}}, {name = 'c'}}}")?
    get_global(t, L, "tree")?
    tree := testing.require_ok(t, read_as[TestNode](L, -1), "a tree reads")?
    restore_top(L, -2)
    testing.require_eq(t, tree.children.count, 2, "two children")?
    if tree.children.count == 2 {
        testing.expect_eq(t, tree.children[0].children.count, 1, "a grandchild")
    }
    require_done(t, push_test(L, tree), "it pushes back")?
    set_global(t, L, "back")?
    run_lua(t, L, "assert(back.children[1].children[1].name == 'b' and #back.children[2].children == 0)")?
    free_typed(L, &tree)
    run_lua(t, L, "loop = {name = 'l', children = {}} loop.children[1] = loop")?
    get_global(t, L, "loop")?
    expect_failure(t, read_as[TestNode](L, -1), .TOO_DEEP, "TestNode.children[1].children[1]")
    restore_top(L, -2)
    return .Ok
}

/** Counts what passes through and the peak; frees can be counted without being done (for a free of memory no allocator gave). */
ProbingAllocator :: struct {
    inner : runtime.Allocator,
    /** Bytes given and not yet freed. */
    bytes : i64,
    /** The most bytes given at once. */
    peak : i64,
    /** How many frees were asked. */
    frees : i64,
    /** When set, frees are counted but not done. */
    keep : bool,
    /** When set, a freed block is filled with 0xDD first. */
    poison : bool,
}

/** ProbingAllocator's function. */
probing_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    counter := cast[ptr[mut ProbingAllocator]](allocator_data)
    if size == 0 && old_memory != null {
        counter.frees += 1
        if counter.keep {
            empty : mut u8[]
            return empty, null
        }
        if counter.poison && old_size > 0 {
            block :: view_of(cast[ptr[mut u8]](cast[mut rawptr](old_memory)), old_size)
            for at in 0..<block.count {
                block[at] = 0xDD
            }
        }
    }
    result, error :: counter.inner.function(counter.inner.data, size, alignment, old_memory, old_size, location)
    if error == null {
        if old_memory != null {
            counter.bytes -= cast[i64](old_size)
        }
        if size > 0 {
            counter.bytes += cast[i64](size)
        }
        if counter.bytes > counter.peak {
            counter.peak = counter.bytes
        }
    }
    return result, error
}

/** An allocator counting into counter, over context.allocator. */
probing_allocator :: fn(counter #escaping : ptr[mut ProbingAllocator]) -> runtime.Allocator {
    counter^ = ProbingAllocator.{inner = context.allocator}
    return runtime.Allocator.{probing_function, cast[rawptr](counter)}
}

/** Fail the test with a read's error, if it failed. */
expect_read :: fn[V](t : ptr[mut testing.T], result : Result[V, ConvertError], what : string, location := #caller_location) {
    match result {
        case Ok => {}
        case Error(error) => {
            held := error
            testing.note(t, "%: %", what, convert_error_message(&held))
            testing.fail(t, what, location)
        }
    }
}

/**
 * A struct whose field's default is a view. Its array is made on the stack of whoever stores the defaults, so a
 * recorded image keeps a copy of its own (keep_default_arrays).
 */
TestTags :: struct {
    tags : string[] = string.["a", "b"],
    n : int,
}

/*
 * Regression (bug 2): free_typed frees only what the read allocated: a default's view (static data here) is the
 * read's own copy, so freeing it gives back exactly what was taken, and the default itself is untouched.
 */
free_typed_keeps_defaults #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    run_lua(t, L, "__value = {n = 1}")?
    get_global(t, L, "__value")?
    counter := runtime.new(ProbingAllocator)
    defer runtime.free(counter)
    allocator := probing_allocator(counter)
    counter.poison = true
    for round in 0..<2 {
        push_context counting (allocator = allocator) {
            value := testing.require_ok(t, read_as[TestTags](L, -1), "it reads")?
            testing.expect_eq(t, value.tags.count, 2, "the default's elements")
            for text, at in value.tags {
                testing.expect_eq(t, text, if at == 0 { "a" } else { "b" }, "the default's strings")
            }
            free_typed(L, &value)
        }
        testing.expect_eq(t, counter.bytes, 0, "free_typed gives back what the read took, and only that")
    }
    fresh : TestTags
    testing.expect_eq(t, fresh.tags.count, 2, "the default itself is untouched")
    restore_top(L, -2)
    return .Ok
}

/* Regression (bug 7): a table that isn't a sequence doesn't read as an array. */
arrays_refuse_other_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    codes : string[] = string.["__value = {kind = 'x', x = 1}", "__value = {1, 2, x = 3}", "__value = {[0] = 1}", "__value = {[1.5] = 1}"]
    for code in codes {
        run_lua(t, L, code)?
        get_global(t, L, "__value")?
        testing.expect(t, read_as[int[..]](L, -1) is_error, code)
        testing.expect(t, read_as[int[]](L, -1) is_error, code)
        restore_top(L, -2)
    }
    run_lua(t, L, "__value = {kind = 'x'}")?
    get_global(t, L, "__value")?
    expect_failure(t, read_as[int[..]](L, -1), .UNKNOWN_KEY, "int[..]: a sequence's keys are its indexes from 1")
    restore_top(L, -2)
    return .Ok
}

/** A union variant whose values are optional. */
TestMaybe :: union {
    Nothing,
    Maybe(int?),
    Pair(int, int?),
}

/** An optional int, to write arrays of them. */
TestOptionalInt :: alias int?

/* Regression (bugs 5 and 6): optional values in variants and arrays round-trip, trailing Nones included. */
optionals_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    none : int? = null
    one : int? = 1
    variants : TestMaybe[] = TestMaybe.[TestMaybe.Maybe(none), TestMaybe.Pair(1, none), TestMaybe.Maybe(one)]
    for variant in variants {
        require_done(t, push_test(L, variant), "pushes")?
        back :: read_as[TestMaybe](L, -1)
        expect_read(t, back, "reads back")
        restore_top(L, -2)
    }
    fixed : TestOptionalInt[3] = TestOptionalInt.[one, none, none]
    require_done(t, push_test(L, fixed), "pushes")?
    expect_read(t, read_as[TestOptionalInt[3]](L, -1), "a static array of optionals")
    restore_top(L, -2)
    view : TestOptionalInt[] = TestOptionalInt.[one, none]
    require_done(t, push_test(L, view), "pushes")?
    back :: read_as[TestOptionalInt[]](L, -1)
    expect_read(t, back, "a view of optionals")
    match back {
        case Ok(value) => testing.expect_eq(t, value.count, 2, "the trailing None comes back")
        case Error => {}
    }
    restore_top(L, -2)
    // Without an n, a sequence of optionals ends at its border
    run_lua(t, L, "__value = {1, nil, 3}")?
    get_global(t, L, "__value")?
    holes :: read_as[TestOptionalInt[..]](L, -1)
    expect_read(t, holes, "holes read as None")
    restore_top(L, -2)
    return .Ok
}

/** A group of names, for allocation checks. */
TestGroup :: struct {
    names : string[],
    n : int,
}

/** Groups, for allocation checks. */
TestGroups :: struct {
    groups : TestGroup[..],
    maybe : TestGroup?,
}

/* A read failing halfway frees everything it allocated; one that succeeds is freed whole by free_typed. */
failed_reads_leave_nothing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    counter := runtime.new(ProbingAllocator)
    defer runtime.free(counter)
    allocator := probing_allocator(counter)
    cases : string[] = string.[
        "__value = {groups = {{names = {'a'}}, {names = {'b', 5}}}}",
        "__value = {groups = {{names = {'a'}}, {names = {'b'}, n = 'x'}}}",
        "__value = {groups = {{names = {'a'}}}, maybe = {names = {'c', 'd', {}}}}",
        "__value = {maybe = {names = {'c'}}, groups = {{names = {'a'}}, 7}}"
    ]
    for code in cases {
        run_lua(t, L, code)?
        get_global(t, L, "__value")?
        push_context counting (allocator = allocator) {
            testing.expect(t, read_as[TestGroups](L, -1, ReadOptions.{copy_strings = true}) is_error, code)
        }
        testing.expect_eq(t, counter.bytes, 0, code)
        restore_top(L, -2)
    }
    run_lua(t, L, "__value = {groups = {{names = {'a', 'b'}}, {names = {}}}, maybe = {names = {'c'}, n = 2}}")?
    get_global(t, L, "__value")?
    push_context counting (allocator = allocator) {
        value := testing.require_ok(t, read_as[TestGroups](L, -1, ReadOptions.{copy_strings = true}), "reads")?
        free_typed(L, &value, ReadOptions.{copy_strings = true})
    }
    testing.expect_eq(t, counter.bytes, 0, "free_typed frees a whole read")
    restore_top(L, -2)
    return .Ok
}

/** A big element, for the host memory a sequence's length could make a read take. */
TestBig :: struct {
    bytes : u8[1024],
}

/* Regression (bug 9): a read grows as it reads, so a long sequence failing at its first element allocates little. */
reads_grow_as_they_go #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    run_lua(t, L, "local t = {} for i = 1, 20000 do t[i] = true end __value = t")?
    get_global(t, L, "__value")?
    counter := runtime.new(ProbingAllocator)
    defer runtime.free(counter)
    allocator := probing_allocator(counter)
    push_context counting (allocator = allocator) {
        testing.expect(t, read_as[TestBig[]](L, -1) is_error, "true isn't a TestBig")
    }
    testing.expect_lt(t, counter.peak, 100000, "a read failing at its first element allocates little: %1 bytes")
    restore_top(L, -2)
    return .Ok
}

/** A view before a struct with defaults. */
TestOuter :: struct {
    list : int[],
    inner : TestInner,
}

/* Regression (bug 4): a struct holding a defaulted struct after a view field reads with its defaults, made fresh. */
defaults_after_a_view_field #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    run_lua(t, L, "__value = {{}}")?
    get_global(t, L, "__value")?
    result :: read_as[TestOuter[..]](L, -1)
    expect_read(t, result, "it reads")
    match result {
        case Ok(value) => {
            testing.expect_eq(t, value.count, 1, "one element")
            for &element in value {
                testing.expect_eq(t, element.inner.a, 7, "the inner default")
            }
        }
        case Error => {}
    }
    restore_top(L, -2)
    return .Ok
}

/* Floats at an integer's and f32's edges, and strings with zeros. */
edges_convert_exactly #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    run_lua(t, L, "__value = math.mininteger + 0.0")?
    get_global(t, L, "__value")?
    testing.expect_eq(t, read_as[i64](L, -1) or_else 0, -9223372036854775807 - 1, "-2^63 as a float")
    restore_top(L, -2)
    bad : string[] = string.["__value = 2.0^63", "__value = 0/0", "__value = 1/0", "__value = 0.5"]
    for code in bad {
        run_lua(t, L, code)?
        get_global(t, L, "__value")?
        testing.expect(t, read_as[i64](L, -1) is_error, code)
        restore_top(L, -2)
    }
    // f32: a finite number past its range is refused, not made infinite; infinities stay
    run_lua(t, L, "__value = 1e300")?
    get_global(t, L, "__value")?
    expect_failure(t, read_as[f32](L, -1), .OUT_OF_RANGE, "f32: value 1e+300 doesn't fit f32")
    restore_top(L, -2)
    run_lua(t, L, "__value = 1/0")?
    get_global(t, L, "__value")?
    testing.expect(t, read_as[f32](L, -1) is_ok, "infinity reads as f32")
    testing.expect(t, read_as[f16](L, -1) is_ok, "infinity reads as f16")
    restore_top(L, -2)
    // f16: 65504 is its largest, and 65520 the first that would round to an infinity
    run_lua(t, L, "__value = 65520")?
    get_global(t, L, "__value")?
    expect_failure(t, read_as[f16](L, -1), .OUT_OF_RANGE, "f16: value 65520 doesn't fit f16")
    restore_top(L, -2)
    run_lua(t, L, "__value = 0.1")?
    get_global(t, L, "__value")?
    tenth : f16 = 0.1
    testing.expect_eq(t, read_as[f16](L, -1) or_else 0.0, tenth, "rounded to the nearest f16")
    restore_top(L, -2)
    require_done(t, push_test(L, tenth), "an f16 pushes")?
    set_global(t, L, "h")?
    run_lua(t, L, "assert(h == 0.0999755859375)")?
    text :: "a\u{0}b"
    require_done(t, push_test(L, text), "pushes")?
    set_global(t, L, "s")?
    run_lua(t, L, "assert(#s == 3 and s:byte(2) == 0)")?
    return .Ok
}

/** A big struct, to push into a full Lua. */
TestBigPush :: struct {
    text : string,
    n : int,
}

/** A host function pushing a TestBigPush whose text is 4000 bytes, passing a raise on. */
push_big :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    text : u8[4000]
    for at in 0..<text.count {
        text[at] = cast[u8]('a') + cast[u8](at % 26)
    }
    push_typed(L, TestBigPush.{text = string_of(&text[0], text.count), n = 1})?
    return .Ok(1)
}

/** Register push_big as the global push_big. */
register_push_big :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_pushcfunction(L, push_big)
    return lua.lua_setglobal(L, "push_big")
}

/** Fill vm's cap with live data (the global kept), leaving room bytes free. */
fill_the_cap :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm], room : usize) -> testing.Outcome {
    filler := require_ok(t, load_text(vm, "kept = false pcall(function() while true do kept = {kept} end end)", "fill"), "load")?
    set_memory_cap(vm, memory_usage(vm) + room)
    none : Value[]
    filled := call(vm, &filler, none)
    release_ref(filler)
    release_values(require_ok(t, filled, "fill")?)
    return .Ok
}

/** Drop what fill_the_cap made, lifting the cap. */
empty_the_cap :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    set_memory_cap(vm, null)
    cleanup := require_ok(t, load_text(vm, "kept = nil collectgarbage()", "c"), "load")?
    none : Value[]
    cleared := call(vm, &cleanup, none)
    release_ref(cleanup)
    release_values(require_ok(t, cleared, "clear")?)
    return .Ok
}

/*
 * Regression (api review): a push that runs out of memory raises, in a host function as a Lua error passed on (no
 * status left set behind a normal return), and from the host's top level, through typed_value, as a HostError (no
 * abort).
 */
pushes_out_of_memory_raise #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := require_ok(t, open_vm(), "open")?
    defer close_vm(vm)
    require_done(t, protected(vm.L, register_push_big, null), "register")?
    chunk := require_ok(t, load_text(&vm, "local r = push_big() return r.n", "big"), "load")?
    defer release_ref(compiler.take(&chunk))
    fill_the_cap(t, &vm, 2048)?
    none : Value[]
    failed := call(&vm, &chunk, none)
    text : u8[4000]
    converted := typed_value(&vm, TestBigPush.{text = string_of(&text[0], text.count), n = 1})
    empty_the_cap(t, &vm)?
    match compiler.take(&failed) {
        case Ok(values) => {
            testing.fail(t, "the call fails")
            release_values(values)
        }
        case Error(error) => {
            testing.expect_eq(t, error.kind, HostErrorKind.Memory, "with a memory error")
            release_host_error(error)
        }
    }
    match compiler.take(&converted) {
        case Ok(value) => {
            testing.fail(t, "typed_value fails")
            release_value(value)
        }
        case Error(error) => {
            testing.expect_eq(t, error.kind, HostErrorKind.Memory, "with a memory error")
            release_host_error(error)
        }
    }
    // And the Vm goes on
    worked := call(&vm, &chunk, none)
    values := require_ok(t, worked, "the call works with room")?
    testing.expect_eq(t, values.count, 1, "one value")
    release_values(values)
    return .Ok
}

/** A generic struct, to check the converter cache keeps instances apart. */
TestBox :: struct[T] {
    v : T,
}

/* Generic instances get converters of their own. */
generic_instances_convert_apart #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    require_done(t, push_test(L, TestBox[int].{v = 1}), "int box")?
    set_global(t, L, "a")?
    require_done(t, push_test(L, TestBox[string].{v = "s"}), "string box")?
    set_global(t, L, "b")?
    run_lua(t, L, "assert(math.type(a.v) == 'integer' and b.v == 's')")?
    return .Ok
}
