package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import time from "std:time"
import lua from "vendor:lua"

/*
 * Tests of the sandbox (env.hsc): what an env holds, escape attempts, each failing as Lua's own rules and the
 * sandbox's say, envs kept apart, and views.
 */

/** Whether result is Ok; an error's Thrown is released (its message stays on the stack) and recorded as a failure. */
env_test_ok :: fn(
    t : ptr[mut testing.T],
    result : Result[void, lua.Thrown],
    what : string,
    location := #caller_location
) -> bool {
    r := result
    match compiler.take(&r) {
        case Ok => return true
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, what, location)
            return false
        }
    }
}

/** A test's body, given a Vm open_vm made with the default options. */
VmTestBody :: alias fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome

/** Runs body on a new Vm (the default libraries), then closes it. */
with_test_vm :: fn(t : ptr[mut testing.T], body : VmTestBody, location := #caller_location) -> testing.Outcome {
    opened := open_vm()
    match compiler.take(&opened) {
        case Ok(vm) => {
            held := vm
            outcome := body(t, &held)
            close_vm(held)
            return outcome
        }
        case Error(error) => {
            testing.fail(t, error.message, location)
            release_host_error(error)
            return .Ok
        }
    }
}

/**
 * Runs source as a text chunk named "=test" in the env at env_index (0: the Vm's globals), and checks what it gives:
 * its results, each through tostring and separated by single spaces, or "error: " and the message when it raises.
 * Leaves the stack as it was.
 */
expect_lua :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua.lua_State],
    env_index : i32,
    source #escaping : string,
    expected : string,
    location := #caller_location
) {
    top := lua.lua_gettop(L)
    match env_run_lua(L, env_index, source) {
        case Ok(got) => testing.expect_eq(t, got, expected, source, location)
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "running a chunk raised outside pcall", location)
        }
    }
    env_test_ok(t, lua.lua_settop(L, top), "cutting the stack back", location)
}

/**
 * Runs source as expect_lua does and gives what it gave, as a string on L's stack (valid until the stack is cut back).
 */
env_run_lua :: fn(
    L : ptr[mut lua.lua_State],
    env_index : i32,
    source #escaping : string
) -> Result[string, lua.Thrown] {
    env := if env_index != 0 { lua.lua_absindex(L, env_index) } else { 0 }
    base := lua.lua_gettop(L)
    status := lua.luaL_loadbufferx(L, source, source.count, "=test", "t")?
    if status == lua.LUA_OK {
        if env != 0 {
            lua.lua_pushvalue(L, env)
            lua.lua_setupvalue(L, -2, 1)
        }
        status = lua.lua_pcall(L, 0, lua.LUA_MULTRET, 0)?
    }
    if status != lua.LUA_OK {
        lua.lua_pushliteral(L, "error: ")?
        lua.lua_insert(L, -2)
        lua.luaL_tolstring(L, -1, null)?
        lua.lua_replace(L, -2)?
        lua.lua_concat(L, 2)?
        return .Ok(lua.lua_tolstring(L, -1, null)? or_else "")
    }
    n := lua.lua_gettop(L) - base
    lua.luaL_checkstack(L, 2 * n + 2, "the results as text")?
    for i in 1..=n {
        lua.luaL_tolstring(L, base + i, null)?
        if i < n {
            lua.lua_pushliteral(L, " ")?
        }
    }
    lua.lua_concat(L, if n == 0 { 0 } else { 2 * n - 1 })?
    return .Ok(lua.lua_tolstring(L, -1, null)? or_else "")
}

/** Sets field name of the table at to to the one at from holds. */
copy_field :: fn(L : ptr[mut lua.lua_State], from : i32, to : i32, name : string) -> Result[void, lua.Thrown] {
    target := lua.lua_absindex(L, to)
    lua.lua_getfield(L, from, name)?
    return lua.lua_setfield(L, target, name)
}

/** Pushes a new env of vm's with grants (make_env) on its main thread, checking it's made. */
push_test_env :: fn(
    t : ptr[mut testing.T],
    vm : ptr[mut Vm],
    grants : EnvGrants,
    location := #caller_location
) -> bool {
    made := make_env(vm, &grants)
    match compiler.take(&made) {
        case Ok(env) => {
            held := env
            push_ref(vm.L, &held)
            release_ref(held)
            return true
        }
        case Error(error) => {
            testing.fail(t, error.message, location)
            release_host_error(error)
            return false
        }
    }
}

/* An env holds what's granted and nothing else: no way to the globals, the registry, loaders or the OS. */
env_holds_only_what_is_granted #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_holds_only_what_is_granted_body)
}

/** env_holds_only_what_is_granted's body. */
env_holds_only_what_is_granted_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(t, push_test_env(t, vm, EnvGrants.{metatables = true}), "an env")?
    expect_lua(
        t,
        L,
        -1,
        "return _G == _ENV, load, loadstring, require, dofile, loadfile, io, os, debug",
        "true nil nil nil nil nil nil nil nil"
    )
    expect_lua(
        t,
        L,
        -1,
        "return collectgarbage, warn, package, string.dump, ('').dump, unpack",
        "nil nil nil nil nil nil"
    )
    expect_lua(
        t,
        L,
        -1,
        "return getmetatable(''), getmetatable('').__index",
        "error: test:1: attempt to index a boolean value"
    )
    expect_lua(t, L, -1, "return getmetatable('x'), ('x'):rep(3), ('%d'):format(7)", "false xxx 7")
    expect_lua(
        t,
        L,
        -1,
        "return type(print), type(await), type(coroutine.wrap), type(math.pi), utf8.char(72), table.concat({1, 2}, '-')",
        "function function function number H 1-2"
    )
    // the whole list of names, sorted
    expect_lua(
        t,
        L,
        -1,
        "local names = {} for k in pairs(_ENV) do names[#names + 1] = k end table.sort(names) return table.concat(names, ' ')",
        "_G _VERSION assert await coroutine error getmetatable ipairs math next pairs pcall print rawequal rawget rawlen rawset select setmetatable string table token tonumber tostring type utf8 xpcall"
    )
    expect_lua(
        t,
        L,
        -1,
        "local names = {} for k in pairs(string) do names[#names + 1] = k end table.sort(names) return table.concat(names, ' ')",
        "byte char find format gmatch gsub len lower match pack packsize rep reverse sub unpack upper"
    )
    return .Ok
}

/* Nothing granted: an empty env. Metatables off by default. */
env_grants_can_be_left_out #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_grants_can_be_left_out_body)
}

/** env_grants_can_be_left_out's body. */
env_grants_can_be_left_out_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(
        t,
        push_test_env(
            t,
            vm,
            EnvGrants.{
                base = false,
                print = false,
                string = false,
                table = false,
                math = false,
                utf8 = false,
                coroutine = false,
                await = false,
            }
        ),
        "an env"
    )?
    expect_lua(t, L, -1, "return next, print, string", "nil nil nil")
    testing.require(t, push_test_env(t, vm, EnvGrants.{}), "an env")?
    expect_lua(t, L, -1, "return getmetatable, setmetatable", "nil nil")
    return .Ok
}

