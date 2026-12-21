package lua

import intrinsics from "base:intrinsics"

/*
 * ltablib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Library for Table Manipulation
 */

/** Whether all of ltablib.c is ported. */
LTABLIB_PORTED :: true

/*
 ** Operations that an object must define to mimic a table
 ** (some functions only need some of them)
 */
TAB_R  :: 1 // read
TAB_W  :: 2 // write
TAB_L  :: 4 // length
TAB_RW :: TAB_R | TAB_W // read/write

/**
 * The length of the table-like value at argument n (aux_getn): checktab with w and TAB_L, then luaL_len.
 *
 * @return '#' of the value, metamethods included. Raises a type error when the value can't do what w and TAB_L ask,
 *     "object length is not an integer", or what __len raises.
 */
aux_getn :: fn(L : ptr[mut lua_State], n : i32, w : i32) -> Result[lua_Integer, Thrown] {
    checktab(L, n, w | TAB_L)?
    return luaL_len(L, n)
}

/**
 * Pushes key and reads it raw from the metatable n slots down, leaving the field pushed.
 *
 * @param n The metatable's distance from the top once key is pushed (a positive count; -n is its index).
 * @return 1 when the field isn't nil, 0 when it is. Raises a memory error.
 */
checkfield :: fn(L : ptr[mut lua_State], key : string, n : i32) -> Result[i32, Thrown] {
    lua_pushstring(L, key)?
    return .Ok(if lua_rawget(L, -n) != LUA_TNIL { 1 } else { 0 })
}

/*
 ** Check that 'arg' either is a table or can behave like one (that is,
 ** has a metatable with the required metamethods).
 */
/**
 * Checks that argument arg is a table, or has a metatable with the metamethods what asks for: __index for TAB_R,
 * __newindex for TAB_W, __len for TAB_L (not needed by a string, which has a length).
 *
 * @param what An OR of TAB_R, TAB_W and TAB_L.
 * @return Leaves the stack as it found it. Raises "bad argument #arg to '...' (table expected, got ...)" otherwise.
 */
checktab :: fn(L : ptr[mut lua_State], arg : i32, what : i32) -> Result[void, Thrown] {
    tp := lua_type(L, arg)
    if tp != LUA_TTABLE {
        // is it not a table?
        n : i32 = 1 // number of elements to pop
        // Upstream: one condition whose ++n run in turn; here each test in order, stopping at the first that fails
        ok := lua_getmetatable(L, arg) != 0 // must have metatable
        if ok && (what & TAB_R) != 0 {
            n += 1
            ok = checkfield(L, "__index", n)? != 0
        }
        if ok && (what & TAB_W) != 0 {
            n += 1
            ok = checkfield(L, "__newindex", n)? != 0
        }
        if ok && (what & TAB_L) != 0 && tp != LUA_TSTRING {
            // strings don't need '__len' to have a length
            n += 1
            ok = checkfield(L, "__len", n)? != 0
        }
        if ok {
            lua_pop(L, n)? // pop metatable and tested metamethods
        }
        else {
            luaL_checktype(L, arg, LUA_TTABLE)? // force an error
        }
    }
    return .Ok
}

/**
 * table.create(nseq [, nrest]): a new empty table with room for nseq sequence elements and nrest others.
 *
 * @return 1 result, the table. Raises "bad argument #1 (or #2) to 'create' (out of range)" for a size that's negative
 *     or above INT_MAX, a type error for a non-integer, or a memory error ("table overflow" past the table's limits).
 */
// Upstream: a lua_CFunction; its type is that function type's
tcreate :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    sizeseq := cast[lua_Unsigned](luaL_checkinteger(L, 1)?)
    sizerest := cast[lua_Unsigned](luaL_optinteger(L, 2, 0)?)
    luaL_argcheck(L, sizeseq <= cast[lua_Unsigned](INT_MAX), 1, "out of range")?
    luaL_argcheck(L, sizerest <= cast[lua_Unsigned](INT_MAX), 2, "out of range")?
    lua_createtable(L, cast[i32](sizeseq), cast[i32](sizerest))?
    return .Ok(1)
}

