package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of lmem.hsc: growing and shrinking vectors, their limit, and the accounting of what they hold, with upstream's
 * behavior as the expectation.
 */

/** A vector of i64s and its size, which luaM_growvector and luaM_shrinkvector keep equal to its count. */
TestVector :: struct {
    v : mut i64[],
    size : i32,
}

/** Grows the TestVector ud points to past its limit of 6, one element at a time, under luaD_rawrunprotected. */
grow_past_six :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    vector := cast[ptr[mut TestVector]](ud)
    for i in 0..<10 {
        luaM_growvector(L, &vector.v, cast[i32](i), &vector.size, 6, "things")?
        // Bounds: luaM_growvector made room for element i
        if cast[usize](i) >= vector.v.count {
            abort_state("luaM_growvector left no room for the element")
        }
        vector.v[i] = cast[i64](i)
    }
    return .Ok
}

/*
 * Upstream's luaM_growaux_: from 0 it grows to MINSIZEARRAY (4), then, unable to double past half the limit, to the
 * limit (6); one more raises "too many things (limit is 6)", leaving the vector as it was.
 */
grows_a_vector_to_its_limit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    before := gettotalbytes(g)
    vector := runtime.new(TestVector)
    defer runtime.free(vector)
    testing.expect_eq(t, luaD_rawrunprotected(L, grow_past_six, cast[rawptr](vector)), LUA_ERRRUN, "an error")
    testing.expect_eq(t, vector.size, 6, "grown to the limit")
    testing.expect_eq(t, vector.v.count, 6, "the view too")
    for element, i in vector.v {
        testing.expect_eq(t, element, cast[i64](i), "each element set before the error kept")
    }
    errobj := s2v(L, L.top.p - 1)
    testing.require(t, ttisstring(errobj), "the error message on the top")?
    msg := tsvalue(errobj)
    testing.expect_eq(t, getstring(msg), "too many things (limit is 6)", "upstream's message")
    testing.expect_eq(
        t,
        gettotalbytes(g) - before,
        cast[l_mem](6 * size_of(i64)) + objsize(obj2gco(msg)),
        "the state holds the vector and the message"
    )
    L.top.p -= 1
    luaM_freearray(L, vector.v)
    close_counted(t, counted)
    return .Ok
}

/* Upstream: past MINSIZEARRAY and well under the limit, a vector doubles. */
doubles_a_vector #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    vector := runtime.new(TestVector)
    defer runtime.free(vector)
    sizes :: i32.[4, 4, 4, 4, 8, 8, 8, 8, 16]
    for size, i in sizes {
        test_done(luaM_growvector(L, &vector.v, cast[i32](i), &vector.size, 1000, "things"))
        testing.expect_eq(t, vector.size, size, "the size for one more element")
        testing.expect_eq(t, vector.v.count, cast[usize](size), "the view's count, the same")
    }
    luaM_freearray(L, vector.v)
    close_counted(t, counted)
    return .Ok
}

/** Grows the TestVector ud points to so that its element 4 fits, under luaD_rawrunprotected. */
grow_to_five :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    vector := cast[ptr[mut TestVector]](ud)
    luaM_growvector(L, &vector.v, 4, &vector.size, 1000, "things")?
    return .Ok
}

/* Upstream: a failed reallocation raises LUA_ERRMEM, and the size is updated only once everything else worked. */
keeps_a_vector_when_growing_fails #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    vector := runtime.new(TestVector)
    defer runtime.free(vector)
    test_done(luaM_growvector(L, &vector.v, 0, &vector.size, 1000, "things"))
    testing.require_eq(t, vector.size, 4, "MINSIZEARRAY to start")?
    for &element, i in vector.v {
        element^ = cast[i64](i * 11)
    }
    before := gettotalbytes(G(L))
    stop_emergency_gc(L) // the one failure is final
    counted.failing.fail_at = counted.failing.allocations + 1
    testing.expect_eq(t, luaD_rawrunprotected(L, grow_to_five, cast[rawptr](vector)), LUA_ERRMEM, "a memory error")
    testing.expect_eq(t, vector.size, 4, "the size as it was")
    testing.expect_eq(t, vector.v.count, 4, "the view as it was")
    for element, i in vector.v {
        testing.expect_eq(t, element, cast[i64](i * 11), "its elements too")
    }
    testing.expect_eq(t, gettotalbytes(G(L)), before, "nothing more counted")
    luaM_freearray(L, vector.v)
    close_counted(t, counted)
    return .Ok
}

/* Upstream's luaM_shrinkvector: the first final_n elements kept, the size and the accounting down to them. */
shrinks_a_vector #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    vector := runtime.new(TestVector)
    defer runtime.free(vector)
    for i in 0..<6 {
        test_done(luaM_growvector(L, &vector.v, cast[i32](i), &vector.size, 1000, "things"))
    }
    for &element, i in vector.v {
        element^ = cast[i64](i * 10)
    }
    testing.require_eq(t, vector.size, 8, "grown to 8")?
    before := gettotalbytes(G(L))
    test_done(luaM_shrinkvector(L, &vector.v, &vector.size, 3))
    testing.expect_eq(t, vector.size, 3, "the size shrunk")
    testing.expect_eq(t, vector.v.count, 3, "the view too")
    for element, i in vector.v {
        testing.expect_eq(t, element, cast[i64](i * 10), "the first elements kept")
    }
    testing.expect_eq(t, before - gettotalbytes(G(L)), cast[l_mem](5 * size_of(i64)), "five elements fewer held")
    test_done(luaM_shrinkvector(L, &vector.v, &vector.size, 0))
    testing.expect_eq(t, vector.size, 0, "shrunk to nothing")
    testing.expect_eq(t, vector.v.count, 0, "an empty view")
    testing.expect_eq(t, before - gettotalbytes(G(L)), cast[l_mem](8 * size_of(i64)), "and none held")
    close_counted(t, counted)
    return .Ok
}