/* The string metatable is hidden, Vm-wide from open_vm on, and string methods have no dump; string.dump stays. */
env_hides_the_string_metatable #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_hides_the_string_metatable_body)
}

/** env_hides_the_string_metatable's body. */
env_hides_the_string_metatable_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    expect_lua(
        t,
        L,
        0,
        "return ('').dump, getmetatable(''), type(string.dump), ('ab'):upper()",
        "nil false function AB"
    )
    testing.require(t, push_test_env(t, vm, EnvGrants.{}), "an env")?
    expect_lua(
        t,
        L,
        0,
        "return ('').dump, getmetatable(''), type(string.dump), ('ab'):upper()",
        "nil false function AB"
    )
    testing.require(t, push_test_env(t, vm, EnvGrants.{}), "a second env")?
    expect_lua(t, L, 0, "return ('').dump, getmetatable('')", "nil false")
    return .Ok
}

/* Envs are apart: globals, library copies and math's generator. */
envs_are_isolated #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, envs_are_isolated_body)
}

/** envs_are_isolated's body. */
envs_are_isolated_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(t, push_test_env(t, vm, EnvGrants.{}), "env 1")?
    testing.require(t, push_test_env(t, vm, EnvGrants.{}), "env 2")?
    expect_lua(t, L, -2, "x = 1 string.rep = nil table.insert = print coroutine.resume = nil math.pi = 3", "")
    expect_lua(
        t,
        L,
        -1,
        "return x, string.rep('a', 3), ('b'):rep(2), table.insert == print, type(coroutine.resume), math.pi > 3.14",
        "nil aaa bb false function true"
    )
    expect_lua(t, L, -2, "return x, string.rep, ('b'):rep(2)", "1 nil bb")
    expect_lua(t, L, 0, "return type(string.rep), x", "function nil")
    // each env's generator is its own: env 2 seeding and drawing doesn't move env 1's
    expect_lua(t, L, -2, "math.randomseed(42)", "")
    expect_lua(t, L, -1, "math.randomseed(42) B = math.random(1 << 30) math.random()", "")
    env_test_ok(t, copy_field(L, -1, -2, "B"), "env 2's number to env 1")
    expect_lua(t, L, -2, "return math.random(1 << 30) == B", "true")
    return .Ok
}

/** Sets field name of the env at env_index to the view of the Vm's global table named global. */
set_view :: fn(
    L : ptr[mut lua.lua_State],
    env_index : i32,
    name : string,
    global : string
) -> Result[void, lua.Thrown] {
    env := lua.lua_absindex(L, env_index)
    lua.lua_getglobal(L, global)?
    push_view(L, -1)?
    lua.lua_setfield(L, env, name)?
    return lua.lua_pop(L, 1)
}

/*
 * Upstream 8ce98dd536 (after 5.5.1), through the sandbox with the metatables grant: a to-be-closed value whose
 * metatable loses its __close before the close is an error ("attempt to call a nil value"), where 5.5.1 copied the
 * absent key's LUA_VEMPTY onto the stack (an assertion's abort, or a corrupt value without asserts): in a function, and
 * in a coroutine closed by coroutine.close, suspended or ended by an error.
 */
closing_a_value_that_lost_its_close_method #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, closing_a_value_that_lost_its_close_method_body)
}

/** closing_a_value_that_lost_its_close_method's body. */
closing_a_value_that_lost_its_close_method_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(t, push_test_env(t, vm, EnvGrants.{metatables = true}), "an env")?
    expect_lua(
        t,
        L,
        -1,
        "local function foo () local x <close> = setmetatable({}, {__close = 0}) setmetatable(x, {}) end return pcall(foo)",
        "false test:1: attempt to call a nil value (metamethod 'close')"
    )
    expect_lua(
        t,
        L,
        -1,
        "local co = coroutine.create(function () local x <close> = setmetatable({}, {__close = 0}) setmetatable(x, {}) coroutine.yield() end) coroutine.resume(co) return coroutine.close(co)",
        "false attempt to call a nil value"
    )
    expect_lua(
        t,
        L,
        -1,
        "local co = coroutine.create(function () local x <close> = setmetatable({}, {__close = 0}) setmetatable(x, {}) error('boom') end) local a, b = coroutine.resume(co) return a, b, coroutine.close(co)",
        "false test:1: boom false attempt to call a nil value"
    )
    return .Ok
}

/* A view reads through to its table, deeply, and nothing changes it: not assignment, rawset or a library. */
views_are_read_only #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, views_are_read_only_body)
}

/** views_are_read_only's body. */
views_are_read_only_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    expect_lua(t, L, 0, "T = {a = 1, sub = {b = 2}, list = {10, 20, 30}, [{}] = 'table key'}", "")
    testing.require(t, push_test_env(t, vm, EnvGrants.{metatables = true}), "an env")?
    testing.require(t, env_test_ok(t, set_view(L, -1, "v", "T"), "a view"), "a view")?
    expect_lua(
        t,
        L,
        -1,
        "return v.a, v.sub.b, #v.list, v.list[2], v.missing, type(v), tostring(v):sub(1, 13)",
        "1 2 3 20 nil userdata lua_host.View"
    )
    expect_lua(t, L, -1, "return v.sub == v.sub, v.sub ~= v.list, rawequal(v.list, v.list)", "true true true")
    expect_lua(t, L, -1, "v.a = 2", "error: test:1: attempt to change a read-only view (field 'a')")
    expect_lua(t, L, -1, "v.sub.b = 3", "error: test:1: attempt to change a read-only view (field 'b')")
    expect_lua(t, L, -1, "v[1] = 3", "error: test:1: attempt to change a read-only view")
    expect_lua(
        t,
        L,
        -1,
        "rawset(v, 'a', 2)",
        "error: test:1: bad argument #1 to 'rawset' (table expected, got lua_host.View)"
    )
    expect_lua(
        t,
        L,
        -1,
        "return rawget(v, 'a')",
        "error: test:1: bad argument #1 to 'rawget' (table expected, got lua_host.View)"
    )
    expect_lua(
        t,
        L,
        -1,
        "return next(v)",
        "error: test:1: bad argument #1 to 'next' (table expected, got lua_host.View)"
    )
    expect_lua(t, L, -1, "return getmetatable(v), getmetatable(v.sub)", "false false")
    expect_lua(
        t,
        L,
        -1,
        "setmetatable(v, {})",
        "error: test:1: bad argument #1 to 'setmetatable' (table expected, got lua_host.View)"
    )
    expect_lua(t, L, -1, "table.insert(v.list, 40)", "error: attempt to change a read-only view")
    expect_lua(t, L, -1, "return table.concat(v.list, ','), table.unpack(v.list)", "10,20,30 10 20 30")
    expect_lua(t, L, -1, "local n = 0 for i, x in ipairs(v.list) do n = n + x end return n", "60")
    // pairs walks it, tables (keys too) as views, and a key it gave reads back
    expect_lua(
        t,
        L,
        -1,
        "local n, views = 0, 0 for k, x in pairs(v) do n = n + 1 if type(x) == 'userdata' then views = views + 1 end if type(k) == 'userdata' then assert(v[k] == 'table key') end end return n, views",
        "4 2"
    )
    expect_lua(
        t,
        L,
        -1,
        "for k, x in pairs(v) do if type(k) == 'userdata' then k.x = 1 end end",
        "error: test:1: attempt to change a read-only view (field 'x')"
    )
    // the host's changes show through; the table itself is untouched
    expect_lua(t, L, 0, "T.a = 5 T.sub.b = 6", "")
    expect_lua(t, L, -1, "return v.a, v.sub.b", "5 6")
    expect_lua(t, L, 0, "return T.list[4], T.x, rawlen(T.list)", "nil nil 3")
    return .Ok
}

