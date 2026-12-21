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

/** How many handles test_release released: the Vm's app (VmOptions.app), which release functions get. */
ReleaseCount :: struct {
    count : int,
    /** The sum of the released handles' indexes. */
    indexes : int,
}

/** A release function: counts in the app's ReleaseCount. */
test_release :: fn(app : rawptr, handle : TestHandle) {
    if app == null {
        return void
    }
    writable :: cast[ptr[mut ReleaseCount]](app)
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
    require_done(t, push_test(L, TestHandle.{index = 4, generation = 1}), "a pushes")?
    set_global(t, L, "a")?
    require_done(t, push_test(L, TestHandle.{index = 4, generation = 1}), "b pushes")?
    set_global(t, L, "b")?
    require_done(t, push_test(L, TestHandle.{index = 4, generation = 2}), "c pushes")?
    set_global(t, L, "c")?
    // Equal handles are the same userdata while one is alive: rawequal, and the same table key
    run_lua(t, L, "assert(a == b and a ~= c and rawequal(a, a) and rawequal(a, b))")?
    run_lua(t, L, "local t = {} t[a] = 1 assert(t[b] == 1 and t[c] == nil)")?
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
    require_done(t, push_test(L, holder), "a struct holding a handle pushes")?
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

/*
 * A release function runs once per collected handle, given the app, whether the collection is in a call, in the
 * host's own collect_garbage outside any run, or at close_vm.
 */
handles_are_released #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ReleaseCount)
    defer runtime.free(counter)
    vm := require_ok(t, open_vm(VmOptions.{app = cast[rawptr](counter)}), "a Vm opens")?
    L :: vm.L
    no_methods : lua.luaL_Reg[]
    testing.require_ok(t, register_handle_type(&vm, TestHandle, no_methods, test_release), "it registers")?
    for index in 0..<3 {
        require_done(t, push_test(L, TestHandle.{index = cast[u32](index) + 1}), "a handle pushes")?
        restore_top(L, -2)
    }
    require_done(t, push_test(L, TestHandle.{index = 100}), "a kept handle pushes")?
    set_global(t, L, "kept")?
    run_lua(t, L, "collectgarbage() collectgarbage()")?
    testing.expect_eq(t, counter.count, 3, "each dropped handle is released once")
    testing.expect_eq(t, counter.indexes, 6, "with its own value")
    require_done(t, push_test(L, TestHandle.{index = 7}), "another handle pushes")?
    restore_top(L, -2)
    require_done(t, collect_garbage(&vm), "collect_garbage")?
    testing.expect_eq(t, counter.count, 4, "the host's own collection releases it, with the app")
    close_vm(vm)
    testing.expect_eq(t, counter.count, 5, "the kept one is released as the Vm closes")
    testing.expect_eq(t, counter.indexes, 113, "with its value")
    return .Ok
}

/*
 * A handle type's __gc, reached by a trusted script (debug.getmetatable; a binary chunk can reach it too), releases
 * only a userdata of its own type, and only once: another type's handle of the same size, a table and a number are
 * refused, a second call releases nothing, and the released userdata no longer reads as a handle nor is released
 * again when it's collected.
 */
handle_gc_releases_its_own_type_once #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ReleaseCount)
    defer runtime.free(counter)
    vm := require_ok(
        t,
        open_vm(VmOptions.{app = cast[rawptr](counter), libraries = DEFAULT_LIBRARIES | lua.LUA_DBLIBK}),
        "a Vm opens"
    )?
    L :: vm.L
    methods : lua.luaL_Reg[] = lua.luaL_Reg.[lua.luaL_Reg.{name = "index", func = test_handle_index}]
    no_methods : lua.luaL_Reg[]
    testing.require_ok(t, register_handle_type(&vm, TestHandle, methods, test_release), "it registers")?
    testing.require_ok(t, register_handle_type(&vm, TestPadded, no_methods, null), "another type registers")?
    require_done(t, push_test(L, TestHandle.{index = 5}), "a handle pushes")?
    set_global(t, L, "h")?
    require_done(t, push_test(L, TestPadded.{index = 9}), "the other type's pushes")?
    set_global(t, L, "p")?
    run_lua(t, L, "local gc = debug.getmetatable(h).__gc gc(p) gc({}) gc(5) gc() assert(p ~= nil)")?
    testing.expect_eq(t, counter.count, 0, "nothing but its own type is released")
    run_lua(t, L, "local gc = debug.getmetatable(h).__gc gc(h) gc(h) assert(debug.getmetatable(h) == nil)")?
    testing.expect_eq(t, counter.count, 1, "its own handle is released once")
    testing.expect_eq(t, counter.indexes, 5, "with its value")
    run_lua(t, L, "local ok, e = pcall(function () return h:index() end) assert(not ok)")?
    run_lua(t, L, "h = nil collectgarbage() collectgarbage()")?
    testing.expect_eq(t, counter.count, 1, "nor released again when collected")
    close_vm(vm)
    testing.expect_eq(t, counter.count, 1, "nor as the Vm closes")
    return .Ok
}

