package lua

import testing from "std:testing"

/*
 * ltablib.c's table library, through Lua snippets run as lstrlib_tests' expect_lua runs them (its prelude joins the
 * chunk's pcall results). Each expected string is the reference build's for the same chunk
 * (D:\Documents\Programming\lua\build\jumptable\lua.exe), so upstream's behavior and messages are the expectation.
 */

/** A state with the base, string, table, math and utf8 libraries open, as lua.c's would have them. */
tabmath_state :: fn() -> ptr[mut lua_State] {
    L := state_for_tests() or_else abort_state("no memory for a state")
    match open_tabmath_libraries(L) {
        case Ok => {}
        case Error(e) => {
            Thrown_release(e)
            abort_state("opening the libraries raised")
        }
    }
    return L
}

/** Opens base, string, table, math and utf8, each as luaL_openlibs does. */
open_tabmath_libraries :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    open_strlib_libraries(L)?
    luaL_requiref(L, "table", luaopen_table, 1)?
    lua_pop(L, 1)?
    luaL_requiref(L, "math", luaopen_math, 1)?
    lua_pop(L, 1)?
    luaL_requiref(L, "utf8", luaopen_utf8, 1)?
    lua_pop(L, 1)?
    return .Ok
}

/* every function's results, edge positions and errors with their messages, as upstream's */
runs_the_table_library_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := tabmath_state()
    defer lua_close(L)
    // concat: separators, ranges, numbers as strings, and its errors
    expect_lua(t, L, "return table.concat({1, 2, \"x\", 3.5}, \"-\")", "true,1-2-x-3.5")
    expect_lua(t, L, "return table.concat({1, 2, 3, 4}, \", \", 2, 3)", "true,2, 3")
    expect_lua(t, L, "return table.concat({1, 2}, \",\", 3, 2)", "true,")
    expect_lua(t, L, "return table.concat({})", "true,")
    expect_lua(
        t,
        L,
        "return table.concat({1, {}, 3})",
        "false,strlib:1: invalid value (table) at index 2 in table for 'concat'"
    )
    expect_lua(
        t,
        L,
        "return table.concat({1, 2}, \",\", 1, 3)",
        "false,strlib:1: invalid value (nil) at index 3 in table for 'concat'"
    )
    expect_lua(
        t,
        L,
        "return table.concat(3)",
        "false,strlib:1: bad argument #1 to 'concat' (table expected, got number)"
    )
    expect_lua(t, L, "return table.concat({\"a\", \"b\"}, 1)", "true,a1b")
    // insert: at the end, at a position (moving up), out of bounds, argument counts
    expect_lua(
        t,
        L,
        "local t = {1, 2, 3} table.insert(t, 4) table.insert(t, 1, 0) table.insert(t, 3, 9) return table.concat(t, \",\")",
        "true,0,1,9,2,3,4"
    )
    expect_lua(t, L, "local t = {1} table.insert(t, 2, 5) return table.concat(t, \",\")", "true,1,5")
    expect_lua(
        t,
        L,
        "local t = {1} table.insert(t, 3, 0)",
        "false,strlib:1: bad argument #2 to 'insert' (position out of bounds)"
    )
    expect_lua(
        t,
        L,
        "local t = {1} table.insert(t, 0, 0)",
        "false,strlib:1: bad argument #2 to 'insert' (position out of bounds)"
    )
    expect_lua(t, L, "table.insert({}, 1, 2, 3)", "false,strlib:1: wrong number of arguments to 'insert'")
    expect_lua(t, L, "table.insert({})", "false,strlib:1: wrong number of arguments to 'insert'")
    expect_lua(
        t,
        L,
        "table.insert({}, 1.5, 2)",
        "false,strlib:1: bad argument #2 to 'insert' (number has no integer representation)"
    )
    // remove: the last, the first, from empty, #t + 1, out of bounds
    expect_lua(
        t,
        L,
        "local t = {1, 2, 3} local a = table.remove(t) local b = table.remove(t, 1) return a, b, t[1], #t",
        "true,3,1,2,1"
    )
    expect_lua(
        t,
        L,
        "local t = {} return table.remove(t), table.remove(t, 0), table.remove(t, 1), #t",
        "true,nil,nil,nil,0"
    )
    expect_lua(
        t,
        L,
        "return table.remove({1, 2}, 4)",
        "false,strlib:1: bad argument #2 to 'remove' (position out of bounds)"
    )
    expect_lua(t, L, "local t = {1, 2} return table.remove(t, 3), #t", "true,nil,2")
    expect_lua(t, L, "local t = {[0] = \"z\"} return table.remove(t, 0), t[0]", "true,z,nil")
    // move: down, overlapping up, to another table, and its two overflow errors
    expect_lua(t, L, "return table.concat(table.move({1, 2, 3, 4, 5}, 2, 4, 1), \",\")", "true,2,3,4,4,5")
    expect_lua(t, L, "return table.concat(table.move({1, 2, 3, 4, 5}, 1, 3, 3), \",\")", "true,1,2,1,2,3")
    expect_lua(t, L, "return table.concat(table.move({1, 2, 3}, 1, 3, 2, {9}), \",\")", "true,9,1,2,3")
    expect_lua(
        t,
        L,
        "return table.move({}, 1, math.maxinteger, 2)",
        "false,strlib:1: bad argument #4 to 'move' (destination wrap around)"
    )
    expect_lua(
        t,
        L,
        "return table.move({}, -1, math.maxinteger, 2)",
        "false,strlib:1: bad argument #3 to 'move' (too many elements to move)"
    )
    expect_lua(
        t,
        L,
        "return table.move({1, 2}, 1, 2, math.maxinteger)",
        "false,strlib:1: bad argument #4 to 'move' (destination wrap around)"
    )
    expect_lua(
        t,
        L,
        "local a = {1} return table.move(a, 1, 1, math.maxinteger) == a, a[math.maxinteger]",
        "true,true,1"
    )
    expect_lua(t, L, "return #table.move({1}, 3, 2, 1)", "true,1")
    expect_lua(
        t,
        L,
        "return table.move({}, 1, 2)",
        "false,strlib:1: bad argument #4 to 'move' (number expected, got no value)"
    )
    /*
     * move between two tables that __eq calls equal: as within one table, so an overlapping range is copied from its
     * end (reads and writes logged by __index and __newindex); unequal, from its start. Either table's __eq counts.
     */
    expect_lua(
        t,
        L,
        "local log = {} local mt = {__eq = function() return true end, __index = function(_, k) log[#log + 1] = \"r\" .. k return k end, __newindex = function(t, k, v) log[#log + 1] = \"w\" .. k rawset(t, k, v) end} local a, b = setmetatable({}, mt), setmetatable({}, mt) table.move(a, 1, 3, 2, b) return table.concat(log, \" \"), rawget(b, 2), rawget(b, 4)",
        "true,r3 w4 r2 w3 r1 w2,1,3"
    )
    expect_lua(
        t,
        L,
        "local log = {} local mt = {__eq = function() return false end, __index = function(_, k) log[#log + 1] = \"r\" .. k return k end, __newindex = function(t, k, v) log[#log + 1] = \"w\" .. k rawset(t, k, v) end} local a, b = setmetatable({}, mt), setmetatable({}, mt) table.move(a, 1, 3, 2, b) return table.concat(log, \" \")",
        "true,r1 w2 r2 w3 r3 w4"
    )
    expect_lua(
        t,
        L,
        "local log = {} local mt = {__index = function(_, k) log[#log + 1] = \"r\" .. k return k end, __newindex = function(t, k, v) log[#log + 1] = \"w\" .. k rawset(t, k, v) end} local a, b = setmetatable({}, mt), setmetatable({}, {__eq = function() return true end, __newindex = mt.__newindex}) table.move(a, 1, 3, 2, b) return table.concat(log, \" \")",
        "true,r3 w4 r2 w3 r1 w2"
    )
    // pack and unpack: n, holes, ranges, the "too many results" limit
    expect_lua(t, L, "local t = table.pack(1, nil, 3) return t.n, t[1], t[2], t[3]", "true,3,1,nil,3")
    expect_lua(t, L, "local t = table.pack() return t.n, #t", "true,0,0")
    expect_lua(t, L, "return table.unpack({1, 2, 3})", "true,1,2,3")
    expect_lua(t, L, "return table.unpack({1, 2, 3}, 2, 5)", "true,2,3,nil,nil")
    expect_lua(t, L, "return select(\"#\", table.unpack({1, 2, 3}, 3, 2))", "true,0")
    expect_lua(t, L, "return table.unpack({}, 1, 1e7)", "false,strlib:1: too many results to unpack")
    expect_lua(
        t,
        L,
        "return table.unpack({}, math.mininteger, math.maxinteger)",
        "false,strlib:1: too many results to unpack"
    )
    expect_lua(t, L, "return table.unpack({}, -2, -1)", "true,nil,nil")
    expect_lua(t, L, "return table.unpack({1, 2}, 1.0, 2.0)", "true,1,2")
    // create (5.5): sizes and their range checks
    expect_lua(t, L, "local t = table.create(10, 5) return type(t), #t, next(t)", "true,table,0,nil")
    expect_lua(t, L, "return table.create(-1)", "false,strlib:1: bad argument #1 to 'create' (out of range)")
    expect_lua(t, L, "return table.create(2^31)", "false,strlib:1: bad argument #1 to 'create' (out of range)")
    expect_lua(t, L, "return table.create(1, 2^31)", "false,strlib:1: bad argument #2 to 'create' (out of range)")
    expect_lua(
        t,
        L,
        "return table.create(1.5)",
        "false,strlib:1: bad argument #1 to 'create' (number has no integer representation)"
    )
    expect_lua(
        t,
        L,
        "return table.create()",
        "false,strlib:1: bad argument #1 to 'create' (number expected, got no value)"
    )
    // sort: default order, a comparison, strings, errors from '<' and the comparison, invalid orders
    expect_lua(t, L, "local t = {5, 2, 8, 1, 9, 3} table.sort(t) return table.concat(t, \",\")", "true,1,2,3,5,8,9")
    expect_lua(
        t,
        L,
        "local t = {5, 2, 8, 1, 9, 3} table.sort(t, function(a, b) return a > b end) return table.concat(t, \",\")",
        "true,9,8,5,3,2,1"
    )
    expect_lua(
        t,
        L,
        "local t = {\"b\", \"a\", \"c\", \"B\"} table.sort(t) return table.concat(t, \",\")",
        "true,B,a,b,c"
    )
    expect_lua(t, L, "local t = {1, \"a\"} table.sort(t)", "false,attempt to compare string with number")
    expect_lua(
        t,
        L,
        "table.sort({1, 2}, 3)",
        "false,strlib:1: bad argument #2 to 'sort' (function expected, got number)"
    )
    expect_lua(t, L, "table.sort({3, 2, 1}, function(a, b) error(\"boom\") end)", "false,strlib:1: boom")
    expect_lua(
        t,
        L,
        "local t = {} for i = 1, 100 do t[i] = i % 7 end table.sort(t, function(a, b) return true end)",
        "false,strlib:1: invalid order function for sorting"
    )
    /*
     * the other invalid-order check, partition's j < i: with '<=' and the pivot 1, the scan up stops at the first 2
     * (2 <= 1 is false), and the scan down, as 1 <= x holds for every x, passes both 2s and then the 1 below them
     */
    expect_lua(
        t,
        L,
        "table.sort({1, 2, 1, 2, 1}, function(a, b) return a <= b end)",
        "false,strlib:1: invalid order function for sorting"
    )
    expect_lua(
        t,
        L,
        "local t = {} for i = 1, 3000 do t[i] = (i * 7919) % 3001 end table.sort(t) for i = 2, #t do if t[i-1] > t[i] then return \"unsorted at\", i end end return #t, t[1], t[3000]",
        "true,3000,1,3000"
    )
    expect_lua(
        t,
        L,
        "local t = {} for i = 1, 1000 do t[i] = 1000 - i end table.sort(t, function(a, b) return a < b end) return t[1], t[500], t[1000]",
        "true,0,499,999"
    )
    expect_lua(t, L, "local t = {} for i = 1, 500 do t[i] = i % 2 end table.sort(t) return t[250], t[251]", "true,0,1")
    expect_lua(t, L, "local t = {3, 1, 2} table.sort(t, nil) return table.concat(t, \",\")", "true,1,2,3")
    expect_lua(t, L, "local t = {} table.sort(t) return #t", "true,0")
    expect_lua(
        t,
        L,
        "table.sort(setmetatable({}, {__len = function() return math.maxinteger end}))",
        "false,strlib:1: bad argument #1 to 'sort' (array too big)"
    )
    // table-like values: metamethods instead of a table, and what's missing
    expect_lua(
        t,
        L,
        "local inner = {3, 1, 2} local p = setmetatable({}, {__index = inner, __newindex = inner, __len = function() return #inner end}) table.sort(p) table.insert(p, 0) return table.concat(inner, \",\"), table.concat(p, \",\"), table.unpack(p)",
        "true,1,2,3,0,1,2,3,0,1,2,3,0"
    )
    expect_lua(
        t,
        L,
        "table.sort(setmetatable({}, {__len = function() return 2 end}))",
        "false,attempt to compare two nil values"
    )
    expect_lua(
        t,
        L,
        "return table.concat(setmetatable({}, {__index = function(_, k) return k * 10 end, __len = function() return 3 end}), \" \")",
        "true,10 20 30"
    )
    expect_lua(t, L, "return table.unpack(\"abc\")", "true,nil,nil,nil")
    expect_lua(t, L, "table.insert(setmetatable({}, {__index = {}, __len = function() return 0 end}), 1)", "true")
    expect_lua(
        t,
        L,
        "return table.unpack(setmetatable({}, {__index = {}, __len = function() return 1.5 end}))",
        "false,strlib:1: object length is not an integer"
    )
    return .Ok
}