/* setmetatable in a sandbox refuses __gc (a finalizer runs outside every budget); the rest is base's. */
sandbox_setmetatable_refuses_finalizers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, sandbox_setmetatable_refuses_finalizers_body)
}

/** sandbox_setmetatable_refuses_finalizers's body. */
sandbox_setmetatable_refuses_finalizers_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(t, push_test_env(t, vm, EnvGrants.{metatables = true}), "an env")?
    expect_lua(
        t,
        L,
        -1,
        "setmetatable({}, {__gc = function() while true do end end})",
        "error: test:1: bad argument #2 to 'setmetatable' (a metatable with __gc isn't allowed in a sandbox)"
    )
    expect_lua(
        t,
        L,
        -1,
        "setmetatable({}, {__gc = false})",
        "error: test:1: bad argument #2 to 'setmetatable' (a metatable with __gc isn't allowed in a sandbox)"
    )
    expect_lua(t, L, -1, "local t = setmetatable({}, {__index = {x = 1}}) return t.x", "1")
    expect_lua(
        t,
        L,
        -1,
        "local t = setmetatable({}, {__metatable = 'locked'}) return getmetatable(t), pcall(setmetatable, t, {})",
        "locked false cannot change a protected metatable"
    )
    expect_lua(
        t,
        L,
        -1,
        "return setmetatable({}, nil) ~= nil, pcall(setmetatable, {}, 1)",
        "true false bad argument #2 to '?' (nil or table expected, got number)"
    )
    // a __gc added after setmetatable never runs, as in C Lua
    expect_lua(t, L, -1, "ran = false local mt = {} setmetatable({}, mt) mt.__gc = function() ran = true end", "")
    env_test_ok(t, collect_fully(L), "two full collections")
    expect_lua(t, L, -1, "return ran", "false")
    return .Ok
}

/* Text only: a binary chunk can't be loaded into an env, and nothing in one can load anything. */
env_loads_text_only #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_loads_text_only_body)
}

/** env_loads_text_only's body. */
env_loads_text_only_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    // the dump, as a Lua string on the main thread's stack, read as the chunk to load
    testing.require(t, env_test_ok(t, dump_step(L), "a dump"), "a dump")?
    chunk := lua_string_at(L, -1)
    loaded := load_text(vm, chunk, "dumped", &env)
    match compiler.take(&loaded) {
        case Ok(function) => {
            release_ref(function)
            testing.fail(t, "a binary chunk loaded as text")
        }
        case Error(error) => {
            testing.expect_eq(t, error.kind, HostErrorKind.Syntax, "the kind")
            testing.expect_eq(t, error.message, "attempt to load a binary chunk (mode is 't')", "the message")
            release_host_error(error)
        }
    }
    restore_top(L, 0)
    return .Ok
}

/** Pushes string.dump of a small function on L, through the Vm's own string table. */
dump_step :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    status := lua.luaL_loadbufferx(L, "return 1", 8, "=dumped", "t")?
    if status != lua.LUA_OK {
        lua.lua_error(L)?
        return .Ok
    }
    lua.lua_getglobal(L, "string")?
    lua.lua_getfield(L, -1, "dump")?
    lua.lua_pushvalue(L, -3)
    lua.lua_call(L, 1, 1)?
    lua.lua_replace(L, -3)?
    return lua.lua_pop(L, 1)
}

/** make_env's env; on a failure, recorded, a Ref to nil (nil_ref), so the test goes on and fails where it's used. */
test_env :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm], grants : EnvGrants, location := #caller_location) -> Ref {
    made := make_env(vm, &grants)
    match compiler.take(&made) {
        case Ok(env) => {
            held := env
            return compiler.take(&held)
        }
        case Error(error) => {
            testing.fail(t, error.message, location)
            release_host_error(error)
            return nil_ref(vm)
        }
    }
}

/** A host function for the namespace tests: its upvalue 1 (an integer) plus its argument 1. */
add_to_upvalue :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    n := lua.luaL_checkinteger(L, 1)?
    lua.lua_pushinteger(L, lua.lua_tointeger(L, lua.lua_upvalueindex(1)) + n)
    return .Ok(1)
}

/** A host function for the namespace tests: its two upvalues, as given. */
give_upvalues :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.lua_pushvalue(L, lua.lua_upvalueindex(1))
    lua.lua_pushvalue(L, lua.lua_upvalueindex(2))
    return .Ok(2)
}

/* The host's names: namespaces of host closures, views and values, each a global of the env. */
env_holds_host_names #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_holds_host_names_body)
}

/** env_holds_host_names's body. */
env_holds_host_names_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    table := test_ref(t, vm, "return {a = 1, sub = {b = 2}}")
    defer release_ref(table)
    raw := ref_value(t, &table)
    defer release_value(raw)
    ten := Value.Int(10)
    words := string_value("words") or_else Value.Nil
    defer release_value(words)
    pi := Value.Float(3.5)
    functions := HostFunction.[
        .{name = "add", function = add_to_upvalue, upvalues = Value.[ten]},
        .{name = "both", function = give_upvalues, upvalues = Value.[pi, .Bool(true)]}
    ]
    namespaces := Namespace.[.{name = "graph", functions = functions}]
    views := EnvView.[.{name = "model", table = &table}]
    values := EnvValue.[.{name = "label", value = &words}, .{name = "raw", value = &raw}]
    env := test_env(t, vm, EnvGrants.{namespaces = namespaces, views = views, values = values})
    defer release_ref(env)
    push_ref(L, &env)
    expect_lua(t, L, -1, "return graph.add(5), label, model.sub.b, graph.both()", "15 words 2 3.5 true")
    expect_lua(t, L, -1, "model.a = 2", "error: test:1: attempt to change a read-only view (field 'a')")
    expect_lua(t, L, -1, "raw.a = 3 return raw.a, model.a", "3 3")
    expect_lua(t, L, -1, "graph.add = nil return graph.add", "nil")
    restore_top(L, 0)
    // a second env's namespace is its own table
    env2 := test_env(t, vm, EnvGrants.{namespaces = namespaces})
    defer release_ref(env2)
    push_ref(L, &env2)
    expect_lua(t, L, -1, "return graph.add(1)", "11")
    restore_top(L, 0)
    // a view of something that isn't a table fails make_env
    number := test_ref(t, vm, "return 1")
    defer release_ref(number)
    bad_views := EnvView.[.{name = "n", table = &number}]
    bad_grants := EnvGrants.{views = bad_views}
    made := make_env(vm, &bad_grants)
    match compiler.take(&made) {
        case Ok(bad) => {
            release_ref(bad)
            testing.fail(t, "a view of a number")
        }
        case Error(error) => {
            testing.expect_eq(t, error.message, "view 'n' isn't of a table", "the message")
            release_host_error(error)
        }
    }
    viewed := make_view(vm, &number)
    match compiler.take(&viewed) {
        case Ok(bad) => {
            release_ref(bad)
            testing.fail(t, "make_view of a number")
        }
        case Error(error) => {
            testing.expect_eq(t, error.message, "a view is of a table, not a number", "the message")
            release_host_error(error)
        }
    }
    return .Ok
}
/* The sandbox's coroutine functions behave as lcorolib's. */
sandbox_coroutines_work #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, sandbox_coroutines_work_body)
}

