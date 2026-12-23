package ui_retained_scripts

import lua from "vendor:lua"
import ui_retained from "vendor:ui_retained"

/*
 * ui: what scripts look at nodes with, and change them. Nodes are named by selectors (vendor:ui_retained's
 * selectors.hsc), like "shop//buy.saw"; what changes one, or asks its text, raises unless there's exactly one. What the
 * markup works out each frame it puts back: change the program's data for that, with an action.
 */

/** The states' names, as ui_retained.Condition orders them. */
STATE_NAMES :: string.[
    "present",
    "absent",
    "shown",
    "hidden",
    "enabled",
    "disabled",
    "checked",
    "unchecked",
    "focused",
    "still"
]

/** The state named at an argument. */
condition_at :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[ui_retained.Condition, lua.Thrown] {
    chosen :: lua.luaL_checkoption(L, index, null, STATE_NAMES)?
    return .Ok(match chosen {
        case 0 => ui_retained.Condition.Present
        case 1 => ui_retained.Condition.Absent
        case 2 => ui_retained.Condition.Shown
        case 3 => ui_retained.Condition.Hidden
        case 4 => ui_retained.Condition.Enabled
        case 5 => ui_retained.Condition.Disabled
        case 6 => ui_retained.Condition.Checked
        case 7 => ui_retained.Condition.Unchecked
        case 8 => ui_retained.Condition.Focused
        case _ => ui_retained.Condition.Still
    })
}

/** The one node the selector at an argument names; raises for none or several. */
node_at :: fn(
    L : ptr[mut lua.lua_State],
    scripts : ptr[mut Scripts],
    index : i32
) -> Result[ui_retained.Handle, lua.Thrown] {
    selector :: lua.luaL_checkstring(L, index)?
    found :: ui_retained.find(scripts.ui, selector)
    if found.count == 0 {
        _ = lua.luaL_error(L, "there's no node %s", selector)?
    }
    if found.count > 1 {
        _ = lua.luaL_error(L, "%s names %d nodes, not one", selector, cast[i32](found.count))?
    }
    return .Ok(found.node)
}

/** The boolean at an argument; raises for anything else, as text in its place is more often a mistake than true. */
bool_at :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[bool, lua.Thrown] {
    lua.luaL_checktype(L, index, lua.LUA_TBOOLEAN)?
    return .Ok(lua.lua_toboolean(L, index) != 0)
}

/** ui.count(selector): how many nodes it names, hidden ones too. */
ui_count :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    lua.lua_pushinteger(L, cast[i64](ui_retained.find(scripts.ui, lua.luaL_checkstring(L, 1)?).count))
    return .Ok(1)
}

/**
 * ui.is(selector, state): whether the one node it names is "present", "shown", "hidden", "enabled", "disabled",
 * "checked", "unchecked", "focused" or "still", as the last frame had it; or, for "absent", whether it names none.
 */
ui_is :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    selector :: lua.luaL_checkstring(L, 1)?
    held :: ui_retained.holds(scripts.ui, selector, condition_at(L, 2)?)
    lua.lua_pushboolean(L, if held { 1 } else { 0 })
    return .Ok(1)
}

/** ui.text(selector): the node's text, a text input's as it's been edited. */
ui_text :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    text :: ui_retained.text_of(scripts.ui, node_at(L, scripts, 1)?)
    _ = lua.lua_pushlstring(L, text, text.count)?
    return .Ok(1)
}

/** ui.set_text(selector, text): change the node's text. */
ui_set_text :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    node :: node_at(L, scripts, 1)?
    _ = ui_retained.set_text(scripts.ui, node, lua.luaL_checkstring(L, 2)?)
    return .Ok(0)
}

/** ui.set_class(selector, class): change the node's class, "" for none. */
ui_set_class :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    node :: node_at(L, scripts, 1)?
    _ = ui_retained.set_class(scripts.ui, node, lua.luaL_checkstring(L, 2)?)
    return .Ok(0)
}

/** ui.set_checked(selector, checked): check a checkbox or not; no "changed" follows. */
ui_set_checked :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    node :: node_at(L, scripts, 1)?
    _ = ui_retained.set_checked(scripts.ui, node, bool_at(L, 2)?)
    return .Ok(0)
}

/** ui.set_enabled(selector, enabled): let a node, and what's in it, be used or not. */
ui_set_enabled :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    node :: node_at(L, scripts, 1)?
    _ = ui_retained.set_disabled(scripts.ui, node, !bool_at(L, 2)?)
    return .Ok(0)
}

/** ui.show(selector): show a node that's hidden. */
ui_show :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    _ = ui_retained.set_hidden(scripts.ui, node_at(L, scripts, 1)?, false)
    return .Ok(0)
}

/** ui.hide(selector): hide a node, and what's in it. */
ui_hide :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    _ = ui_retained.set_hidden(scripts.ui, node_at(L, scripts, 1)?, true)
    return .Ok(0)
}

/** ui.can(action): whether the action of a name, like "shop.buy", can run now; raises if there's none. */
ui_can :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    name :: lua.luaL_checkstring(L, 1)?
    actions :: scripts.ui.actions or_return lua.luaL_error(L, "the UI has no actions")
    index :: ui_retained.find_action(actions, name)
    if index == ui_retained.NO_ACTION {
        return lua.luaL_error(L, "there's no action %s", name)
    }
    lua.lua_pushboolean(L, if ui_retained.is_enabled(actions, index) { 1 } else { 0 })
    return .Ok(1)
}

/** ui's functions. */
UI_FUNCTIONS :: lua.luaL_Reg.[
    .{name = "count", func = ui_count},
    .{name = "is", func = ui_is},
    .{name = "text", func = ui_text},
    .{name = "set_text", func = ui_set_text},
    .{name = "set_class", func = ui_set_class},
    .{name = "set_checked", func = ui_set_checked},
    .{name = "set_enabled", func = ui_set_enabled},
    .{name = "show", func = ui_show},
    .{name = "hide", func = ui_hide},
    .{name = "can", func = ui_can},
    .{name = "after", func = ui_after},
    .{name = "on", func = ui_on},
    .{name = "pressed", func = ui_pressed},
    .{name = "keys", func = ui_keys},
    .{name = "becomes", func = ui_becomes},
    .{name = "ask", func = ui_ask}
]
