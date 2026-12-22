package ui_retained_scripts

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import lua from "vendor:lua"
import lua_host from "vendor:lua/host"
import ui_retained from "vendor:ui_retained"

/*
 * What scripts have besides Lua's own: tables of functions made once, in a table in Lua's registry, which each script
 * has read-only views of, so making a script's globals costs the same however many actions there are.
 */

/** The registry key of the table of areas: each a table of functions by name. */
AREAS_KEY :: "ui_retained.areas"

/** Names an area can't have: a script's own globals. */
KEPT_NAMES :: string.["string", "table", "math", "utf8", "coroutine", "data", "self", "_G"]

/** The scripts a function was called from: the Vm's app. */
scripts_of :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut Scripts], lua.Thrown] {
    return .Ok(cast[ptr[mut Scripts]](lua_host.host_of(L).app))
}

/** Make the table of areas, with ui in it, and data's metatable. */
open_globals_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.luaL_checkstack(L, 8, "no room")?
    _ = lua.luaL_newmetatable(L, DATA_TYPE_NAME)?
    lua.luaL_setfuncs(L, DATA_METAMETHODS, 0)?
    lua.lua_pushboolean(L, 0)
    lua.lua_setfield(L, -2, "__metatable")?
    lua.lua_pop(L, 1)?
    lua.lua_createtable(L, 0, 0)?
    lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, AREAS_KEY)?
    push_area(L, "ui")?
    lua.luaL_setfuncs(L, UI_FUNCTIONS, 0)?
    return lua.lua_pop(L, 1)
}

/** Push an area's table, made and noted if it's new. */
push_area :: fn(L : ptr[mut lua.lua_State], name : string) -> Result[void, lua.Thrown] {
    scripts :: scripts_of(L)?
    _ = lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, AREAS_KEY)?
    if lua.lua_getfield(L, -1, name)? != lua.LUA_TTABLE {
        lua.lua_pop(L, 1)?
        lua.lua_createtable(L, 0, 0)?
        lua.lua_pushvalue(L, -1)
        lua.lua_setfield(L, -3, name)?
        runtime.array_add(&scripts.areas, ui_retained.copy_text(name))
    }
    return lua.lua_remove(L, -2)
}

/** What add_functions_step adds. */
FunctionsRequest :: struct #scoped {
    area : string,
    functions : lua.luaL_Reg[],
    /** The user's address. */
    user : uintptr,
}

/** add_functions' step. */
add_functions_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request :: cast[ptr[FunctionsRequest]](data)
    lua.luaL_checkstack(L, 8, "no room")?
    push_area(L, request.area)?
    lua.lua_pushlightuserdata(L, cast[rawptr](request.user))
    lua.luaL_setfuncs(L, request.functions, 1)?
    return lua.lua_pop(L, 1)
}

/**
 * Give scripts functions written against Lua's API, for what an action can't do: take a node of its own to wait for, or
 * any number of values. Scripts started after have them.
 *
 * @param scripts The scripts; not from an action a script called.
 * @param area The global they're in, as an action's before its dot; ui may be added to.
 * @param functions The functions, by name. Each finds user with lua_touserdata(L, lua_upvalueindex(1)), and the scripts
 *     with scripts_of.
 * @param user Given to them; it must outlive the scripts.
 * @return Whether there was memory for them.
 */
add_functions :: fn(
    scripts : ptr[mut Scripts],
    area : string,
    functions : lua.luaL_Reg[],
    user #escaping : rawptr = null
) -> bool {
    request := FunctionsRequest.{area = area, functions = functions, user = cast[uintptr](user)}
    match lua_host.protected(vm_in(scripts).L, add_functions_step, cast[rawptr](&request)) {
        case Ok => return true
        case Error(error) => {
            problem(scripts, error.message)
            lua_host.release_host_error(error)
            return false
        }
    }
}

// ---- Actions

/** An action's name in two: "graph.add_node" is add_node in graph; one without a dot is in actions. */
split_action :: fn(name : string) -> (area : string, verb : string) {
    bytes :: string_bytes(name)
    for byte, i in bytes {
        if byte == '.' && i > 0 && i < bytes.count {
            return string_of_bytes(bytes[0..<i]), string_of_bytes(bytes[i + 1..<bytes.count])
        }
    }
    return "actions", name
}