/** sandbox_coroutines_work's body. */
sandbox_coroutines_work_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(t, push_test_env(t, vm, EnvGrants.{metatables = true}), "an env")?
    expect_lua(
        t,
        L,
        -1,
        "local co = coroutine.create(function(a) local b = coroutine.yield(a + 1) return b * 2 end) local _, x = coroutine.resume(co, 1) local _, y = coroutine.resume(co, 10) return x, y, coroutine.status(co), coroutine.resume(co)",
        "2 20 dead false cannot resume dead coroutine"
    )
    expect_lua(
        t,
        L,
        -1,
        "local w = coroutine.wrap(function(a) coroutine.yield(a) return a + 1 end) return w(5), w(), pcall(w)",
        "5 6 false cannot resume dead coroutine"
    )
    expect_lua(t, L, -1, "local w = coroutine.wrap(function() error('boom') end) return pcall(w)", "false test:1: boom")
    expect_lua(
        t,
        L,
        -1,
        "local w = coroutine.wrap(function() error({}) end) local ok, e = pcall(w) return ok, type(e)",
        "false table"
    )
    expect_lua(
        t,
        L,
        -1,
        "return coroutine.resume(coroutine.running())",
        "false cannot resume a thread the sandbox didn't make"
    )
    expect_lua(
        t,
        L,
        -1,
        "return coroutine.resume(1)",
        "error: test:1: bad argument #1 to 'resume' (thread expected, got number)"
    )
    // close: to-be-closed variables run; a dead coroutine's error comes back
    expect_lua(
        t,
        L,
        -1,
        "local log = '' local co = coroutine.create(function() local x <close> = setmetatable({}, {__close = function() log = log .. 'closed' end}) coroutine.yield() end) coroutine.resume(co) return coroutine.close(co), log, coroutine.status(co)",
        "true closed dead"
    )
    expect_lua(
        t,
        L,
        -1,
        "local co = coroutine.create(function() error('x') end) coroutine.resume(co) return coroutine.close(co)",
        "false test:1: x"
    )
    expect_lua(
        t,
        L,
        -1,
        "local co co = coroutine.create(function() return coroutine.close(coroutine.running()) end) return coroutine.resume(co)",
        "true"
    )
    expect_lua(
        t,
        L,
        -1,
        "local co co = coroutine.create(function() coroutine.resume(coroutine.create(function() coroutine.close(co) end)) end) return coroutine.resume(co)",
        "true"
    )
    return .Ok
}

/** Two full collections, so what a first one finalizes is freed by the second. */
collect_fully :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    lua.lua_gc(L, lua.LUA_GCCOLLECT)?
    lua.lua_gc(L, lua.LUA_GCCOLLECT)?
    return .Ok
}

/** The bytes the state holds, from the collector's count (lua_gc's LUA_GCCOUNT in KiB and LUA_GCCOUNTB's rest). */
state_bytes :: fn(L : ptr[mut lua.lua_State]) -> Result[i64, lua.Thrown] {
    kib := lua.lua_gc(L, lua.LUA_GCCOUNT)?
    rest := lua.lua_gc(L, lua.LUA_GCCOUNTB)?
    return .Ok(cast[i64](kib) * 1024 + cast[i64](rest))
}

/** Makes count envs with grants into a new table on top, measuring them; the result is the bytes each held. */
make_many_envs :: fn(L : ptr[mut lua.lua_State], count : i32, grants : ptr[EnvGrants]) -> Result[i64, lua.Thrown] {
    collect_fully(L)?
    lua.lua_createtable(L, count, 0)?
    before := state_bytes(L)?
    for i in 1..=count {
        push_env(L, grants)?
        lua.lua_rawseti(L, -2, cast[i64](i))?
    }
    collect_fully(L)?
    after := state_bytes(L)?
    return .Ok((after - before) / cast[i64](count))
}

/* The cost of making an env: its time and the bytes it holds, with every library and with none. */
env_cost #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_cost_body)
}

/** env_cost's body. */
env_cost_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    count : i32 = 1000
    all := EnvGrants.{metatables = true}
    push_test_env(t, vm, all) // the first one secures the string metatable and makes the views'
    start := time.monotonic()
    match make_many_envs(L, count, &all) {
        case Ok(bytes) => {
            elapsed := time.since(start)
            nanos := elapsed.seconds * 1000000000 + cast[i64](elapsed.nanos)
            runtime.log_info("make_env with everything: % ns and % bytes each", nanos / cast[i64](count), bytes)
            testing.expect_lt(t, bytes, 8192, "an env with everything stays under 8 KiB")
        }
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "making envs")
        }
    }
    none := EnvGrants.{
        base = false,
        print = false,
        string = false,
        table = false,
        math = false,
        utf8 = false,
        coroutine = false,
        await = false,
    }
    match make_many_envs(L, count, &none) {
        case Ok(bytes) => runtime.log_info("an empty env: % bytes each", bytes)
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "making empty envs")
        }
    }
    return .Ok
}

/** A Ref to nil, counted as live as any Ref (release_ref uncounts it): a failed helper's stand-in. */
nil_ref :: fn(vm : ptr[mut Vm]) -> Ref {
    vm.host.live_refs += 1
    return Ref.{host = vm.host, id = lua.LUA_REFNIL}
}

/** Loads source in L's globals and calls it for 1 result, left on top. */
eval_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    source := cast[ptr[string]](data)^
    if lua.luaL_loadbufferx(L, source, source.count, "=setup", "t")? != lua.LUA_OK {
        lua.lua_error(L)?
        return .Ok
    }
    return lua.lua_call(L, 0, 1)
}

