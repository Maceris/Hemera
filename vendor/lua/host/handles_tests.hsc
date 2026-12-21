package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * Tests of handle types (handles.hsc) and actions (actions.hsc): identity, the metatable's protections, __gc, handles
 * in converted structs, an action's round trip from Lua with its errors, and what a call costs.
 */

/** A handle as a host gives it out: an index and the generation it was made in. */
TestHandle :: struct {
    index : u32,
    generation : u32,
}

/** A struct holding a handle, converted with it. */
TestHandleHolder :: struct {
    node : TestHandle,
    weight : int,
}

/** How many handles test_release released: a context extension, as release functions get no data of their own. */
ReleaseCount :: struct {
    count : int,
    /** The sum of the released handles' indexes. */
    indexes : int,
}

/** A release function: counts in the context's ReleaseCount. */
test_release :: fn(handle : TestHandle) {
    counter :: runtime.get_extension(ReleaseCount) or_return void
    writable :: cast[ptr[mut ReleaseCount]](counter)
    writable.count += 1
    writable.indexes += cast[int](handle.index)
}

/** A method: h:index() gives the handle's index, checking it's a TestHandle. */
test_handle_index :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    handle :: check_handle[TestHandle](L, 1)?
    lua.lua_pushinteger(L, cast[i64](handle.index))
    return .Ok(1)
}

/** The generation a TestHandle is live in; others are stale, which only the host can tell. */
TEST_LIVE_GENERATION :: 2

/** A method: h:is_live() says whether the host still has what the handle names. */
test_handle_is_live :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    handle :: check_handle[TestHandle](L, 1)?
    lua.lua_pushboolean(L, if handle.generation == TEST_LIVE_GENERATION { 1 } else { 0 })
    return .Ok(1)
}

/* Handles: identity by value, the metatable hidden and fixed, methods, check_handle's error, and in a struct. */
handles_carry_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    methods : lua.luaL_Reg[] = lua.luaL_Reg.[
        lua.luaL_Reg.{name = "index", func = test_handle_index},
        lua.luaL_Reg.{name = "is_live", func = test_handle_is_live}
    ]
    testing.require_ok(t, register_handle_type(&vm, TestHandle, methods, null), "it registers")?
    expect_failure(
        t,
        register_handle_type(&vm, TestHandle, methods, null),
        .ALREADY_CONVERTED,
        "TestHandle: converted already"
    )
    testing.require_ok(t, push_handle(L, TestHandle.{index = 4, generation = 1}), "a pushes")?
    set_global(t, L, "a")?
    testing.require_ok(t, push_handle(L, TestHandle.{index = 4, generation = 1}), "b pushes")?
    set_global(t, L, "b")?
    testing.require_ok(t, push_handle(L, TestHandle.{index = 4, generation = 2}), "c pushes")?
    set_global(t, L, "c")?
    run_lua(t, L, "assert(a == b and a ~= c and rawequal(a, a) and not rawequal(a, b))")?
    run_lua(t, L, "assert(type(a) == 'userdata' and a:index() == 4)")?
    run_lua(t, L, "assert(getmetatable(a) == false)")?
    // A stale handle still converts: whether what it names is gone is the host's to say
    run_lua(t, L, "assert(c:is_live() and not a:is_live())")?
    run_lua(t, L, "assert(not pcall(setmetatable, a, {}))")?
    run_lua(t, L, "assert(tostring(a):find('^TestHandle: '))")?
    run_lua(t, L, "local ok, e = pcall(a.index, 5) assert(not ok and e:find('TestHandle expected, got number'), e)")?
    run_lua(t, L, "local ok, e = pcall(a.index, {}) assert(not ok and e:find('TestHandle expected, got table'), e)")?
    // In a struct, both ways
    holder := TestHandleHolder.{node = TestHandle.{index = 9, generation = 3}, weight = 2}
    testing.require_ok(t, push_typed(L, holder), "a struct holding a handle pushes")?
    set_global(t, L, "h")?
    run_lua(t, L, "assert(h.node:index() == 9 and h.weight == 2) h.node = c")?
    get_global(t, L, "h")?
    back := testing.require_ok(t, read_as[TestHandleHolder](L, -1), "and reads")?
    testing.expect_eq(t, back.node.index, 4, "the handle's index")
    testing.expect_eq(t, back.node.generation, 2, "the handle's generation")
    restore_top(L, -2)
    run_lua(t, L, "bad = {node = {index = 1, generation = 1}}")?
    get_global(t, L, "bad")?
    expect_failure(
        t,
        read_as[TestHandleHolder](L, -1),
        .WRONG_TYPE,
        "TestHandleHolder.node: expected TestHandle, got table"
    )
    restore_top(L, -2)
    return .Ok
}