/** Put the actions registered since the last time in their areas. */
bind_actions_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    scripts :: cast[ptr[mut Scripts]](data)
    actions :: scripts.ui.actions or_return .Ok
    lua.luaL_checkstack(L, 8, "no room")?
    loop {
        if scripts.bound >= actions.list.count {
            break
        }
        index :: scripts.bound
        // The registry's own copy, which stays where it is
        full :: actions.list[index].name
        area, verb :: split_action(full)
        kept := false
        for name in KEPT_NAMES {
            kept |= strings.equal(name, area)
        }
        if kept {
            problem_with(scripts, "scripts can't call %: % is a name of their own", full, area)
        }
        else {
            push_area(L, area)?
            if lua.lua_getfield(L, -1, verb)? != lua.LUA_TNIL {
                problem_with(scripts, "scripts can't call %: %.% is a function already", full, area, verb)
            }
            else {
                lua.lua_pushinteger(L, cast[i64](index))
                lua.lua_pushcclosure(L, call_ui_action, 1)?
                lua.lua_setfield(L, -3, verb)?
            }
            lua.lua_pop(L, 2)?
        }
        // Only once it's there: a step that runs out of memory is done again
        scripts.bound = index + 1
    }
    return .Ok
}

/** call_ui_action for a call that was held, once it's let go. */
call_let_go :: fn(L : ptr[mut lua.lua_State], status : i32, ctx : lua.lua_KContext) -> Result[i32, lua.Thrown] {
    return run_ui_action(L, false)
}

/** The function behind every action. */
call_ui_action :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return run_ui_action(L, true)
}

/**
 * Run the action behind the function L's in: runs it with the table it's given as its parameters, each that isn't in it
 * as its default.
 *
 * @param L The function's.
 * @param may_hold Whether to ask the UI if the script's to stop first (holds_call).
 * @return What the action gives, if anything. Raises for parameters that aren't the action's, one that can't run now,
 *     and one that fails, with why.
 */
run_ui_action :: fn(L : ptr[mut lua.lua_State], may_hold : bool) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    actions :: scripts.ui.actions or_return lua.luaL_error(L, "the UI has no actions")
    index :: lua.lua_tointegerx(L, lua.lua_upvalueindex(1), null)
    if index < 0 || cast[u64](index) >= cast[u64](actions.list.count) {
        return lua.luaL_error(L, "no such action")
    }
    // A copy: an action that registers another moves the list
    action := actions.list[cast[usize](index)]
    if lua.lua_gettop(L) > 1 || (lua.lua_type(L, 1) != lua.LUA_TTABLE && !lua.lua_isnoneornil(L, 1)) {
        return lua.luaL_error(L, "%s takes one table of parameters: %s{name = value}", action.name, action.name)
    }
    if may_hold && holds_call(scripts, L, &action)? {
        return lua_host.stop_in_call(L, call_let_go)
    }
    if !ui_retained.is_enabled(actions, cast[u32](index)) {
        return lua.luaL_error(L, "%s can't run now", action.name)
    }
    state :: lua_host.convert_state_of(L)
    converter := lua_host.converter_for(state, type_info_of(action.params))
    params :: action.copy_params(action.defaults)
    failure : ui_retained.ActionError? = null
    match converter {
        case Ok(found) => {
            read := true
            if !lua.lua_isnoneornil(L, 1) {
                match lua_host.read_with(
                    L,
                    found,
                    1,
                    cast[mut rawptr](params),
                    lua_host.ReadOptions.{copy_strings = true}
                ) {
                    case Ok => {}
                    case Error(error) => {
                        held := error
                        failure = ui_retained.action_error("%", lua_host.convert_error_message(&held))
                        read = false
                    }
                }
            }
            if read {
                call := ui_retained.Call.{app = actions.app, ui = scripts.ui}
                match action.new_result {
                    case Some(make_result) => call.result = make_result()
                    case None => {}
                }
                result :: call.result
                why := ui_retained.ActionError.{}
                ran :: ui_retained.run_action(actions, cast[u32](index), &call, params, &why)
                if !lua.lua_isnoneornil(L, 1) {
                    lua_host.free_converted(found, cast[mut rawptr](params), .ALL_COPIED)
                }
                action.free_params(params)
                return finish_call(L, &action, result, ran, &why)
            }
        }
        case Error(error) => {
            held := error
            failure = ui_retained.action_error("%", lua_host.convert_error_message(&held))
        }
    }
    action.free_params(params)
    why := failure or_else ui_retained.ActionError.{}
    return lua.luaL_error(L, "%s: %s", action.name, ui_retained.error_message(&why))
}