/** A handle with padding after its fields. */
TestPadded :: struct {
    index : u32,
    tag : u8,
}

/** A handle holding something no handle may: a string. */
TestNotPlain :: struct {
    name : string,
}

/* Two handles equal member by member are one handle, whatever their padding holds; a handle type is plain data. */
handles_ignore_padding #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    no_methods : lua.luaL_Reg[]
    testing.require_ok(t, register_handle_type(&vm, TestPadded, no_methods, null), "registers")?
    raw : u64 = 0xAABB_CC00_0000_0001
    dirty :: bit_cast[TestPadded](raw)
    clean := TestPadded.{index = 1, tag = 0}
    testing.expect(t, dirty.index == clean.index && dirty.tag == clean.tag, "the same members")
    require_done(t, push_test(L, dirty), "pushes")?
    set_global(t, L, "a")?
    require_done(t, push_test(L, clean), "pushes")?
    set_global(t, L, "b")?
    run_lua(t, L, "assert(a == b and rawequal(a, b))")?
    expect_failure(
        t,
        register_handle_type(&vm, TestNotPlain, no_methods, null),
        .UNCONVERTIBLE,
        "TestNotPlain: a handle type is plain data"
    )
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

/** An action: adds, and fails on a negative x, with a message formatted in the call's scratch. */
test_add :: fn(
    call : ptr[mut ActionCall],
    params : ptr[TestAddParams],
    result : ptr[mut TestAddResult]
) -> ActionError? {
    if params.x < 0 {
        return action_error(call, "x is negative: %", params.x)
    }
    result^ = TestAddResult.{total = params.x + params.y, text = params.label}
    return null
}

/** An action without a result: counts its calls in the app's ReleaseCount. */
test_count :: fn(call : ptr[mut ActionCall], params : ptr[TestAddParams]) -> ActionError? {
    if call.app != null {
        cast[ptr[mut ReleaseCount]](call.app).count += params.x
    }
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
    vm := require_ok(t, open_vm(VmOptions.{app = cast[rawptr](counter)}), "a Vm opens")?
    defer close_vm(vm)
    L :: vm.L
    add :: testing.require_ok(t, new_action_with_result(&vm, "add", test_add), "add binds")?
    count :: testing.require_ok(t, new_action(&vm, "count", test_count), "count binds")?
    push_test_action(t, L, add)?
    set_global(t, L, "add")?
    push_test_action(t, L, count)?
    set_global(t, L, "count")?
    run_lua(t, L, "local r = add{x = 1, label = 'hi'} assert(r.total == 3 and r.text == 'hi')")?
    run_lua(t, L, "local r = add{x = 1, y = 10, label = 'a'} assert(r.total == 11)")?
    run_lua(t, L, "assert(select('#', count{x = 5}) == 0)")?
    testing.expect_eq(t, counter.count, 5, "count ran, with the app")
    run_lua(t, L, "count() count(nil)")?
    // Argument errors name the action and the argument, as luaL_argerror does, at the caller's position
    run_lua(
        t,
        L,
        "local ok, e = pcall(add, {x = 'no'}) assert(not ok and e == \"bad argument #1 to 'add' (TestAddParams.x: expected integer, got string)\", e)"
    )?
    run_lua(
        t,
        L,
        "local function f() return add{x = 'no'} end local ok, e = pcall(f) assert(not ok and e:find(\"^%[string \\\".*\\\"%]:1: bad argument #1 to 'add'\"), e)"
    )?
    run_lua(t, L, "local ok, e = pcall(add, {x = 1, why = 2}) assert(not ok and e:find('unknown field \"why\"'), e)")?
    run_lua(t, L, "local ok, e = pcall(add, {x = 1}, 2) assert(not ok and e:find(\"bad argument #2 to 'add'\"), e)")?
    run_lua(
        t,
        L,
        "local function f() local r = add{x = -1} return r end local ok, e = pcall(f) assert(not ok and e:find('^%[string \".*\"%]:1: x is negative: %-1$'), e)"
    )?
    // In a coroutine too
    run_lua(
        t,
        L,
        "local co = coroutine.wrap(function() return add{x = 1, y = 2, label = 'c'} end) assert(co().total == 3)"
    )?
    return .Ok
}