/** The result of running source in vm's globals, pinned; on a failure, recorded, nil_ref's stand-in. */
test_ref :: fn(
    t : ptr[mut testing.T],
    vm : ptr[mut Vm],
    source #escaping : string,
    location := #caller_location
) -> Ref {
    L := vm.L
    base := lua.lua_gettop(L)
    text := source
    ran := protected(L, eval_step, cast[rawptr](&text))
    match compiler.take(&ran) {
        case Ok => {}
        case Error(error) => {
            testing.fail(t, error.message, location)
            release_host_error(error)
            return nil_ref(vm)
        }
    }
    made := new_ref(L, -1)
    restore_top(L, base)
    match compiler.take(&made) {
        case Ok(ref) => {
            held := ref
            return compiler.take(&held)
        }
        case Error(error) => {
            testing.fail(t, error.message, location)
            release_host_error(error)
            return nil_ref(vm)
        }
    }
}

/** A Value holding a second Ref to ref's value; nil with the failure recorded. */
ref_value :: fn(t : ptr[mut testing.T], ref : ptr[Ref], location := #caller_location) -> Value {
    copied := copy_ref(ref)
    match compiler.take(&copied) {
        case Ok(copy) => {
            held := copy
            value : Value = .Ref(compiler.take(&held))
            return compiler.take(&value) // Hemera: a union literal returned isn't a move (as Result literals, hemera_issues)
        }
        case Error(error) => {
            testing.fail(t, error.message, location)
            release_host_error(error)
            return .Nil
        }
    }
}

/** What env_capture_info keeps: the messages logged at info, each followed by '|'. */
EnvLogCapture :: struct {
    bytes : u8[1024],
    count : usize,
}

/** A LogFunction that drops the message. */
env_drop_log : runtime.LogFunction : fn(format_string : string, params : any..., location := #caller_location) {}

/** A LogFunction keeping each message, formatted, in the EnvLogCapture at context.logger.data. */
env_capture_info : runtime.LogFunction : fn(format_string : string, params : any..., location := #caller_location) {
    capture := cast[ptr[mut EnvLogCapture]](context.logger.data)
    line : u8[512]
    text := text_buffer.make(line[..])
    text_buffer.append_format(&text, format_string, params)
    text_buffer.append(&text, "|")
    for b in string_bytes(text_buffer.as_string(&text)) {
        if capture.count < capture.bytes.count {
            capture.bytes[capture.count] = b
            capture.count += 1
        }
    }
}

/* print goes to context.logger as one info message per call, its arguments through tostring and tab-separated. */
sandbox_print_logs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, sandbox_print_logs_body)
}

/** sandbox_print_logs's body. */
sandbox_print_logs_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(t, push_test_env(t, vm, EnvGrants.{}), "an env")?
    capture := runtime.new(EnvLogCapture)
    defer runtime.free(capture)
    capture.count = 0
    logger := runtime.new(runtime.Logger)
    defer runtime.free(logger)
    logger^ = runtime.Logger.{
        data = cast[rawptr](capture),
        trace = env_drop_log,
        debug = env_drop_log,
        info = env_capture_info,
        warn = env_drop_log,
        error = env_drop_log,
        fatal = env_drop_log,
        name = "capture",
    }
    push_context capturing (logger = logger) {
        expect_lua(
            t,
            L,
            -1,
            "print('a', 1, 2.5, nil, true) print() print(setmetatable and 1 or 'x', ('%d'):format(3))",
            ""
        )
    }
    got := if capture.count == 0 { "" } else { string_of(&capture.bytes[0], capture.count) }
    testing.expect_eq(t, got, "a\t1\t2.5\tnil\ttrue||x\t3|", "the messages")
    return .Ok
}

/* What's granted must be in the Vm: a library it didn't open can't be granted, and the rest can. */
env_needs_the_libraries_granted #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    options := VmOptions.{libraries = DEFAULT_LIBRARIES & ~lua.LUA_MATHLIBK}
    opened := open_vm(options)
    match compiler.take(&opened) {
        case Ok(vm) => {
            held := vm
            grants := EnvGrants.{}
            made := make_env(&held, &grants)
            match compiler.take(&made) {
                case Ok(env) => {
                    release_ref(env)
                    testing.fail(t, "math granted from a Vm without it")
                }
                case Error(error) => {
                    testing.expect_eq(t, error.kind, HostErrorKind.Runtime, "the kind")
                    testing.expect_eq(t, error.message, "the Vm has no math library to grant", "the message")
                    release_host_error(error)
                }
            }
            testing.expect_eq(t, lua.lua_gettop(held.L), 0, "nothing left on the stack")
            without := EnvGrants.{math = false}
            testing.expect(t, push_test_env(t, &held, without), "an env without math")
            close_vm(held)
        }
        case Error(error) => {
            testing.fail(t, error.message)
            release_host_error(error)
        }
    }
    return .Ok
}

/** A count hook that raises "hooked": shows which threads have the hook. */
raising_hook :: fn(L : ptr[mut lua.lua_State], ar : ptr[mut lua.lua_Debug]) -> Result[void, lua.Thrown] {
    lua.luaL_error(L, "hooked")?
    return .Ok
}

/*
 * A coroutine made before its resumer had a hook gets the resumer's when the sandbox resumes it, so an endless loop in
 * it is stopped as the resumer's would be (here by a hook that raises; a script's budget hook yields).
 */
sandbox_resume_gives_the_hook #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, sandbox_resume_gives_the_hook_body)
}

/** sandbox_resume_gives_the_hook's body. */
sandbox_resume_gives_the_hook_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    testing.require(t, push_test_env(t, vm, EnvGrants.{}), "an env")?
    expect_lua(
        t,
        L,
        -1,
        "co = coroutine.create(function() while true do end end) w = coroutine.wrap(function() while true do end end)",
        ""
    )
    lua.lua_sethook(L, raising_hook, lua.LUA_MASKCOUNT, 1000)
    expect_lua(t, L, -1, "return coroutine.resume(co)", "false hooked")
    expect_lua(t, L, -1, "return pcall(w)", "false hooked")
    lua.lua_sethook(L, null, 0, 0)
    return .Ok
}

/** A handle type for the sandbox's tests. */
EnvTestHandle :: struct {
    index : u32,
    generation : u32,
}

/* Actions in a namespace run as push_action's closures, and a host type's handle can't be changed or unwrapped. */
env_actions_and_handles #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_actions_and_handles_body)
}

