package lua

/*
 * ltablib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Library for Table Manipulation
 */

/** Whether all of ltablib.c is ported. */
LTABLIB_PORTED :: false

IdxT :: alias u32

/*
 * Upstream's tab_funcs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg tab_funcs[] = {
 *   {"concat", tconcat},
 *   {"create", tcreate},
 *   {"insert", tinsert},
 *   {"pack", tpack},
 *   {"unpack", tunpack},
 *   {"remove", tremove},
 *   {"move", tmove},
 *   {"sort", sort},
 *   {NULL, NULL}
 * };
 */

checkfield :: fn(L : ptr[mut lua_State], key : string, n : i32) -> Result[i32, Thrown] {
    not_ported("ltablib.c's checkfield isn't ported")
}

/*
 ** Check that 'arg' either is a table or can behave like one (that is,
 ** has a metatable with the required metamethods).
 */
checktab :: fn(L : ptr[mut lua_State], arg : i32, what : i32) -> Result[void, Thrown] {
    not_ported("ltablib.c's checktab isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
tcreate :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's tcreate isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
tinsert :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's tinsert isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
tremove :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's tremove isn't ported")
}

/*
 ** Copy elements (1[f], ..., 1[e]) into (tt[t], tt[t+1], ...). Whenever
 ** possible, copy in increasing order, which is better for rehashing.
 ** "possible" means destination after original range, or smaller
 ** than origin, or copying to another table.
 */
// Upstream: a lua_CFunction; its type is that function type's
tmove :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's tmove isn't ported")
}

addfield :: fn(L : ptr[mut lua_State], b : ptr[mut luaL_Buffer], i : lua_Integer) -> Result[void, Thrown] {
    not_ported("ltablib.c's addfield isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
tconcat :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's tconcat isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
tpack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's tpack isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
tunpack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's tunpack isn't ported")
}

set2 :: fn(L : ptr[mut lua_State], i : IdxT, j : IdxT) -> Result[void, Thrown] {
    not_ported("ltablib.c's set2 isn't ported")
}

/*
 ** Return true iff value at stack index 'a' is less than the value at
 ** index 'b' (according to the order of the sort).
 */
sort_comp :: fn(L : ptr[mut lua_State], a : i32, b : i32) -> Result[i32, Thrown] {
    not_ported("ltablib.c's sort_comp isn't ported")
}

/*
 ** Does the partition: Pivot P is at the top of the stack.
 ** precondition: a[lo] <= P == a[up-1] <= a[up],
 ** so it only needs to do the partition from lo + 1 to up - 2.
 ** Pos-condition: a[lo .. i - 1] <= a[i] == P <= a[i + 1 .. up]
 ** returns 'i'.
 */
partition :: fn(L : ptr[mut lua_State], lo : IdxT, up : IdxT) -> Result[IdxT, Thrown] {
    not_ported("ltablib.c's partition isn't ported")
}

/*
 ** Choose an element in the middle (2nd-3th quarters) of [lo,up]
 ** "randomized" by 'rnd'
 */
choosePivot :: fn(lo : IdxT, up : IdxT, rnd : u32) -> IdxT {
    not_ported("ltablib.c's choosePivot isn't ported")
}

/*
 ** Quicksort algorithm (recursive function)
 */
auxsort :: fn(L : ptr[mut lua_State], lo : IdxT, up : IdxT, rnd : u32) -> Result[void, Thrown] {
    not_ported("ltablib.c's auxsort isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
sort :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's sort isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_table :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ltablib.c's luaopen_table isn't ported")
}