/**
 * table.insert(t, [pos,] v): v at the end of t, or at pos with the elements from pos on moved up one.
 *
 * @return No results. Raises "wrong number of arguments to 'insert'" unless given 2 or 3 arguments, "bad argument #2
 *     to 'insert' (position out of bounds)" for a pos outside [1, #t + 1], what t's metamethods raise, or "budget
 *     exceeded" when the state's budget hasn't a step left for each element to move (luai_budgetcharge, plan 9.5).
 */
// Upstream: a lua_CFunction; its type is that function type's
tinsert :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    pos : lua_Integer = 0 // where to insert new element
    e := aux_getn(L, 1, TAB_RW)?
    e = cast[lua_Integer](cast[lua_Unsigned](e) + 1) // first empty element; Upstream: luaL_intop(+, e, 1)
    // Upstream: a switch on lua_gettop(L)
    top := lua_gettop(L)
    if top == 2 {
        // called with only 2 arguments
        pos = e // insert new element at the end
    }
    else if top == 3 {
        pos = luaL_checkinteger(L, 2)? // 2nd argument is the position
        // check whether 'pos' is in [1, e]
        luaL_argcheck(L, cast[lua_Unsigned](pos) - 1 < cast[lua_Unsigned](e), 2, "position out of bounds")?
        luai_budgetcharge(L, cast[u64](e - pos))? // Upstream: plan 9.5, a step per element moved up
        i := e
        loop {
            // move up elements
            lua_geti(L, 1, i - 1)?
            lua_seti(L, 1, i)? // t[i] = t[i - 1]
            i -= 1
        }
        while i > pos
    }
    else {
        return luaL_error(L, "wrong number of arguments to 'insert'")
    }
    lua_seti(L, 1, pos)? // t[pos] = v
    return .Ok(0)
}

/**
 * table.remove(t [, pos]): removes t[pos] (pos #t by default), moving the elements after it down one.
 *
 * @return 1 result, the element removed. Raises "bad argument #2 to 'remove' (position out of bounds)" for a pos other
 *     than #t outside [1, #t + 1], what t's metamethods raise, or "budget exceeded" when the state's budget hasn't a
 *     step left for each element to move (luai_budgetcharge, plan 9.5).
 */
// Upstream: a lua_CFunction; its type is that function type's
tremove :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    size := aux_getn(L, 1, TAB_RW)?
    pos := luaL_optinteger(L, 2, size)?
    if pos != size {
        /*
         * validate 'pos' if given
         * check whether 'pos' is in [1, size + 1]
         */
        luaL_argcheck(L, cast[lua_Unsigned](pos) - 1 <= cast[lua_Unsigned](size), 2, "position out of bounds")?
    }
    if pos < size {
        luai_budgetcharge(L, cast[u64](size - pos))? // Upstream: plan 9.5, a step per element moved down
    }
    lua_geti(L, 1, pos)? // result = t[pos]
    loop {
        lua_geti(L, 1, pos + 1)?
        lua_seti(L, 1, pos)? // t[pos] = t[pos + 1]
        pos += 1
    }
    while pos < size
    lua_pushnil(L)
    lua_seti(L, 1, pos)? // remove entry t[pos]
    return .Ok(1)
}

/*
 ** Copy elements (1[f], ..., 1[e]) into (tt[t], tt[t+1], ...). Whenever
 ** possible, copy in increasing order, which is better for rehashing.
 ** "possible" means destination after original range, or smaller
 ** than origin, or copying to another table.
 */