/** Push an action's result, if it gives one: 1 pushed, or 0. Raises if its type can't be given to a script. */
push_result :: fn(
    L : ptr[mut lua.lua_State],
    action : ptr[ui_retained.Action],
    result : rawptr
) -> Result[i32, lua.Thrown] {
    type :: action.result or_return .Ok(0)
    if result == null {
        return .Ok(0)
    }
    match lua_host.converter_for(lua_host.convert_state_of(L), type_info_of(type)) {
        case Ok(converter) => {
            lua_host.push_with(L, converter, result)?
            return .Ok(1)
        }
        case Error(error) => {
            held := error
            return lua.luaL_error(L, "%s: %s", action.name, lua_host.convert_error_message(&held))
        }
    }
}

/** Give a script an action's result, or raise why it failed. */
finish_call :: fn(
    L : ptr[mut lua.lua_State],
    action : ptr[ui_retained.Action],
    result : rawptr,
    ran : bool,
    why : ptr[ui_retained.ActionError]
) -> Result[i32, lua.Thrown] {
    pushed := push_result(L, action, if ran { result } else { null })
    if result != null {
        match action.free_result {
            case Some(free_result) => free_result(result)
            case None => {}
        }
    }
    count :: compiler.take(&pushed)?
    if !ran {
        return lua.luaL_error(L, "%s: %s", action.name, ui_retained.error_message(why))
    }
    return .Ok(count)
}

// ---- A script's globals

/** make_globals' step's request. */
GlobalsRequest :: struct #scoped {
    scripts : ptr[mut Scripts],
    env : ptr[lua_host.Ref],
    /** The selector of the script's node; empty for none. */
    self : string,
}

/** Add the areas' views, data and self to a new env. */
globals_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request :: cast[ptr[GlobalsRequest]](data)
    lua.luaL_checkstack(L, 10, "no room")?
    lua_host.push_ref(L, request.env)
    env :: lua.lua_gettop(L)
    _ = lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, AREAS_KEY)?
    for area in request.scripts.areas {
        _ = lua.lua_getfield(L, -1, area)?
        lua_host.push_view(L, -1)?
        lua.lua_setfield(L, env, area)?
        lua.lua_pop(L, 1)?
    }
    way := Way.{}
    push_way(L, &way)?
    lua.lua_setfield(L, env, "data")?
    if request.self.count > 0 {
        _ = lua.lua_pushlstring(L, request.self, request.self.count)?
        lua.lua_setfield(L, env, "self")?
    }
    return lua.lua_settop(L, env - 1)
}

/** Make a script's globals. */
make_globals :: fn(
    scripts : ptr[mut Scripts],
    vm : ptr[mut lua_host.Vm],
    index : u32
) -> Result[lua_host.Ref, lua_host.HostError] {
    lua_host.protected(vm.L, bind_actions_step, cast[rawptr](scripts))?
    env := lua_host.make_env(vm)?
    path : u8[..]
    defer runtime.array_free(&path)
    run :: run_at(scripts, index)
    if run.has_node {
        ui_retained.append_path(scripts.ui, run.node, &path)
    }
    request := GlobalsRequest.{scripts = scripts, env = &env, self = string_of_bytes(path)}
    match lua_host.protected(vm.L, globals_step, cast[rawptr](&request)) {
        case Ok => return .Ok(env)
        case Error(error) => {
            lua_host.release_ref(env)
            return .Error(error)
        }
    }
}