/** env_actions_and_handles's body. */
env_actions_and_handles_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    L := vm.L
    no_methods : lua.luaL_Reg[]
    testing.require_ok(t, register_handle_type(vm, EnvTestHandle, no_methods, null), "the handle type")?
    add := testing.require_ok(t, new_action_with_result(vm, "graph.add", test_add), "the action")?
    actions := NamespaceAction.[.{name = "add", action = add}]
    namespaces := Namespace.[.{name = "graph", actions = actions}]
    testing.require(t, push_test_env(t, vm, EnvGrants.{metatables = true, namespaces = namespaces}), "an env")?
    require_done(t, push_test(L, EnvTestHandle.{index = 3, generation = 1}), "a handle")?
    env_test_ok(t, lua.lua_setfield(L, -2, "h"), "the handle in the env")
    expect_lua(t, L, -1, "local r = graph.add{x = 1, label = 'hi'} return r.total, r.text", "3 hi")
    expect_lua(
        t,
        L,
        -1,
        "return pcall(graph.add, {x = 1, label = 'a', why = 1})",
        "false bad argument #1 to 'graph.add' (TestAddParams: unknown field \"why\"; TestAddParams's fields: x, y, label)"
    )
    expect_lua(t, L, -1, "return getmetatable(h), type(h)", "false userdata")
    expect_lua(
        t,
        L,
        -1,
        "return pcall(setmetatable, h, {})",
        "false bad argument #1 to '?' (table expected, got EnvTestHandle)"
    )
    expect_lua(
        t,
        L,
        -1,
        "return pcall(rawset, h, 'x', 1)",
        "false bad argument #1 to 'rawset' (table expected, got EnvTestHandle)"
    )
    expect_lua(t, L, -1, "h.x = 1", "error: test:1: attempt to index a EnvTestHandle value (global 'h')")
    return .Ok
}

/**
 * source loaded as a text chunk named name into env (null: the Vm's globals, a trusted script), a script of it; the
 * test program stops if it can't be made.
 */
env_script :: fn(vm : ptr[mut Vm], env : ptr[Ref]?, source : string, name : string) -> ScriptId {
    loaded := load_text(vm, source, name, env)
    match compiler.take(&loaded) {
        case Ok(function) => {
            held := function
            made := new_script(vm, &held)
            release_ref(held)
            match compiler.take(&made) {
                case Ok(id) => return id
                case Error(error) => stop_on(error)
            }
        }
        case Error(error) => stop_on(error)
    }
}

/** Appends value to text as a script test reads it: nil, true, 3, 2.5, the string's text, or "ref". */
append_value :: fn(text : ptr[mut text_buffer.TextBuffer], value : ptr[Value]) {
    match value^ {
        case Nil => text_buffer.append(text, "nil")
        case Bool(b) => text_buffer.append(text, if b { "true" } else { "false" })
        case Int(i) => text_buffer.append_format(text, "%", i)
        case Float(f) => text_buffer.append_format(text, "%", f)
        case String(copy) => text_buffer.append(text, copy.text)
        case Ref(_) => text_buffer.append(text, "ref")
    }
}

/**
 * What a run came to, as text, into text: "budget", "awaiting", "tag NAME", "yielded V...", "finished V..." (values
 * space-separated, as append_value writes them), "failed MESSAGE", or "error MESSAGE" for run's own error; releases
 * it.
 */
step_text :: fn(text : ptr[mut text_buffer.TextBuffer], result #escaping : Result[Step, HostError]) {
    held := result
    match compiler.take(&held) {
        case Ok(step) => {
            kept := step
            match kept {
                case Awaiting(_) => text_buffer.append(text, "awaiting")
                case AwaitingTag(name) => text_buffer.append_format(text, "tag %", name.text)
                case OutOfBudget => text_buffer.append(text, "budget")
                case Yielded(values) => {
                    text_buffer.append(text, "yielded")
                    for &value in values {
                        text_buffer.append(text, " ")
                        append_value(text, value)
                    }
                }
                case Finished(values) => {
                    text_buffer.append(text, "finished")
                    for &value in values {
                        text_buffer.append(text, " ")
                        append_value(text, value)
                    }
                }
                case Failed(failure) => text_buffer.append_format(text, "failed %", failure.message)
            }
            release_step(compiler.take(&kept))
        }
        case Error(error) => {
            text_buffer.append_format(text, "error %", error.message)
            release_host_error(error)
        }
    }
}

/** Checks what a run came to, as step_text writes it; releases it. */
expect_step :: fn(
    t : ptr[mut testing.T],
    result #escaping : Result[Step, HostError],
    expected : string,
    location := #caller_location
) {
    bytes : u8[512]
    text := text_buffer.make(bytes[..])
    step_text(&text, result)
    testing.expect_eq(t, text_buffer.as_string(&text), expected, "the step", location)
}

/** Closes the script id names, recording a failure to close. */
env_close_script :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm], id : ScriptId, location := #caller_location) {
    closed := close_script(vm, id)
    match compiler.take(&closed) {
        case Ok => {}
        case Error(error) => {
            testing.fail(t, error.message, location)
            release_host_error(error)
        }
    }
}

/** Closes the script id names, dropping an error closing gives (a __close's). */
close_failed_script :: fn(vm : ptr[mut Vm], id : ScriptId) {
    closed := close_script(vm, id)
    match compiler.take(&closed) {
        case Ok => {}
        case Error(error) => release_host_error(error)
    }
}

/*
 * A coroutine doesn't get a script out of its budget: an endless loop or a long library call in one is stopped (it
 * can't yield to the host from there, so it runs on the reserve, and then "budget exceeded" is raised, which nothing
 * catches, the sandbox's resume included), and a loop resuming one is stopped where the script itself can yield.
 */
coroutines_keep_the_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, coroutines_keep_the_budget_body)
}

/** coroutines_keep_the_budget's body. */
coroutines_keep_the_budget_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    budget : i64? = 10000
    // wrap puts its caller's position before a string error, as lcorolib's auxwrap: hence two in the first
    wrapped := env_script(vm, &env, "local w = coroutine.wrap(function() while true do end end) w()", "wrapped")
    expect_step(t, run(vm, wrapped, budget), "failed wrapped:1: wrapped:1: budget exceeded")
    close_failed_script(vm, wrapped)
    created := env_script(
        vm,
        &env,
        "local co = coroutine.create(function() while true do end end) return coroutine.resume(co)",
        "created"
    )
    expect_step(t, run(vm, created, budget), "failed created:1: budget exceeded")
    close_failed_script(vm, created)
    library := env_script(
        vm,
        &env,
        // 100 copies of 1000 bytes: string.rep charges each copy (LIBCOPY_STEPS), so 100000 of one byte would spend it
        "coroutine.wrap(function() return string.find(string.rep(('a'):rep(1000), 100), '.-.-b') end)()",
        "library"
    )
    expect_step(t, run(vm, library, budget), "failed library:1: budget exceeded")
    close_failed_script(vm, library)
    // the script itself resuming a coroutine forever: stopped where it can yield, and goes on
    looping := env_script(
        vm,
        &env,
        "local co = coroutine.wrap(function() while true do coroutine.yield() end end) while true do co() end",
        "looping"
    )
    expect_step(t, run(vm, looping, budget), "budget")
    expect_step(t, run(vm, looping, budget), "budget")
    env_close_script(t, vm, looping)
    return .Ok
}

/* A script can't resume or close a script's thread, another's or its own, which coroutine.running gives it. */
scripts_are_the_hosts_to_run #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, scripts_are_the_hosts_to_run_body)
}