/**
 * table.move(a1, f, e, t [, a2]): a2[t..] = a1[f..e], a2 a1 by default, through metamethods.
 *
 * @return 1 result, a2. Raises "bad argument #3 to 'move' (too many elements to move)" when e - f + 1 overflows,
 *     "bad argument #4 to 'move' (destination wrap around)" when t + (e - f) does, type errors, what the tables'
 *     metamethods raise, or "budget exceeded", before moving anything, when the state's budget hasn't a step left for
 *     each element of the range, empty ones included (luai_budgetcharge, plan 9.5).
 */
// Upstream: a lua_CFunction; its type is that function type's
tmove :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    f := luaL_checkinteger(L, 2)?
    e := luaL_checkinteger(L, 3)?
    t := luaL_checkinteger(L, 4)?
    tt : i32 = if !lua_isnoneornil(L, 5) { 5 } else { 1 } // destination table
    checktab(L, 1, TAB_R)?
    checktab(L, tt, TAB_W)?
    if e >= f {
        // otherwise, nothing to move
        luaL_argcheck(L, f > 0 || e < LUA_MAXINTEGER + f, 3, "too many elements to move")?
        n := e - f + 1 // number of elements to move
        luaL_argcheck(L, t <= LUA_MAXINTEGER - n + 1, 4, "destination wrap around")?
        luai_budgetcharge(L, cast[u64](n))? // Upstream: plan 9.5, a step per element moved
        // Upstream: one condition; lua_compare runs only when the others are false, as C's ||
        forward := t > e || t <= f
        if !forward && tt != 1 {
            forward = lua_compare(L, 1, tt, LUA_OPEQ)? == 0
        }
        if forward {
            i : lua_Integer = 0
            loop {
                lua_geti(L, 1, f + i)?
                lua_seti(L, tt, t + i)?
                i += 1
            }
            while i < n
        }
        else {
            i := n - 1
            loop {
                lua_geti(L, 1, f + i)?
                lua_seti(L, tt, t + i)?
                i -= 1
            }
            while i >= 0
        }
    }
    lua_pushvalue(L, tt) // return destination table
    return .Ok(1)
}

/**
 * Adds t[i] (t argument 1, through metamethods) to b; b's placeholder or box is on top before the call.
 *
 * @return Raises "invalid value (at index i in table for 'concat')" with the value's type when it's neither a string
 *     nor a number, or what t's metamethods raise.
 */
addfield :: fn(L : ptr[mut lua_State], b : ptr[mut luaL_Buffer], i : lua_Integer) -> Result[void, Thrown] {
    lua_geti(L, 1, i)?
    if intrinsics.unlikely(lua_isstring(L, -1) == 0) {
        luaL_error(L, "invalid value (%s) at index %I in table for 'concat'", luaL_typename(L, -1), i)?
    }
    luaL_addvalue(b)?
    return .Ok
}

/**
 * Steps table.concat charges for each element (plan 9.5): one took 15.6 ns ("ab" elements), about 6 steps, beside the
 * bytes the result allocates.
 */
CONCAT_STEPS : u64 : 6

/**
 * table.concat(t [, sep [, i [, j]]]): t[i] .. sep .. ... .. sep .. t[j], i 1 and j #t by default.
 *
 * @return 1 result, the string; "" for an empty range. Raises what addfield raises, a type error, a memory error, or
 *     "budget exceeded" when the state's budget hasn't CONCAT_STEPS left for each element (luai_budgetcharge, plan
 *     9.5).
 */