/* A release function runs once per collected handle, and for those left when the Vm closes. */
handles_are_released #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ReleaseCount)
    defer runtime.free(counter)
    node := runtime.extension_node(counter)
    push_context counting (extensions = &node) {
        vm := open_test_vm(t)?
        L :: vm.L
        no_methods : lua.luaL_Reg[]
        testing.require_ok(t, register_handle_type(&vm, TestHandle, no_methods, test_release), "it registers")?
        for index in 0..<3 {
            testing.require_ok(t, push_handle(L, TestHandle.{index = cast[u32](index) + 1}), "a handle pushes")?
            restore_top(L, -2)
        }
        testing.require_ok(t, push_handle(L, TestHandle.{index = 100}), "a kept handle pushes")?
        set_global(t, L, "kept")?
        run_lua(t, L, "collectgarbage() collectgarbage()")?
        testing.expect_eq(t, counter.count, 3, "each dropped handle is released once")
        testing.expect_eq(t, counter.indexes, 6, "with its own value")
        close_vm(vm)
        testing.expect_eq(t, counter.count, 4, "the kept one is released as the Vm closes")
        testing.expect_eq(t, counter.indexes, 106, "with its value")
    }
    return .Ok
}

/** An action's parameters. */
TestAddParams :: struct {
    x : int,
    y : int = 2,
    label : string,
}

/** An action's result. */
TestAddResult :: struct {
    total : int,
    text : string,
}

/** An action: adds, and fails on a negative x. */
test_add :: fn(params : TestAddParams) -> Result[TestAddResult, ActionError] {
    if params.x < 0 {
        return .Error(ActionError.{message = "x is negative"})
    }
    return .Ok(TestAddResult.{total = params.x + params.y, text = params.label})
}

/** An action without a result: counts its calls in the context's ReleaseCount. */
test_count :: fn(params : TestAddParams) -> ActionError? {
    counter :: runtime.get_extension(ReleaseCount) or_return null
    writable :: cast[ptr[mut ReleaseCount]](counter)
    writable.count += params.x
    return null
}

/** Push an action, failing the test if Lua can't. */
push_test_action :: fn(t : ptr[mut testing.T], L : ptr[mut lua.lua_State], action : Action) -> testing.Outcome {
    match push_action(L, action) {
        case Ok => return .Ok
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "the action pushes")
            return .Error(.Failed)
        }
    }
}

/** A plain host function, for the cost of a call without conversion: gives its argument back. */
test_identity :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.lua_settop(L, 1)?
    return .Ok(1)
}

/* An action called from Lua: parameters read strictly with defaults, the result converted back, errors raised. */
actions_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ReleaseCount)
    defer runtime.free(counter)
    node := runtime.extension_node(counter)
    push_context counting (extensions = &node) {
        vm := open_test_vm(t)?
        defer close_vm(vm)
        L :: vm.L
        add :: testing.require_ok(t, new_action_with_result(L, "add", test_add), "add binds")?
        count :: testing.require_ok(t, new_action(L, "count", test_count), "count binds")?
        push_test_action(t, L, add)?
        set_global(t, L, "add")?
        push_test_action(t, L, count)?
        set_global(t, L, "count")?
        run_lua(t, L, "local r = add{x = 1, label = 'hi'} assert(r.total == 3 and r.text == 'hi')")?
        run_lua(t, L, "local r = add{x = 1, y = 10, label = 'a'} assert(r.total == 11)")?
        run_lua(t, L, "assert(select('#', count{x = 5}) == 0)")?
        testing.expect_eq(t, counter.count, 5, "count ran")
        run_lua(t, L, "count() count(nil)")?
        run_lua(
            t,
            L,
            "local ok, e = pcall(add, {x = 'no'}) assert(not ok and e == 'TestAddParams.x: expected integer, got string', e) ok, e = pcall(add, {x = 1, why = 2}) assert(not ok and e:find('unknown field \"why\"'), e) ok, e = pcall(add, {x = 1}, 2) assert(not ok and e:find('add takes one argument'), e) local function f() local r = add{x = -1} return r end ok, e = pcall(f) assert(not ok and e:find('^%[string \".*\"%]:1: x is negative$'), e)"
        )?
        return .Ok
    }
}

/* What an action call costs against a plain host function call, and a conversion of its parameters alone. */
action_call_cost #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    add :: testing.require_ok(t, new_action_with_result(L, "add", test_add), "add binds")?
    push_test_action(t, L, add)?
    set_global(t, L, "add")?
    lua.lua_pushcfunction(L, test_identity)
    set_global(t, L, "identity")?
    calls :: 200000
    start := context.clock.monotonic(context.clock.data)
    run_lua(t, L, "local p = {x = 1, label = 'a'} for i = 1, 200000 do identity(p) end")?
    plain := context.clock.monotonic(context.clock.data)
    run_lua(t, L, "local p = {x = 1, label = 'a'} for i = 1, 200000 do add(p) end")?
    action := context.clock.monotonic(context.clock.data)
    run_lua(t, L, "p = {x = 1, y = 3, label = 'abc'}")?
    get_global(t, L, "p")?
    for index in 0..<calls {
        _ = read_as[TestAddParams](L, -1)
    }
    reading := context.clock.monotonic(context.clock.data)
    restore_top(L, -2)
    result := TestAddResult.{total = 4, text = "abc"}
    for index in 0..<calls {
        _ = push_typed(L, result)
        restore_top(L, -2)
    }
    pushing := context.clock.monotonic(context.clock.data)
    runtime.log_info(
        "per call: plain host function % ns, action (3-field table in, 2-field out) % ns, read_as % ns, push_typed % ns",
        cast[i64](plain - start) / calls,
        cast[i64](action - plain) / calls,
        cast[i64](reading - action) / calls,
        cast[i64](pushing - reading) / calls
    )
    return .Ok
}