/** scripts_are_the_hosts_to_run's body. */
scripts_are_the_hosts_to_run_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    budget : i64? = 100000
    waiting := env_script(vm, &env, "other = coroutine.running() return await('go')", "waiting")
    expect_step(t, run(vm, waiting, budget), "tag go")
    meddling := env_script(
        vm,
        &env,
        "local a, b = coroutine.resume(other, 'early') local c, d = pcall(coroutine.close, other) local e, f = pcall(coroutine.close) return a, b, c, d, e, f, coroutine.status(other)",
        "meddling"
    )
    expect_step(
        t,
        run(vm, meddling, budget),
        "finished false cannot resume a thread the sandbox didn't make false cannot close a thread the sandbox didn't make false cannot close a thread the sandbox didn't make suspended"
    )
    go #release := Value.Int(5)
    match post_tag(vm, "go", &go) {
        case Ok(_) => {}
        case Error(error) => {
            testing.fail(t, error.message)
            release_host_error(error)
        }
    }
    expect_step(t, run(vm, waiting, budget), "finished 5")
    env_close_script(t, vm, meddling)
    env_close_script(t, vm, waiting)
    return .Ok
}

/*
 * A coroutine coroutine.wrap makes is the sandbox's, as coroutine.create's are: the thread coroutine.running gives
 * inside it can be resumed and closed by the sandbox (the review's sandbox finding: wrap didn't register its thread).
 */
sandbox_wrap_registers_its_coroutine #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, sandbox_wrap_registers_its_coroutine_body)
}

/** sandbox_wrap_registers_its_coroutine's body. */
sandbox_wrap_registers_its_coroutine_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    script := env_script(
        vm,
        &env,
        "local w = coroutine.wrap(function() inner = coroutine.running() coroutine.yield(1) return 2 end) w() local ok, v = coroutine.resume(inner) return ok, v, coroutine.close(inner)",
        "wrapped"
    )
    expect_step(t, run(vm, script, 100000), "finished true 2 true")
    env_close_script(t, vm, script)
    return .Ok
}

/* await and token in an env: a token the script makes, posted by the host, and a token posted before it's awaited. */
env_awaits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, env_awaits_body)
}

/** env_awaits's body. */
env_awaits_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    script := env_script(vm, &env, "local t = token() local v = await(t) return v + 1", "awaits")
    result := run(vm, script, 100000)
    token : Token? = null
    match compiler.take(&result) {
        case Ok(step) => {
            kept := step
            match kept {
                case Awaiting(awaited) => token = awaited
                case _ => testing.fail(t, "the script should await its token")
            }
            release_step(compiler.take(&kept))
        }
        case Error(error) => {
            testing.fail(t, error.message)
            release_host_error(error)
        }
    }
    awaited := testing.require_some(t, token, "a token")?
    value #release := Value.Int(41)
    match post(vm, awaited, &value) {
        case Ok(posted) => testing.expect_eq(t, posted, Posted.Delivered, "delivered")
        case Error(error) => {
            testing.fail(t, error.message)
            release_host_error(error)
        }
    }
    expect_step(t, run(vm, script, 100000), "finished 42")
    env_close_script(t, vm, script)
    return .Ok
}

/*
 * The budget's regressions (L6 review: sandbox P1-P5, scripts P1-P3, P10, P12). Each script stops itself after a fixed
 * amount of work, far more than its budget buys, so that it ends even if the budget doesn't hold; the test checks it
 * didn't get that far.
 */

/** Milliseconds since start. */
budget_test_ms :: fn(start : runtime.MonotonicTime) -> i64 {
    elapsed := time.since(start)
    return elapsed.seconds * 1000 + cast[i64](elapsed.nanos) / 1000000
}

/** The integer the trusted chunk source returns, run with no budget; -1 when it isn't one. */
global_integer_of :: fn(vm : ptr[mut Vm], source : string) -> i64 {
    id := env_script(vm, null, source, "read")
    value : i64 = -1
    result := run(vm, id, null)
    match compiler.take(&result) {
        case Ok(step) => {
            kept := step
            match kept {
                case Finished(values) => {
                    if values.count > 0 {
                        match values[0] {
                            case Int(i) => value = i
                            case _ => {}
                        }
                    }
                }
                case _ => {}
            }
            release_step(compiler.take(&kept))
        }
        case Error(error) => release_host_error(error)
    }
    close_failed_script(vm, id)
    return value
}

/*
 * Sandbox P1, scripts P2: a pcall where the script can't yield (in its own coroutine, in a table.sort comparator)
 * caught "budget exceeded" every time the hook raised it, and the loop around it went on for ever (here 20000 times,
 * 20M instructions and more, under a budget of 10000). Now the budget is exhausted at budget plus reserve, and nothing
 * catches the error.
 */
budget_stops_pcall_loops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, budget_stops_pcall_loops_body)
}

/** budget_stops_pcall_loops's body. */
budget_stops_pcall_loops_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    spin := env_script(
        vm,
        &env,
        "local n = 0 coroutine.wrap(function() for i = 1, 20000 do pcall(function() while true do end end) n = n + 1 end end)() return n",
        "pcall_spin"
    )
    expect_step(t, run(vm, spin, 10000), "failed pcall_spin:1: pcall_spin:1: budget exceeded")
    close_failed_script(vm, spin)
    sorted := env_script(
        vm,
        &env,
        "local n = 0 table.sort({1, 2}, function(a, b) for i = 1, 20000 do pcall(function() while true do end end) n = n + 1 end return a < b end) return n",
        "sort_spin"
    )
    expect_step(t, run(vm, sorted, 10000), "failed sort_spin:1: budget exceeded")
    close_failed_script(vm, sorted)
    // trusted, in the Vm's globals: c counts the instructions' worth spun
    trusted := env_script(
        vm,
        null,
        "c = 0 local function spin() while true do c = c + 1 end end local co = coroutine.wrap(function() for k = 1, 20000 do pcall(spin) end return 'done' end) return co()",
        "spin"
    )
    expect_step(t, run(vm, trusted, 1000), "failed spin:1: spin:1: budget exceeded")
    close_failed_script(vm, trusted)
    c := global_integer_of(vm, "return c")
    testing.expect_lt(t, c, 101000 / 3, "budget 1000 and its reserve bound the spin")
    return .Ok
}

/*
 * Sandbox P2, scripts P1: a new coroutine's count started afresh and nothing charged what it ran under a count, so
 * coroutines of fewer than BUDGET_SLICE instructions each, nested, ran 80M instructions under a budget of 20000. Now
 * every instruction is charged, and the script is yielded once the budget is spent (its own count set to 1 by the
 * coroutines' hook).
 */
budget_charges_fresh_coroutines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, budget_charges_fresh_coroutines_body)
}