/*
 * table.sort charges the state's budget (plan 9.5): SORT_COMP_STEPS a comparison, one luai_budgetcheck every
 * LUAI_BUDGETSTEP of those steps, and the rest at the sort's end. Upstream has no budget; these are the port's own.
 */

/** A table of n integers in a scrambled order, set as global t. */
SORT_SETUP :: "t = {} for i = 1, 3000 do t[i] = (i * 7919) % 3001 end"

charges_the_budget_while_sorting #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := tabmath_state()
    defer lua_close(L)
    testing.expect_eq(t, lua_getbudget(L), LUA_NOBUDGET, "a state starts with no budget")
    expect_lua(t, L, SORT_SETUP, "true")
    expect_lua(t, L, "table.sort(t) return t[1], t[3000]", "true,1,3000")
    testing.expect_eq(t, lua_getbudget(L), LUA_NOBUDGET, "with no budget, a big sort charges nothing")
    /*
     * a few comparisons (fewer than LUAI_BUDGETSTEP's worth) are charged at the sort's end: with the budget spent they
     * raise there; before L7's fix every sort had them free, so a loop of small sorts ran uncharged
     */
    lua_setbudget(L, 0)
    expect_budget_exceeded(t, L, "local s = {3, 1, 2} table.sort(s) return s[1], s[2], s[3]")
    lua_setbudget(L, 10000)
    expect_lua(t, L, "local s = {3, 1, 2} table.sort(s) return s[1], s[2], s[3]", "true,1,2,3")
    testing.expect(t, lua_getbudget(L) < 10000, "charged")
    lua_setbudget(L, 0)
    // a big sort with the budget spent raises from inside the sort, as a runtime error with no position
    expect_lua(t, L, SORT_SETUP, "true")
    expect_budget_exceeded(t, L, "table.sort(t)")
    testing.expect_eq(t, lua_getbudget(L), 0, "the budget stays spent")
    // and from inside a sort with an order function, between its calls
    expect_budget_exceeded(t, L, "table.sort(t, function(a, b) return a > b end)")
    // enough budget for the whole sort: 3000 elements take fewer than 256 checks' worth of comparisons' steps
    step :: cast[i64](LUAI_BUDGETSTEP)
    lua_setbudget(L, 256 * step)
    expect_lua(
        t,
        L,
        "t = {} for i = 1, 3000 do t[i] = (i * 7919) % 3001 end table.sort(t) return t[1], t[2], t[3000]",
        "true,1,2,3000"
    )
    testing.expect(t, lua_getbudget(L) < 256 * step && lua_getbudget(L) > 0, "the sort charged some of it, not all")
    lua_setbudget(L, LUA_NOBUDGET)
    return .Ok
}