/* What an action call costs against a plain host function call, and a conversion of its parameters alone. */
action_call_cost #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    add :: testing.require_ok(t, new_action_with_result(&vm, "add", test_add), "add binds")?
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
        match push_typed(L, result) {
            case Ok => restore_top(L, -2)
            case Error(thrown) => lua.Thrown_release(thrown) // Unreachable: the result converts, and Lua has the memory
        }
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

/** The action over TestTags: gives its parameters back. */
test_tags_action :: fn(call : ptr[mut ActionCall], params : ptr[TestTags], result : ptr[mut TestTags]) -> ActionError? {
    result^ = params^
    return null
}

/*
 * Regression (bug 2): an action whose parameters keep a default view (static data) frees nothing it didn't allocate:
 * the default survives call after call, and freed memory is poisoned, so a free of it would show.
 */
actions_keep_defaults #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ProbingAllocator)
    defer runtime.free(counter)
    allocator := probing_allocator(counter)
    counter.poison = true
    vm := require_ok(t, open_vm(VmOptions.{allocator = allocator}), "a Vm opens")?
    defer close_vm(vm)
    L :: vm.L
    act :: testing.require_ok(t, new_action_with_result(&vm, "tags", test_tags_action), "binds")?
    push_test_action(t, L, act)?
    set_global(t, L, "tags")?
    run_lua(
        t,
        L,
        "for i = 1, 50 do local r = tags{n = i} assert(r.n == i and #r.tags == 2 and r.tags[1] == 'a' and r.tags[2] == 'b') r = tags() assert(r.tags[2] == 'b') r = tags{tags = {'x'}} assert(r.tags[1] == 'x') collectgarbage() end"
    )?
    fresh : TestTags
    testing.expect_eq(t, fresh.tags.count, 2, "the default itself is untouched")
    return .Ok
}

/** What test_reenter needs: what the parameter should be, and whether it still was. */
TestReenter :: struct {
    expected : u8[300],
    same : bool,
}

/** An action that calls Lua back (collecting the parameter's string), then looks at its string parameter. */
test_reenter :: fn(call : ptr[mut ActionCall], params : ptr[TestAddParams]) -> ActionError? {
    match lua.lua_getglobal(call.L, "mutate") {
        case Ok => {}
        case Error(thrown) => return action_raised(thrown)
    }
    match lua.lua_pcall(call.L, 0, 0, 0) {
        case Ok => {}
        case Error(thrown) => return action_raised(thrown)
    }
    state :: cast[ptr[mut TestReenter]](call.app)
    state.same = params.label == string_of(&state.expected[0], state.expected.count)
    return null
}

/*
 * Regression (bug 3): an action's string parameter is its own copy: Lua called back from the action can't collect it.
 */
action_strings_outlive_reentry #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ProbingAllocator)
    defer runtime.free(counter)
    allocator := probing_allocator(counter)
    counter.poison = true
    state := runtime.new(TestReenter)
    defer runtime.free(state)
    for at in 0..<state.expected.count {
        state.expected[at] = 'z'
    }
    vm := require_ok(t, open_vm(VmOptions.{allocator = allocator, app = cast[rawptr](state)}), "a Vm opens")?
    defer close_vm(vm)
    L :: vm.L
    act :: testing.require_ok(t, new_action(&vm, "reenter", test_reenter), "binds")?
    push_test_action(t, L, act)?
    set_global(t, L, "reenter")?
    run_lua(
        t,
        L,
        "function mutate() T.label = nil collectgarbage() collectgarbage() end T = {x = 1, label = string.rep('z', 300)} reenter(T)"
    )?
    testing.expect(t, state.same, "the parameter's string survives Lua called from the action")
    return .Ok
}

/** An action's parameters and result, both holding a view. */
TestItems :: struct {
    items : int[],
}

/** An action passing its parameters' view through to its result. */
test_echo :: fn(call : ptr[mut ActionCall], params : ptr[TestItems], result : ptr[mut TestItems]) -> ActionError? {
    result.items = params.items
    return null
}