// Upstream: a lua_CFunction; its type is that function type's
tconcat :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    b : luaL_Buffer = ---
    last := aux_getn(L, 1, TAB_R)?
    lsep : usize = 0
    sep := luaL_optlstring(L, 2, "", &lsep)? or_else ""
    i := luaL_optinteger(L, 3, 1)?
    last = luaL_optinteger(L, 4, last)?
    if i <= last {
        /*
         * Upstream: plan 9.5, CONCAT_STEPS per element; past 2^48 of them (where the product could wrap) the charge
         * stays 2^48 times, more than any budget a host gives (weeks of steps)
         */
        luai_budgetcharge(L, min(l_castS2U(last) - l_castS2U(i) + 1, cast[u64](1) << 48) * CONCAT_STEPS)?
    }
    luaL_buffinit(L, &b)
    loop {
        addfield(L, &b, i)?
        luaL_addlstring(&b, sep, lsep)?
        i += 1
    }
    while i < last
    if i == last {
        // add last value (if interval was not empty)
        addfield(L, &b, i)?
    }
    luaL_pushresult(&b)?
    return .Ok(1)
}

/*
 ** {======================================================
 ** Pack/unpack
 ** =======================================================
 */

/**
 * table.pack(...): a new table with the arguments at 1..n and n, their count, at "n".
 *
 * @return 1 result, the table. Raises a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
tpack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L) // number of elements to pack
    lua_createtable(L, n, 1)? // create result table
    lua_insert(L, 1) // put it at index 1
    i := n
    loop {
        // assign elements
        lua_seti(L, 1, cast[lua_Integer](i))?
        i -= 1
    }
    while i >= 1
    lua_pushinteger(L, cast[lua_Integer](n))
    lua_setfield(L, 1, "n")? // t.n = number of elements
    return .Ok(1) // return table
}

/**
 * table.unpack(t [, i [, j]]): t[i], ..., t[j], through metamethods; i 1 and j #t by default.
 *
 * @return j - i + 1 results, none when i > j. Raises "too many results to unpack" when they're INT_MAX or more or
 *     the stack can't hold them, what t's metamethods raise, or "budget exceeded" when the state's budget hasn't a step
 *     left for each (luai_budgetcharge, plan 9.5).
 */
// Upstream: a lua_CFunction; its type is that function type's
tunpack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    len := aux_getn(L, 1, TAB_R)?
    i := luaL_optinteger(L, 2, 1)?
    // Upstream: luaL_opt(L, luaL_checkinteger, 3, len)
    e := if lua_isnoneornil(L, 3) { len } else { luaL_checkinteger(L, 3)? }
    if i > e {
        return .Ok(0) // empty range
    }
    n := l_castS2U(e) - l_castS2U(i) // number of elements minus 1
    // Upstream: one condition, ++n inside it; lua_checkstack runs only when n is small enough, as C's ||
    toomany := n >= cast[lua_Unsigned](INT_MAX)
    if !toomany {
        n += 1
        toomany = lua_checkstack(L, cast[i32](n))? == 0
    }
    if intrinsics.unlikely(toomany) {
        return luaL_error(L, "too many results to unpack")
    }
    luai_budgetcharge(L, n)? // Upstream: plan 9.5, a step per element
    loop {
        // push arg[i..e - 1] (to avoid overflows)
        lua_geti(L, 1, i)?
        i += 1
    }
    while i < e
    lua_geti(L, 1, e)? // push last element
    return .Ok(cast[i32](n))
}

/* }====================================================== */

/*
 ** {======================================================
 ** Quicksort
 ** (based on 'Algorithms in MODULA-3', Robert Sedgewick;
 **  Addison-Wesley, 1993.)
 ** =======================================================
 */

/*
 ** Type for array indices. These indices are always limited by INT_MAX,
 ** so it is safe to cast them to lua_Integer even for Lua 32 bits.
 */
IdxT :: alias u32

/* Versions of lua_seti/lua_geti specialized for IdxT */

/** lua_geti with an IdxT index (geti). */
geti :: fn(L : ptr[mut lua_State], idt : i32, idx : IdxT) -> Result[i32, Thrown] {
    return lua_geti(L, idt, l_castU2S(cast[lua_Unsigned](idx)))
}

/** lua_seti with an IdxT index (seti). */
seti :: fn(L : ptr[mut lua_State], idt : i32, idx : IdxT) -> Result[void, Thrown] {
    return lua_seti(L, idt, l_castU2S(cast[lua_Unsigned](idx)))
}

