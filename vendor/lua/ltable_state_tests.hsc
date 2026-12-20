package lua

import compiler from "base:compiler"
import testing from "std:testing"

/*
 * Tests of ltable.hsc that need a state from lua_newstate (agent state's lstate): ltable_tests.hsc's table checks again
 * on a real state, string keys made by lstring (short, long, and the same text from two strings), and the errors,
 * caught by luaD_rawrunprotected. The errors need ldebug's luaG_runerror, which may still be a stub after L1.
 *
 * new_test_state is the one place that knows lua_newstate's signature.
 *
 * They're tagged TABLE_NEEDS_STATE, left out by default till lstate is merged: a stub ends the whole run. Run them with
 * --test-tags=+table_needs_state, and drop the tag once they pass.
 */

/** The tag of the tests that need lua_newstate. */
TABLE_NEEDS_STATE :: testing.Tag.{name = "table_needs_state", by_default = .Excluded}

/** upstream's realloc contract over the context's allocator, for lua_newstate's lua_Alloc. */
table_test_alloc :: fn(ud : rawptr, block : rawptr, osize : usize, nsize : usize) -> rawptr {
    old_size :: if block == null { 0 } else { osize }
    memory, error :: context.allocator.function(context.allocator.data, nsize, LUAI_ALIGN, block, old_size)
    if error is_some || nsize == 0 {
        return null
    }
    return cast[rawptr](memory.data)
}

/** A new state, or null with a failure recorded. */
new_test_state :: fn(t : ptr[mut testing.T]) -> ptr[mut lua_State]? {
    result := lua_newstate(table_test_alloc, null, 0x2545F491)
    match compiler.take(&result) {
        case Ok(L) => return L
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, "lua_newstate raised")
            return null
        }
    }
}

/** Closes L, recording a failure if that raises. */
close_test_state :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) {
    no_raise(t, lua_close(L), "lua_close raised")
}

empty_tables_have_nothing_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_empty_table(t, L)
}

sequences_go_to_the_array_part_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(
    t : ptr[mut testing.T]
) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_sequence(t, L)
}

other_keys_go_to_the_hash_part_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(
    t : ptr[mut testing.T]
) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_hash_keys(t, L)
}

float_keys_are_normalized_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_float_keys(t, L)
}

borders_are_found_in_both_parts_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(
    t : ptr[mut testing.T]
) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_borders(t, L)
}

resizing_keeps_every_entry_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_resize(t, L)
}

hash_parts_survive_churn_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_hash_churn(t, L)
}

presets_and_finishes_in_a_state #test #tags(TABLE_NEEDS_STATE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: new_test_state(t) or_return .Ok
    defer close_test_state(t, L)
    return check_pset(t, L)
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
string_keys_are_found #test #tags(TABLE_NEEDS_STATE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
    luaH_free(L, h)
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
bad_keys_raise_errors #test #tags(TABLE_NEEDS_STATE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
    luaH_free(L, h)
    return .Ok
}