/** budget_charges_fresh_coroutines's body. */
budget_charges_fresh_coroutines_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    flat := env_script(
        vm,
        &env,
        "local total = 0 for i = 1, 1000 do coroutine.wrap(function() for j = 1, 200 do total = total + 1 end end)() end return total",
        "flat"
    )
    expect_step(t, run(vm, flat, 20000), "budget")
    env_close_script(t, vm, flat)
    nested := env_script(
        vm,
        &env,
        "local total = 0 local wrap = coroutine.wrap for i = 1, 1000 do wrap(function() for k = 1, 100 do wrap(function() for j = 1, 200 do total = total + 1 end end)() end end)() end return total",
        "nested"
    )
    expect_step(t, run(vm, nested, 20000), "budget")
    env_close_script(t, vm, nested)
    // trusted, lcorolib's own wrap: n counts increments, 4 instructions each or more
    trusted := env_script(
        vm,
        null,
        "n = 0 local wrap = coroutine.wrap local function leaf() for i = 1, 200 do n = n + 1 end end local function mid() for j = 1, 60 do wrap(leaf)() end end while true do wrap(mid)() if n > 20000000 then return n end end",
        "dodge"
    )
    expect_step(t, run(vm, trusted, 10000), "budget")
    env_close_script(t, vm, trusted)
    n := global_integer_of(vm, "return n")
    testing.expect_lt(t, n, 110000 / 4, "the budget and its reserve bound the increments")
    return .Ok
}

/*
 * Sandbox P3, scripts P12: table.move over a huge range of nils, and table.insert over a table whose __len lies, are
 * one instruction each, a C loop: they ran 3e7 (and 5e7) steps under a budget of 1000. Now they're charged up front.
 */
budget_charges_table_loops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, budget_charges_table_loops_body)
}

/** budget_charges_table_loops's body. */
budget_charges_table_loops_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{metatables = true})
    defer release_ref(env)
    sources :: string.[
        "table.move({}, 1, 30000000, 1) return 'done'",
        "table.move({}, 1, 50000000, 1, {}) return 'done'",
        "local t = setmetatable({}, {__len = function() return 30000000 end}) table.insert(t, 1, 0) return 'done'"
    ]
    for source in sources {
        start := time.monotonic()
        id := env_script(vm, &env, source, "table")
        expect_step(t, run(vm, id, 1000), "failed budget exceeded")
        testing.expect_lt(t, budget_test_ms(start), 1000, "stopped before the work")
        close_failed_script(vm, id)
    }
    return .Ok
}

/*
 * Sandbox P4: the budget counted instructions, not work: 1000 concatenations of 4 MB strings (8 GB copied) ran under
 * a budget of 10000. Now allocating charges a step per LUAI_BUDGETBYTES bytes: the first 4 MB string alone exhausts
 * budget and reserve, and the script fails at the next instruction.
 */
budget_charges_allocations #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, budget_charges_allocations_body)
}

/** budget_charges_allocations's body. */
budget_charges_allocations_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{})
    defer release_ref(env)
    start := time.monotonic()
    big := env_script(
        vm,
        &env,
        // 1024 copies of 4 KB, so string.rep's copies charge little (LIBCOPY_STEPS) and its 4 MB the most
        "local s = string.rep(('x'):rep(4096), 1 << 10) for i = 1, 1000 do local u = s .. s end return 'done'",
        "concat"
    )
    expect_step(t, run(vm, big, 10000), "failed concat:1: budget exceeded")
    testing.expect_lt(t, budget_test_ms(start), 1000, "stopped after one string")
    close_failed_script(vm, big)
    // within the budget, smaller strings run out of it as their instructions do: yielded, not failed
    small := env_script(
        vm,
        &env,
        "local s = string.rep('x', 1000) for i = 1, 100000 do local u = s .. i end return 'done'",
        "small"
    )
    expect_step(t, run(vm, small, 10000), "budget")
    env_close_script(t, vm, small)
    return .Ok
}

/*
 * Sandbox P5, scripts P3: close_script ran a script's pending __close with no budget, so one that loops hung the host
 * (here 3e7 iterations, then done set). Now it runs under CLOSE_BUDGET and its reserve, and fails with "budget
 * exceeded": done stays nil. The same for a Failed script's __close.
 */
budget_bounds_close #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return with_test_vm(t, budget_bounds_close_body)
}

/** budget_bounds_close's body. */
budget_bounds_close_body :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm]) -> testing.Outcome {
    env := test_env(t, vm, EnvGrants.{metatables = true})
    defer release_ref(env)
    sources :: string.[
        "local x <close> = setmetatable({}, {__close = function() for i = 1, 30000000 do end done = true end}) await('never')",
        "local x <close> = setmetatable({}, {__close = function() for i = 1, 30000000 do end done = true end}) error('boom')"
    ]
    expected :: string.["tag never", "failed closing:1: boom"]
    for source, i in sources {
        id := env_script(vm, &env, source, "closing")
        expect_step(t, run(vm, id, 10000), expected[i])
        start := time.monotonic()
        closed := close_script(vm, id)
        match compiler.take(&closed) {
            case Ok => testing.fail(t, "the __close should run out of budget")
            case Error(error) => {
                testing.expect_eq(t, error.message, "closing:1: budget exceeded", "the __close's error")
                release_host_error(error)
            }
        }
        testing.expect_lt(t, budget_test_ms(start), 1000, "closed within the budget")
        L := vm.L
        push_ref(L, &env)
        expect_lua(t, L, -1, "return done", "nil")
        env_test_ok(t, lua.lua_pop(L, 1), "popping the env")
    }
    // c counts the iterations the __close ran, 3 instructions each or more: within CLOSE_BUDGET and its reserve
    counted := env_script(
        vm,
        &env,
        "c = 0 local x <close> = setmetatable({}, {__close = function() for i = 1, 30000000 do c = c + 1 end end}) await('never')",
        "tbc"
    )
    expect_step(t, run(vm, counted, 1000), "tag never")
    close_failed_script(vm, counted)
    L := vm.L
    push_ref(L, &env)
    expect_lua(t, L, -1, "return c > 1000, c < (100000 + 100000) / 3", "true true")
    env_test_ok(t, lua.lua_pop(L, 1), "popping the env")
    return .Ok
}

/*
 * Scripts P10: a trusted script's debug.sethook() takes budget_hook off its thread, and with no count hook its
 * instructions aren't charged: the run finishes past its budget. The documented escape (budget.hsc), for trusted code
 * only: a sandbox has no debug.
 */
trusted_sethook_leaves_the_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    opened := open_vm(VmOptions.{seed = 7, libraries = DEFAULT_LIBRARIES | lua.LUA_DBLIBK})
    match compiler.take(&opened) {
        case Ok(vm) => {
            held := vm
            script := env_script(
                &held,
                null,
                "debug.sethook() local s = 0 for i = 1, 1000000 do s = s + 1 end return s",
                "dbg"
            )
            expect_step(t, run(&held, script, 1000), "finished 1000000")
            env_close_script(t, &held, script)
            close_vm(held)
        }
        case Error(error) => {
            testing.fail(t, error.message)
            release_host_error(error)
        }
    }
    return .Ok
}