/*
 ** Produce a "random" 'unsigned int' to randomize pivot choice. This
 ** macro is used only when 'sort' detects a big imbalance in the result
 ** of a partition. (If you don't want/need this "randomness", ~0 is a
 ** good choice.)
 */
/** A "random" value for choosePivot (l_randomizePivot): luaL_makeseed's. */
l_randomizePivot :: fn(L : ptr[mut lua_State]) -> u32 {
    return luaL_makeseed(L)
}

/* arrays larger than 'RANLIMIT' may use randomized pivots */
RANLIMIT : u32 : 100

/**
 * Pops the top two values into t[i] and t[j] (t argument 1): the top into t[i], the one below into t[j].
 *
 * @return Raises what t's __newindex raises.
 */
set2 :: fn(L : ptr[mut lua_State], i : IdxT, j : IdxT) -> Result[void, Thrown] {
    seti(L, 1, i)?
    seti(L, 1, j)?
    return .Ok
}

/*
 ** Return true iff value at stack index 'a' is less than the value at
 ** index 'b' (according to the order of the sort).
 */
/**
 * Steps of the budget (plan 9.5) table.sort charges for each comparison, a step being about an instruction's time:
 * a comparison with '<' and the moves around it took 15 to 18 ns (-O2, lua_assert off, x86-64; a million integers,
 * floats or short strings), about 4 steps. An order function's own instructions are charged as they run.
 */
SORT_COMP_STEPS : u32 : 4

/**
 * Whether the value at a (a negative index) sorts before the one at b: '<' with metamethods with no order function
 * (argument 2 nil), or the order function's result as a boolean.
 *
 * Each comparison is SORT_COMP_STEPS of the state's budget: every LUAI_BUDGETSTEP of them, counted in steps (the
 * sort's own count, from 0), charge it with luai_budgetcheck; sort charges what's left at its end.
 *
 * Upstream: plan 9.5; upstream's sort_comp has no steps and no budget.
 *
 * @return 1 or 0. Raises "budget exceeded" once the state's budget is spent, or what '<' or the order function raises.
 */
sort_comp :: fn(L : ptr[mut lua_State], a : i32, b : i32, steps : ptr[mut u32]) -> Result[i32, Thrown] {
    // Upstream: plan 9.5
    steps^ += SORT_COMP_STEPS
    if intrinsics.unlikely(steps^ >= cast[u32](LUAI_BUDGETSTEP)) {
        steps^ = 0
        luai_budgetcheck(L)?
    }
    if lua_isnil(L, 2) {
        // no function?
        return lua_compare(L, a, b, LUA_OPLT) // a < b
    }
    else {
        // function
        lua_pushvalue(L, 2) // push function
        lua_pushvalue(L, a - 1) // -1 to compensate function
        lua_pushvalue(L, b - 2) // -2 to compensate function and 'a'
        lua_call(L, 2, 1)? // call function
        res := lua_toboolean(L, -1) // get result
        lua_pop(L, 1)? // pop result
        return .Ok(res)
    }
}

/*
 ** Does the partition: Pivot P is at the top of the stack.
 ** precondition: a[lo] <= P == a[up-1] <= a[up],
 ** so it only needs to do the partition from lo + 1 to up - 2.
 ** Pos-condition: a[lo .. i - 1] <= a[i] == P <= a[i + 1 .. up]
 ** returns 'i'.
 */
/**
 * Partitions t[lo..up] (t argument 1) around the pivot on top of the stack, which it pops.
 *
 * @return The pivot's final index. Raises "invalid order function for sorting" when the order is inconsistent (an
 *     index would leave the range), or what the comparisons raise.
 * Upstream: plan 9.5; steps is the sort's count for the budget (sort_comp).
 */
