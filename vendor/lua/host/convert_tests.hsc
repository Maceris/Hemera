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
            held := vm
            return .Ok(compiler.take(&held))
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
    testing.require_ok(t, push_typed(L, value), "it pushes")?
    set_global(t, L, "v")?
    run_lua(
        t,
        L,
        "assert(v.flag == true and v.small == 200 and v.signed == -5) assert(math.type(v.big) == 'integer' and v.big == math.maxinteger) assert(v.ratio == 0.5 and math.type(v.ratio) == 'float' and v.precise == 2.25) assert(v.name == 'hello' and v.kind == 'Square') assert(v.inner.a == 7 and v.inner.label == 'x') assert(v.maybe == 3 and v.nothing == nil) assert(#v.fixed == 3 and v.fixed[1] == 10 and v.fixed[3] == 30) assert(#v.view == 2 and v.view[2] == 'b') assert(#v.dynamic == 2 and v.dynamic[1].label == 'd1' and v.dynamic[2].a == 7) assert(v.shape.kind == 'Rect' and v.shape.value[1] == 3 and v.shape.value[2] == 4) assert(v.plain == 'Empty') local count = 0 for k in pairs(v) do count = count + 1 end assert(count == 15, count)"
    )?
    shapes : TestShape[4] = TestShape.[.Empty, .Circle(1.5), .Rect(1, 2), .Named(TestInner.{a = 9})]
    testing.require_ok(t, push_typed(L, shapes), "a static array of unions pushes")?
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
    expect_failure(t, push_typed(L, huge), .OUT_OF_RANGE, "u64: value doesn't fit a Lua integer (i64)")
    odd := TestEverything.{kind = cast[TestKind](7)}
    expect_failure(t, push_typed(L, odd), .OUT_OF_RANGE, "TestEverything.kind: value isn't a member of TestKind")
    testing.expect_eq(t, lua.lua_gettop(L), top, "nothing is left pushed")
    return .Ok
}

/* A type that can't be converted is refused as its converter is built, and nothing of the attempt is kept. */
unconvertible_types_are_refused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    state :: convert_state_of(L)
    made :: state.made.count
    bad := TestBad.{ok = 1}
    expect_failure(t, push_typed(L, bad), .UNCONVERTIBLE, "TestBad.callback: functions can't be converted")
    testing.expect_eq(t, state.made.count, made, "the attempt's converters are undone")
    testing.expect_eq(t, state.converters.count, made, "and taken out of the cache")
    expect_failure(t, push_typed(L, bad), .UNCONVERTIBLE, "TestBad.callback: functions can't be converted")
    pointer : rawptr = null
    expect_failure(t, push_typed(L, pointer), .UNCONVERTIBLE, "pointer: pointers can't be converted")
    // An any given to push_typed is the value it holds; one held in a struct is refused
    wrapped := TestHoldsAny.{value = 3}
    expect_failure(t, push_typed(L, wrapped), .UNCONVERTIBLE, "TestHoldsAny.value: any can't be converted")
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
    testing.require_ok(t, push_typed(L, tree), "it pushes back")?
    set_global(t, L, "back")?
    run_lua(t, L, "assert(back.children[1].children[1].name == 'b' and #back.children[2].children == 0)")?
    free_typed(L, &tree)
    run_lua(t, L, "loop = {name = 'l', children = {}} loop.children[1] = loop")?
    get_global(t, L, "loop")?
    expect_failure(t, read_as[TestNode](L, -1), .TOO_DEEP, "TestNode.children[1].children[1]")
    restore_top(L, -2)
    return .Ok
}