/* Regression (bug 1): a result holding a view of the parameters is pushed before the parameters go. */
action_results_use_params #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ProbingAllocator)
    defer runtime.free(counter)
    allocator := probing_allocator(counter)
    counter.poison = true
    vm := require_ok(t, open_vm(VmOptions.{allocator = allocator}), "a Vm opens")?
    defer close_vm(vm)
    L :: vm.L
    echo :: testing.require_ok(t, new_action_with_result(&vm, "echo", test_echo), "binds")?
    push_test_action(t, L, echo)?
    set_global(t, L, "echo")?
    run_lua(t, L, "local r = echo{items = {5, 6, 7}} assert(#r.items == 3 and r.items[1] == 5 and r.items[3] == 7)")?
    // Nested: an action's call into Lua calling the action again gets scratch after the outer call's
    run_lua(t, L, "for i = 1, 100 do local r = echo{items = {i, i + 1}} assert(r.items[2] == i + 1) end")?
    return .Ok
}

/** ui.ask's parameters. */
TestAskParams :: struct {
    path : string,
}

/** ui.ask as an action: a token for the running script, kept in the app, given back to await. */
test_ask :: fn(call : ptr[mut ActionCall], params : ptr[TestAskParams], result : ptr[mut Token]) -> ActionError? {
    match new_token_here(call.L) {
        case Ok(token) => {
            result^ = token
            if call.app != null {
                cast[ptr[mut TestApp]](call.app).asked = token
            }
            return null
        }
        case Error(thrown) => return action_raised(thrown)
    }
}

/** Put ui = {ask = the action} in the Vm's globals. */
register_ui_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_createtable(L, 0, 1)?
    push_action(L, cast[ptr[Action]](data)^)?
    lua.lua_setfield(L, -2, "ask")?
    return lua.lua_setglobal(L, "ui")
}

/*
 * Regression (bug 8): a Token converts as the token userdata, so a script awaits what an action gives:
 * await(ui.ask{...}).
 */
actions_give_tokens #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app := runtime.new(TestApp)
    defer runtime.free(app)
    vm #release := script_vm_with(VmOptions.{seed = 7, app = cast[rawptr](app)})
    ask := testing.require_ok(t, new_action_with_result(&vm, "ui.ask", test_ask), "binds")?
    require_done(t, protected(vm.L, register_ui_step, cast[rawptr](&ask)), "ui")?
    script := script_of(&vm, "local answer = await(ui.ask{path = 'confirm.kdl'}) return answer .. '!'", "asking")
    step #release := run_step(&vm, script, 1000)
    testing.require_eq(t, step_kind(&step), "awaiting", "it awaits the asked token")?
    token := step_token(&step)
    testing.expect(t, token.id == app.asked.id && token.script.index == script.index, "the token the action made")
    answer := string_value("yes")?
    testing.expect_eq(t, post_ok(&vm, token, answer), Posted.Delivered, "delivered")
    done #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, first_text(&done), "yes!", "await returned the value")
    // Outside a run, the action's raise passes on
    run_lua(t, vm.L, "local ok, e = pcall(ui.ask, {path = 'x'}) assert(not ok and e:find('no script is running'), e)")?
    require_done(t, close_script(&vm, script), "close")?
    return .Ok
}

/** register_action's run function: x + y into a TestAddResult, through untyped memory as a registry keeps it. */
test_untyped_add :: fn(call : ptr[mut ActionCall], params : rawptr, result : mut rawptr) -> ActionError? {
    given :: cast[ptr[TestAddParams]](params)
    total :: cast[ptr[mut TestAddResult]](result)
    total.total = given.x + given.y + cast[int](cast[uintptr](call.data))
    return null
}

/** A struct with defaults, never prepared. */
TestUnprepared :: struct {
    a : int = 5,
}

/* register_action takes types as values; a struct's defaults must be recorded first. */
actions_register_untyped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm := open_test_vm(t)?
    defer close_vm(vm)
    L :: vm.L
    testing.require_ok(t, prepare_type[TestAddParams](&vm), "params' defaults")?
    spec :: ActionSpec.{
        name = "untyped",
        params = TestAddParams,
        result = TestAddResult,
        run = test_untyped_add,
        data = cast[rawptr](cast[uintptr](100)),
    }
    act :: testing.require_ok(t, register_action(&vm, spec), "binds")?
    push_test_action(t, L, act)?
    set_global(t, L, "untyped")?
    run_lua(t, L, "assert(untyped{x = 1}.total == 103)")?
    unprepared :: ActionSpec.{name = "unprepared", params = TestUnprepared, run = test_untyped_add}
    expect_failure(t, register_action(&vm, unprepared), .NEEDS_DEFAULTS, "unprepared: the defaults of a struct")
    return .Ok
}