partition :: fn(L : ptr[mut lua_State], lo : IdxT, up : IdxT, steps : ptr[mut u32]) -> Result[IdxT, Thrown] {
    i := lo // will be incremented before first use
    j := up - 1 // will be decremented before first use
    // loop invariant: a[lo .. i] <= P <= a[j .. up]
    loop {
        // next loop: repeat ++i while a[i] < P
        loop {
            i += 1
            geti(L, 1, i)?
            if sort_comp(L, -1, -2, steps)? == 0 {
                break
            }
            if intrinsics.unlikely(i == up - 1) {
                // a[up - 1] < P == a[up - 1]
                luaL_error(L, "invalid order function for sorting")?
            }
            lua_pop(L, 1)? // remove a[i]
        }
        /*
         * after the loop, a[i] >= P and a[lo .. i - 1] < P  (a)
         * next loop: repeat --j while P < a[j]
         */
        loop {
            j -= 1
            geti(L, 1, j)?
            if sort_comp(L, -3, -1, steps)? == 0 {
                break
            }
            if intrinsics.unlikely(j < i) {
                // j <= i - 1 and a[j] > P, contradicts (a)
                luaL_error(L, "invalid order function for sorting")?
            }
            lua_pop(L, 1)? // remove a[j]
        }
        // after the loop, a[j] <= P and a[j + 1 .. up] >= P
        if j < i {
            /*
             * no elements out of place?
             * a[lo .. i - 1] <= P <= a[j + 1 .. i .. up]
             */
            lua_pop(L, 1)? // pop a[j]
            // swap pivot (a[up - 1]) with a[i] to satisfy pos-condition
            set2(L, up - 1, i)?
            return .Ok(i)
        }
        // otherwise, swap a[i] - a[j] to restore invariant and repeat
        set2(L, i, j)?
    }
}

/*
 ** Choose an element in the middle (2nd-3th quarters) of [lo,up]
 ** "randomized" by 'rnd'
 */
/** An index in [lo + (up - lo) / 4, up - (up - lo) / 4], picked by rnd; up - lo is at least RANLIMIT. */
choosePivot :: fn(lo : IdxT, up : IdxT, rnd : u32) -> IdxT {
    r4 := (up - lo) / 4 // range/4
    p := (rnd ~ lo ~ up) % (r4 * 2) + (lo + r4)
    lua_assert(lo + r4 <= p && p <= up - r4)
    return p
}

/*
 ** Quicksort algorithm (recursive function)
 */
/**
 * Sorts t[lo..up] (t argument 1) in place, recursing into the smaller part of each partition.
 *
 * @param lo_ The first index, from 1.
 * @param up_ The last index; nothing is done unless lo_ < up_.
 * @param rnd_ 0 to take the middle as the pivot, else the value choosePivot randomizes with.
 * @param steps The sort's count of comparisons for the budget (sort_comp). Upstream: plan 9.5; not a parameter there.
 * @return Raises what partition or the comparisons raise.
 */
