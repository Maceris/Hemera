package ui_retained_scripts

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import lua from "vendor:lua"
import ui_retained_markup as markup from "vendor:ui_retained/markup"

/*
 * data: the program's struct, as a script sees it. A struct or a list in it is a userdata that holds the way to it, not
 * where it is: each read goes from the program's struct down, so one kept while the program moves or frees what it's of
 * finds what's there now, or nil.
 */

/** The name of data's metatable in the registry. */
DATA_TYPE_NAME :: "ui_retained.Data"
/** How deep in the program's data a script can go. */
MAX_STEPS :: 32

/** One step into the program's data: a struct's field, or a list's element. */
Step :: struct #unrestricted {
    /** The field's type; null for an element. */
    field : ptr[compiler.TypeInfo]?,
    /** The field's offset in bytes, or the element's index from 0. */
    at : usize,
}

/** The way to a part of the program's data; empty for all of it. */
Way :: struct {
    steps : Step[MAX_STEPS],
    count : usize,
}

/** A part of the program's data. */
Part :: struct {
    type : markup.Type,
    value : markup.Value,
}

/** The way a data userdata holds. */
way_at :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[Way, lua.Thrown] {
    held :: lua.luaL_checkudata(L, index, DATA_TYPE_NAME)?
    way := Way.{}
    count :: min(cast[usize](lua.lua_rawlen(L, index)) / size_of(Step), MAX_STEPS)
    intrinsics.mem_copy(cast[mut rawptr](&way.steps), held, count * size_of(Step))
    way.count = count
    return .Ok(way)
}

/** Push a userdata holding a way. */
push_way :: fn(L : ptr[mut lua.lua_State], way : ptr[Way]) -> Result[void, lua.Thrown] {
    held :: lua.lua_newuserdatauv(L, way.count * size_of(Step), 0)?
    intrinsics.mem_copy(
        cast[mut rawptr](held.data),
        cast[rawptr](&way.steps),
        min(held.count, way.count * size_of(Step))
    )
    return lua.luaL_setmetatable(L, DATA_TYPE_NAME)
}

/** Follow a way to what's there now; null if nothing is. */
part_at :: fn(scripts : ptr[Scripts], way : ptr[Way]) -> Part? {
    model :: scripts.model_type or_return null
    part := Part.{
        type = markup.type_of_info(model) or_return null,
        value = markup.read_value(model, cast[rawptr](&scripts.model)),
    }
    for step, i in way.steps {
        if i >= way.count {
            break
        }
        match step.field {
            case Some(field) => {
                if part.value.kind != .Struct {
                    return null
                }
                part = Part.{
                    type = markup.type_of_info(field) or_return null,
                    value = markup.read_value(field, part.value.data + step.at),
                }
            }
            case None => {
                part = Part.{
                    type = markup.element_type(part.type) or_return null,
                    value = markup.element_at(part.value, step.at),
                }
            }
        }
    }
    return if part.value.kind == .Null { null } else { part }
}

/** Push what's one step further than way: nil, a value of Lua's own, or for a struct or list, data. */
push_step :: fn(
    L : ptr[mut lua.lua_State],
    scripts : ptr[Scripts],
    way : ptr[mut Way],
    step #escaping : Step
) -> Result[void, lua.Thrown] {
    if way.count >= MAX_STEPS {
        _ = lua.luaL_error(L, "data can't be read more than %d deep", cast[i32](MAX_STEPS))?
        return .Ok
    }
    way.steps[way.count] = step
    way.count += 1
    part := Part.{}
    match part_at(scripts, way) {
        case Some(found) => part = found
        case None => {}
    }
    if part.value.kind == .Struct || part.value.kind == .List {
        return push_way(L, way)
    }
    return push_plain(L, part.value)
}

/** Push a value that isn't a struct or list. */
push_plain :: fn(L : ptr[mut lua.lua_State], value : markup.Value) -> Result[void, lua.Thrown] {
    match value.kind {
        case .Bool => lua.lua_pushboolean(L, if value.boolean { 1 } else { 0 })
        case .Int => {
            // Lua's integers are i64s: past them it's a float, as a number written in Lua is
            small :: cast[i64](value.integer)
            if small == value.integer {
                lua.lua_pushinteger(L, small)
            }
            else {
                lua.lua_pushnumber(L, cast[f64](value.integer))
            }
        }
        case .Float => lua.lua_pushnumber(L, value.float)
        case .Text => _ = lua.lua_pushlstring(L, value.text, value.text.count)?
        case _ => lua.lua_pushnil(L)
    }
    return .Ok
}

/** The name of a struct's type, for messages. */
struct_name :: fn(type : markup.Type) -> string {
    info :: type.info or_return "data"
    return if info.variant == .STRUCT { cast[ptr[compiler.TypeInfoStruct]](info).name } else { "data" }
}

