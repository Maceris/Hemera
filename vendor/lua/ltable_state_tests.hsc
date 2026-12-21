package lua

import compiler from "base:compiler"
import testing from "std:testing"

/*
 * Tests of ltable.hsc that need a state from lua_newstate (agent state's lstate): ltable_tests.hsc's table checks again
 * on a real state, string keys made by lstring (short, long, and the same text from two strings), and the errors,
 * caught by luaD_rawrunprotected.
 *
 * new_test_state is the one place that knows lua_newstate's signature.
 */

/** A new state over the context's allocator, or null with a failure recorded. */
new_test_state :: fn(t : ptr[mut testing.T]) -> ptr[mut lua_State]? {
    L := lua_newstate(context.allocator, 0x2545F491)
    if L is_none {
        testing.fail(t, "lua_newstate found no memory")
        return null
    }
    /*
     * The tests keep tables and strings nowhere the collector looks, so it mustn't run: making an error message can
     * step it
     */
    G(bit_cast[ptr[mut lua_State]](L)).gcstp = GCSTPUSR
    return L
}

/** Closes L's state. */
close_test_state :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) {
    lua_close(L)
}

empty_tables_have_nothing_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_empty_table(t, L)
}

sequences_go_to_the_array_part_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_sequence(t, L)
}

other_keys_go_to_the_hash_part_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_hash_keys(t, L)
}

float_keys_are_normalized_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_float_keys(t, L)
}

borders_are_found_in_both_parts_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_borders(t, L)
}

resizing_keeps_every_entry_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_resize(t, L)
}

hash_parts_survive_churn_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_hash_churn(t, L)
}

presets_and_finishes_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_pset(t, L)
}

borders_are_searched_in_the_hash_part_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_hash_search(t, L)
}

border_search_reaches_maxinteger_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_hash_search_max(t, L)
}

shrinking_into_a_used_hash_part_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_shrink_into_used_hash(t, L)
}

finishset_takes_every_code_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_finishset_codes(t, L)
}

psetshortstr_leaves_barriers_to_the_caller_in_a_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_psetshortstr_barrier(t, L)
}

/** A string made by lstring, or null with a failure recorded. */
new_test_string :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State], text : string) -> ptr[mut TString]? {
    result := luaS_newlstr(L, text, text.count)
    match compiler.take(&result) {
        case Ok(ts) => return ts
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, "luaS_newlstr raised")
            return null
        }
    }
}

/**
 * Short strings are found by identity, long ones by their bytes: a second long string of the same text finds the key.
 */
string_keys_are_found #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    h :: new_table(t, L) or_return .Ok
    names :: string.["x", "y", "name", "__index", "a somewhat longer short string"]
    for text, i in names {
        ts :: new_test_string(t, L, text) or_return .Ok
        key : TValue
        setsvalue(L, &key, ts)
        set_key(t, L, h, &key, cast[lua_Integer](i))
    }
    for text, i in names {
        ts :: new_test_string(t, L, text) or_return .Ok
        res : TValue
        testing.expect_eq(t, luaH_getshortstr(h, ts, &res), LUA_VNUMINT, "an interned short string finds its key")
        testing.expect_eq(t, res.value_.i, cast[lua_Integer](i), "with its value")
    }
    long_text :: "a long string, past LUAI_MAXSHORTLEN's forty bytes, so it isn't interned"
    first :: new_test_string(t, L, long_text) or_return .Ok
    second :: new_test_string(t, L, long_text) or_return .Ok
    testing.expect(t, first != second, "two long strings of one text are two objects")
    key : TValue
    setsvalue(L, &key, first)
    set_key(t, L, h, &key, 77)
    res : TValue
    testing.expect_eq(t, luaH_getstr(h, second, &res), LUA_VNUMINT, "the second finds the first's key, by its bytes")
    testing.expect_eq(t, res.value_.i, 77, "and its value")
    testing.expect_eq(t, count_entries(t, L, h), 6, "next finds the 6 string keys")
    free_table(L, h)
    return .Ok
}

TableErrorCase :: struct {
    h : ptr[mut Table],
    key : TValue,
}

/** Sets h[key] = true, for a protected call. */
set_true_protected :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c :: cast[ptr[mut TableErrorCase]](ud)
    v : TValue
    setbtvalue(&v)
    return luaH_set(L, c.h, &c.key, &v)
}

/** Takes the entry after key, for a protected call. */
next_protected :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c :: cast[ptr[mut TableErrorCase]](ud)
    slot :: L.top.p
    setobj2s(L, slot, &c.key)
    luaH_next(L, c.h, slot)?
    return .Ok
}

/** Whether the error object on L's top is a string of text. */
error_message_is :: fn(L : ptr[mut lua_State], text : string) -> bool {
    o :: s2v(L, L.top.p - 1)
    if !ttisstring(o) {
        return false
    }
    bytes :: getstr(tsvalue(o))
    expected :: string_bytes(text)
    if bytes.count != expected.count {
        return false
    }
    for b, i in bytes {
        if b != expected[i] {
            return false
        }
    }
    return true
}

/** A nil key, a NaN key and a key the table doesn't have for next raise upstream's errors. */
bad_keys_raise_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    h :: new_table(t, L) or_return .Ok
    c : TableErrorCase
    c.h = h
    setnilvalue(&c.key)
    testing.expect_eq(t, luaD_rawrunprotected(L, set_true_protected, &c), LUA_ERRRUN, "t[nil] = true raises")
    testing.expect(t, error_message_is(L, "table index is nil"), "\"table index is nil\"")
    L.top.p -= 1
    setfltvalue(&c.key, (1e308 * 10.0) - (1e308 * 10.0))
    testing.expect_eq(t, luaD_rawrunprotected(L, set_true_protected, &c), LUA_ERRRUN, "t[0/0] = true raises")
    testing.expect(t, error_message_is(L, "table index is NaN"), "\"table index is NaN\"")
    L.top.p -= 1
    setivalue(&c.key, 12345)
    testing.expect_eq(t, luaD_rawrunprotected(L, next_protected, &c), LUA_ERRRUN, "next(t, 12345) raises")
    testing.expect(t, error_message_is(L, "invalid key to 'next'"), "\"invalid key to 'next'\"")
    L.top.p -= 1
    testing.expect(t, isdummy(h), "nothing was inserted")
    free_table(L, h)
    return .Ok
}