auxsort :: fn(
    L : ptr[mut lua_State],
    lo_ : IdxT,
    up_ : IdxT,
    rnd_ : u32,
    steps : ptr[mut u32]
) -> Result[void, Thrown] {
    lo := lo_
    up := up_
    rnd := rnd_
    loop {
        // loop for tail recursion
        p : IdxT = 0 // Pivot index
        n : IdxT = 0 // to be used later
        // sort elements 'lo', 'p', and 'up'
        geti(L, 1, lo)?
        geti(L, 1, up)?
        if sort_comp(L, -1, -2, steps)? != 0 {
            // a[up] < a[lo]?
            set2(L, lo, up)? // swap a[lo] - a[up]
        }
        else {
            lua_pop(L, 2)? // remove both values
        }
        if up - lo == 1 {
            // only 2 elements?
            return .Ok // already sorted
        }
        if up - lo < RANLIMIT || rnd == 0 {
            // small interval or no randomize?
            p = (lo + up) / 2 // middle element is a good pivot
        }
        else {
            // for larger intervals, it is worth a random pivot
            p = choosePivot(lo, up, rnd)
        }
        geti(L, 1, p)?
        geti(L, 1, lo)?
        if sort_comp(L, -2, -1, steps)? != 0 {
            // a[p] < a[lo]?
            set2(L, p, lo)? // swap a[p] - a[lo]
        }
        else {
            lua_pop(L, 1)? // remove a[lo]
            geti(L, 1, up)?
            if sort_comp(L, -1, -2, steps)? != 0 {
                // a[up] < a[p]?
                set2(L, p, up)? // swap a[up] - a[p]
            }
            else {
                lua_pop(L, 2)?
            }
        }
        if up - lo == 2 {
            // only 3 elements?
            return .Ok // already sorted
        }
        geti(L, 1, p)? // get middle element (Pivot)
        lua_pushvalue(L, -1) // push Pivot
        geti(L, 1, up - 1)? // push a[up - 1]
        set2(L, p, up - 1)? // swap Pivot (a[p]) with a[up - 1]
        p = partition(L, lo, up, steps)?
        // a[lo .. p - 1] <= a[p] == P <= a[p + 1 .. up]
        if p - lo < up - p {
            // lower interval is smaller?
            auxsort(L, lo, p - 1, rnd, steps)? // call recursively for lower interval
            n = p - lo // size of smaller interval
            lo = p + 1 // tail call for [p + 1 .. up] (upper interval)
        }
        else {
            auxsort(L, p + 1, up, rnd, steps)? // call recursively for upper interval
            n = up - p // size of smaller interval
            up = p - 1 // tail call for [lo .. p - 1]  (lower interval)
        }
        if (up - lo) / 128 > n {
            // partition too imbalanced?
            rnd = l_randomizePivot(L) // try a new randomization
        }
    }
    while lo < up // tail call auxsort(L, lo, up, rnd)
    return .Ok
}

/**
 * table.sort(t [, comp]): sorts t[1..#t] in place, by comp(a, b) (a before b) or '<'; not stable.
 *
 * @return No results. Raises "bad argument #1 to 'sort' (array too big)" for #t INT_MAX or more, a type error when
 *     comp isn't a function, "invalid order function for sorting", "budget exceeded" once the state's budget is spent
 *     (a check every LUAI_BUDGETSTEP comparisons and one at the end for the rest, plan 9.5), or what comp or '<'
 *     raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
sort :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := aux_getn(L, 1, TAB_RW)?
    if n > 1 {
        // non-trivial interval?
        luaL_argcheck(L, n < cast[lua_Integer](INT_MAX), 1, "array too big")?
        if !lua_isnoneornil(L, 2) {
            // is there a 2nd argument?
            luaL_checktype(L, 2, LUA_TFUNCTION)? // must be a function
        }
        lua_settop(L, 2)? // make sure there are two arguments
        steps : u32 = 0 // Upstream: plan 9.5, the comparisons' steps since the budget was last charged
        auxsort(L, 1, cast[IdxT](n), 0, &steps)?
        luai_budgetcharge(L, cast[u64](steps))? // Upstream: an addition (plan 9.5), the comparisons not yet charged
    }
    return .Ok(0)
}

/* }====================================================== */

/** The table library's functions. */
tab_funcs :: luaL_Reg.[
    .{name = "concat", func = tconcat},
    .{name = "create", func = tcreate},
    .{name = "insert", func = tinsert},
    .{name = "pack", func = tpack},
    .{name = "unpack", func = tunpack},
    .{name = "remove", func = tremove},
    .{name = "move", func = tmove},
    .{name = "sort", func = sort}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/**
 * Opens the table library: a new table of tab_funcs.
 *
 * @return 1 result, the library's table. Raises a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_table :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, tab_funcs)?
    return .Ok(1)
}