/**
 * data[key]: a struct's field, or a list's element from 1.
 *
 * @return 1 result: nil for an element past the end, or when what it's of is gone. Raises for a name that's no field, a
 *     field of a type that can't be read, and a key that's no index.
 */
data_index :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    way := way_at(L, 1)?
    part := Part.{}
    match part_at(scripts, &way) {
        case Some(found) => part = found
        case None => {
            lua.lua_pushnil(L)
            return .Ok(1)
        }
    }
    if part.value.kind == .List {
        if lua.lua_isinteger(L, 2) == 0 {
            return lua.luaL_error(
                L,
                "a list in data is indexed by whole numbers from 1, not a %s",
                lua.luaL_typename(L, 2)
            )
        }
        index :: lua.lua_tointegerx(L, 2, null)
        if index < 1 || cast[u64](index) > cast[u64](part.value.count) {
            lua.lua_pushnil(L)
            return .Ok(1)
        }
        push_step(L, scripts, &way, Step.{at = cast[usize](index - 1)})?
        return .Ok(1)
    }
    if lua.lua_type(L, 2) != lua.LUA_TSTRING {
        return lua.luaL_error(
            L,
            "%s is indexed by its fields' names, not a %s",
            struct_name(part.type),
            lua.luaL_typename(L, 2)
        )
    }
    name :: lua.lua_tolstring(L, 2, null)? or_else ""
    info :: part.type.info or_return lua.luaL_error(L, "data can't be read")
    match markup.find_field(info, name) {
        case Some(field) => {
            if markup.type_of_info(field.info) is_none {
                return lua.luaL_error(L, "%s's field %s is of a type scripts can't read", struct_name(part.type), name)
            }
            push_step(L, scripts, &way, Step.{field = field.info, at = field.offset})?
            return .Ok(1)
        }
        case None => return lua.luaL_error(L, "%s has no field %s", struct_name(part.type), name)
    }
}

/** data[key] = value: always raises. */
data_newindex :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return lua.luaL_error(L, "data can't be changed by a script: call an action that does")
}

/** #data: a list's count; a struct's is an error, and 0 for what's gone. */
data_len :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    way := way_at(L, 1)?
    count : usize = 0
    match part_at(scripts, &way) {
        case Some(part) => {
            if part.value.kind != .List {
                return lua.luaL_error(L, "%s isn't a list", struct_name(part.type))
            }
            count = part.value.count
        }
        case None => {}
    }
    lua.lua_pushinteger(L, cast[i64](count))
    return .Ok(1)
}

/** pairs' step: a list's elements by index, or a struct's fields that can be read by name, in their order. */
data_next :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.lua_settop(L, 2)?
    scripts :: scripts_of(L)?
    way := way_at(L, 1)?
    part := Part.{}
    match part_at(scripts, &way) {
        case Some(found) => part = found
        case None => {}
    }
    if part.value.kind == .List {
        index :: if lua.lua_isinteger(L, 2) != 0 { lua.lua_tointegerx(L, 2, null) } else { cast[i64](0) }
        if index >= 0 && cast[u64](index) < cast[u64](part.value.count) {
            lua.lua_pushinteger(L, index + 1)
            push_step(L, scripts, &way, Step.{at = cast[usize](index)})?
            return .Ok(2)
        }
    }
    if part.value.kind == .Struct {
        after :: if lua.lua_type(L, 2) == lua.LUA_TSTRING { lua.lua_tolstring(L, 2, null)? or_else "" } else { "" }
        reached := after.count == 0
        info :: part.type.info or_return lua.luaL_error(L, "data can't be read")
        for &member in cast[ptr[compiler.TypeInfoStruct]](info).members {
            if reached && member.name.count > 0 && markup.type_of_info(member.member_type) is_some {
                _ = lua.lua_pushlstring(L, member.name, member.name.count)?
                push_step(L, scripts, &way, Step.{field = member.member_type, at = member.offset})?
                return .Ok(2)
            }
            if member.name == after {
                reached = true
            }
        }
    }
    lua.lua_pushnil(L)
    return .Ok(1)
}

/** pairs(data). */
data_pairs :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    _ = lua.luaL_checkudata(L, 1, DATA_TYPE_NAME)?
    lua.lua_pushcfunction(L, data_next)
    lua.lua_pushvalue(L, 1)
    lua.lua_pushnil(L)
    return .Ok(3)
}

/** data's metamethods. */
DATA_METAMETHODS :: lua.luaL_Reg.[
    .{name = "__index", func = data_index},
    .{name = "__newindex", func = data_newindex},
    .{name = "__len", func = data_len},
    .{name = "__pairs", func = data_pairs}
]
