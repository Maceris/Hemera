package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of lstring.hsc: hashing, interning, short and long strings, the string table's growth, userdata and external
 * strings, with upstream's behavior as the expectation.
 */

/* Upstream's luaS_hash: h = seed ^ l, then for each byte from the last, h ^= (h << 5) + (h >> 2) + byte. */
hashes_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, luaS_hash(string_bytes(""), 0, 0x1234), cast[u32](0x1234), "the empty string's is the seed")
    // "a", seed 0: h = 1; h ^= 32 + 0 + 97 = 129, so 1 ^ 129 = 128
    testing.expect_eq(t, luaS_hash(string_bytes("a"), 1, 0), cast[u32](128), "one byte, worked by hand")
    // "ab", seed 0: h = 2; 'b': 2 ^ (64 + 0 + 98) = 160; 'a': 160 ^ (5120 + 40 + 97) = 160 ^ 5257 = 5161
    testing.expect_eq(t, luaS_hash(string_bytes("ab"), 2, 0), cast[u32](5161), "the bytes from the last")
    testing.expect_eq(t, luaS_hash(string_bytes("abc"), 2, 0), cast[u32](5161), "only the first l bytes")
    testing.expect_ne(t, luaS_hash(string_bytes("ab"), 2, 1), cast[u32](5161), "the seed changes it")
    // the arithmetic wraps: a long run of 0xFF bytes doesn't trap
    bytes : u8[200]
    for i in 0..<bytes.count {
        bytes[i] = 0xFF
    }
    _ = luaS_hash(bytes, bytes.count, 0xFFFF_FFFF)
    return .Ok
}

interns_short_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    nuse := G(L).strt.nuse
    a := test_ok(luaS_newlstr(L, "hello", 5))
    b := test_ok(luaS_newlstr(L, "hello world", 5))
    testing.expect(t, a == b, "the same bytes give the same string")
    testing.expect_eq(t, G(L).strt.nuse, nuse + 1, "one string added to the table")
    testing.expect_eq(t, a.tt, LUA_VSHRSTR, "a short string")
    testing.expect_eq(t, tsslen(a), 5, "of five bytes")
    testing.expect_eq(t, getstring(a), "hello", "its bytes")
    testing.expect_eq(t, cast[ptr[u8]](cast[rawptr](a.contents.data) + 5)^, 0, "a '\\0' after them, as upstream")
    testing.expect_eq(t, a.hash, luaS_hash(string_bytes("hello"), 5, G(L).seed), "hashed with the state's seed")
    c := test_ok(luaS_newlstr(L, "hellO", 5))
    testing.expect(t, c != a, "other bytes, another string")
    testing.expect(t, eqshrstr(a, b) && !eqshrstr(a, c), "short strings are equal when they're the same object")
    empty := test_ok(luaS_newlstr(L, "", 0))
    testing.expect_eq(t, tsslen(empty), 0, "the empty string")
    testing.expect(t, empty == test_ok(luaS_new(L, "")), "interned too")
    close_counted(t, counted)
    return .Ok
}

/*
 * Upstream: a string of up to LUAI_MAXSHORTLEN bytes is short and interned; one longer is a new long string each time.
 */
splits_short_and_long_at_the_limit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    text := "0123456789012345678901234567890123456789XY" // 42 bytes
    short := test_ok(luaS_newlstr(L, text, LUAI_MAXSHORTLEN))
    testing.expect_eq(t, short.tt, LUA_VSHRSTR, "LUAI_MAXSHORTLEN bytes is short")
    testing.expect(t, short == test_ok(luaS_newlstr(L, text, LUAI_MAXSHORTLEN)), "and interned")
    before := gettotalbytes(G(L))
    long1 := test_ok(luaS_newlstr(L, text, LUAI_MAXSHORTLEN + 1))
    testing.expect_eq(t, gettotalbytes(G(L)) - before, cast[l_mem](luaS_sizelngstr(41, LSTRREG)), "its size")
    long2 := test_ok(luaS_newlstr(L, text, LUAI_MAXSHORTLEN + 1))
    testing.expect_eq(t, long1.tt, LUA_VLNGSTR, "one byte more is long")
    testing.expect_eq(t, long1.shrlen, LSTRREG, "a regular long string")
    testing.expect_eq(t, tsslen(long1), cast[usize](LUAI_MAXSHORTLEN + 1), "of its length")
    testing.expect(t, long1 != long2, "long strings aren't interned")
    testing.expect_eq(t, luaS_eqstr(long1, long2), 1, "but have equal bytes")
    testing.expect_eq(t, luaS_eqstr(long1, short), 0, "unlike a shorter one")
    testing.expect_eq(t, getstring(long1), "0123456789012345678901234567890123456789X", "its bytes")
    testing.expect_eq(t, cast[ptr[u8]](cast[rawptr](long1.contents.data) + 41)^, 0, "and the '\\0' after them")
    // a long string's hash waits until it's asked for
    testing.expect_eq(t, long1.extra, 0, "no hash yet")
    testing.expect_eq(t, long1.hash, G(L).seed, "its hash field holds the seed")
    h := luaS_hashlongstr(long1)
    testing.expect_eq(t, long1.extra, 1, "now it has its hash")
    testing.expect_eq(t, h, luaS_hash(string_bytes(text), 41, G(L).seed), "the bytes' hash with the seed")
    testing.expect_eq(t, luaS_hashlongstr(long1), h, "the same when asked again")
    // normalizing: a long string stays, a short external one is interned
    testing.expect(t, test_ok(luaS_normstr(L, long1)) == long1, "a long string is kept")
    close_counted(t, counted)
    return .Ok
}

/* Upstream: the table doubles when a new string would make nuse pass size, and every string stays findable. */
grows_the_string_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    tb := &G(L).strt
    testing.require_eq(t, tb.size, MINSTRTABSIZE, "the starting size")?
    names : Optional[ptr[mut TString]][300]
    text : u8[3]
    for i in 0..<names.count {
        text[0] = cast[u8](97 + i % 26)
        text[1] = cast[u8](97 + i / 26 % 26)
        text[2] = '#'
        names[i] = test_ok(luaS_newlstr(L, string_of(&text[0], 3), 3))
    }
    testing.expect_eq(t, tb.size, 512, "doubled twice past 128 and 256 strings")
    testing.expect(t, tb.nuse <= tb.size, "never more strings than buckets after growing")
    testing.expect_eq(t, tb.hash.count, cast[usize](tb.size), "the view's count is the size")
    for i in 0..<names.count {
        text[0] = cast[u8](97 + i % 26)
        text[1] = cast[u8](97 + i / 26 % 26)
        text[2] = '#'
        again := test_ok(luaS_newlstr(L, string_of(&text[0], 3), 3))
        testing.expect(t, names[i] == again, "each string is found again after the resizes")
    }
    // shrinking keeps every string too
    nuse := tb.nuse
    test_done(luaS_resize(L, 256))
    testing.expect_eq(t, tb.size, 256, "shrunk")
    testing.expect_eq(t, tb.nuse, nuse, "with the same strings")
    for i in 0..<names.count {
        text[0] = cast[u8](97 + i % 26)
        text[1] = cast[u8](97 + i / 26 % 26)
        text[2] = '#'
        testing.expect(t, names[i] == test_ok(luaS_newlstr(L, string_of(&text[0], 3), 3)), "found after shrinking")
    }
    close_counted(t, counted)
    return .Ok
}

/*
 * Upstream: luaS_resize keeps the table as it was when the reallocation fails. The failed shrink runs with emergency
 * collections allowed, which luaS_resize stops for a shrink (upstream's would crash freeing strings mid-rehash); the
 * failed growth runs with them stopped, since one would make the allocation good.
 */
keeps_the_table_when_resizing_fails #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    tb := &G(L).strt
    a := test_ok(luaS_newlstr(L, "kept", 4))
    counted.failing.fail_at = counted.failing.allocations + 1
    test_done(luaS_resize(L, 64))
    testing.expect_eq(t, tb.size, MINSTRTABSIZE, "a failed shrink keeps the size")
    testing.expect(t, a == test_ok(luaS_newlstr(L, "kept", 4)), "and the strings where they were")
    stop_emergency_gc(L) // the one failure is final
    counted.failing.fail_at = counted.failing.allocations + 1
    test_done(luaS_resize(L, 1024))
    testing.expect_eq(t, tb.size, MINSTRTABSIZE, "a failed growth too")
    testing.expect(t, a == test_ok(luaS_newlstr(L, "kept", 4)), "with the strings findable")
    close_counted(t, counted)
    return .Ok
}

/* The API string cache: keyed by the text's address, with a hit giving the cached string. */
caches_by_address #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    text := "cached text, long enough to be a long string here"
    row := cast[usize](point2uint(text.data)) % G(L).strcache.count // Hemera: STRCACHE_N (lstring.hsc's luaS_new)
    old := G(L).strcache[row][0]
    first := test_ok(luaS_new(L, text))
    testing.expect_eq(t, first.tt, LUA_VLNGSTR, "a long string")
    testing.expect(t, test_ok(luaS_new(L, text)) == first, "the cache gives the same long string again")
    testing.expect(t, G(L).strcache[row][0] == first, "first in its cache row")
    testing.expect(t, G(L).strcache[row][1] == old, "the row's first entry moved down")
    close_counted(t, counted)
    return .Ok
}

fills_the_cache_and_names_at_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    errmsg := testing.require_some(t, g.memerrmsg, "the memory-error message")?
    testing.expect_eq(t, getstring(errmsg), MEMERRMSG, "upstream's text")
    testing.expect_eq(t, getage(obj2gco(errmsg)), G_OLD, "fixed: old forever")
    // reserved words are interned, fixed and marked with their token's number from 1
    for i in 0..<NUM_RESERVED {
        word := test_ok(luaS_new(L, luaX_tokens[i]))
        testing.expect(t, isreserved(word), "a reserved word")
        testing.expect_eq(t, cast[i32](word.extra), cast[i32](i + 1), "its token's number from 1")
    }
    testing.expect(t, !isreserved(test_ok(luaS_new(L, "whilst"))), "other names aren't")
    env := test_ok(luaS_new(L, LUA_ENV))
    testing.expect_eq(t, getage(obj2gco(env)), G_OLD, "_ENV is fixed")
    close_counted(t, counted)
    return .Ok
}

/* Upstream: a userdata's memory follows its user values, each nil to start, and its size is sizeudata's. */
makes_userdata_of_upstreams_sizes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    before := gettotalbytes(G(L))
    plain := test_ok(luaS_newudata(L, 10, 0))
    testing.expect_eq(t, gettotalbytes(G(L)) - before, cast[l_mem](sizeudata(0, 10)), "no user values: Udata0's size")
    testing.expect_eq(t, sizeudata(0, 10), offset_of(Udata0, bindata) + 10, "the memory right after the header")
    testing.expect_eq(t, plain.len, 10, "its length")
    testing.expect_eq(t, plain.nuvalue, 0, "no user values")
    testing.expect(t, plain.metatable is_none, "no metatable")
    testing.expect_eq(t, getudatamem(plain).count, 10, "ten bytes of memory")
    before = gettotalbytes(G(L))
    withuv := test_ok(luaS_newudata(L, 24, 3))
    testing.expect_eq(t, gettotalbytes(G(L)) - before, cast[l_mem](sizeudata(3, 24)), "three user values' size")
    testing.expect_eq(t, objsize(obj2gco(withuv)), cast[l_mem](sizeudata(3, 24)), "objsize agrees")
    uv := udata_uv(withuv)
    testing.expect_eq(t, uv.count, 3, "three user values")
    for i in 0..<uv.count {
        testing.expect(t, ttisnil(&uv[i].uv), "each nil")
    }
    mem := getudatamem(withuv)
    testing.expect(
        t,
        cast[rawptr](mem.data) == cast[rawptr](withuv) + udatamemoffset(3),
        "the memory after the user values"
    )
    for i in 0..<mem.count {
        mem[i] = 0xAB // the whole block is the userdata's
    }
    empty := test_ok(luaS_newudata(L, 0, 0))
    testing.expect_eq(t, empty.len, 0, "an empty userdata")
    close_counted(t, counted)
    return .Ok
}

/** What a test's external string's falloc was asked to free. */
ExternalFrees :: struct {
    freed : uintptr, // the address, kept as a number: a lua_Alloc's parameters don't escape
    osize : usize,
    calls : i32,
}

/** A lua_Alloc that only records a free, into the ExternalFrees ud points to. */
record_free :: fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr {
    frees := cast[ptr[mut ExternalFrees]](ud)
    frees.freed = cast[uintptr](ptr_)
    frees.osize = osize
    frees.calls += 1
    return null
}

makes_external_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    frees := runtime.new(ExternalFrees)
    defer runtime.free(frees)
    text := "an external string's bytes, which aren't copied"
    fixed := test_ok(luaS_newextlstr(L, text, text.count, null, null))
    testing.expect_eq(t, fixed.shrlen, LSTRFIX, "no falloc: fixed")
    testing.expect_eq(t, fixed.tt, LUA_VLNGSTR, "a long string")
    testing.expect(t, cast[rawptr](fixed.contents.data) == text.data, "over the given bytes")
    testing.expect_eq(t, getstring(fixed), text, "all of them")
    owned := test_ok(luaS_newextlstr(L, text, 5, record_free, cast[rawptr](frees)))
    testing.expect_eq(t, owned.shrlen, LSTRMEM, "with falloc: freed with the string")
    testing.expect_eq(t, objsize(obj2gco(owned)), cast[l_mem](size_of(TString)), "the whole header")
    testing.expect_eq(t, objsize(obj2gco(fixed)), cast[l_mem](offset_of(TString, falloc)), "up to falloc")
    // a short external string normalizes to the interned one
    normal := test_ok(luaS_normstr(L, owned))
    testing.expect(t, normal == test_ok(luaS_newlstr(L, "an ex", 5)), "the interned short string")
    lua_close(L)
    counted.L = null
    testing.expect_eq(t, frees.calls, 1, "closing frees the owned string's bytes")
    testing.expect(t, frees.freed == cast[uintptr](text.data), "the bytes it was given")
    testing.expect_eq(t, frees.osize, 6, "len + 1, as upstream")
    close_counted(t, counted)
    return .Ok
}

/** luaS_newlstr of the string ud points to, for raises_errmem_on_no_memory under luaD_rawrunprotected. */
new_string_protected :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    _ = luaS_newlstr(L, "a string that needs memory", 26)?
    return .Ok
}

/* Upstream: making a string with no memory raises LUA_ERRMEM, which a protected call returns. */
raises_errmem_on_no_memory #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    nuse := G(L).strt.nuse
    stop_emergency_gc(L) // the one failure is final
    counted.failing.fail_at = counted.failing.allocations + 1
    testing.expect_eq(t, luaD_rawrunprotected(L, new_string_protected, null), LUA_ERRMEM, "a memory error")
    testing.expect_eq(t, G(L).strt.nuse, nuse, "no string added")
    testing.expect_eq(t, luaD_rawrunprotected(L, new_string_protected, null), LUA_OK, "fine once there's memory")
    close_counted(t, counted)
    return .Ok
}

/** Where new_external_protected's falloc records: on the heap, since the string keeps it. */
ExternalCall :: struct {
    frees : ptr[mut ExternalFrees],
}

/** luaS_newextlstr of a 38-byte owned string, freed through record_free, for the ExternalCall ud points to. */
new_external_protected :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    call := cast[ptr[mut ExternalCall]](ud)
    _ = luaS_newextlstr(L, "external bytes here, quite long enough", 38, record_free, cast[rawptr](call.frees))?
    return .Ok
}

/* Upstream: an owned external string that can't be made frees its bytes (falloc, len + 1) and raises LUA_ERRMEM. */
frees_external_bytes_on_no_memory #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    frees := runtime.new(ExternalFrees)
    defer runtime.free(frees)
    nCcalls := L.nCcalls
    stop_emergency_gc(L) // the one failure is final
    counted.failing.fail_at = counted.failing.allocations + 1
    call := ExternalCall.{frees = frees}
    status := luaD_rawrunprotected(L, new_external_protected, cast[rawptr](&call))
    testing.expect_eq(t, status, LUA_ERRMEM, "a memory error")
    testing.expect_eq(t, frees.calls, 1, "the bytes freed once")
    testing.expect_eq(t, frees.osize, 39, "len + 1")
    testing.expect_eq(t, L.nCcalls, nCcalls, "the C calls as they were")
    testing.expect_eq(t, L.nerrorJmp, 0, "no protected call left running")
    close_counted(t, counted)
    testing.expect_eq(t, frees.calls, 1, "and not again when the state closes")
    return .Ok
}

/*
 * Upstream's luaS_clearcache: every cached string that will be collected (white) becomes memerrmsg; a fixed one
 * (memerrmsg itself, a metamethod's name) stays.
 */
clears_the_string_cache #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    fresh := test_ok(luaS_new(L, "a string only the cache holds"))
    index := test_ok(luaS_new(L, "__index"))
    testing.expect(t, index == gtmname(g, .TM_INDEX), "the interned metamethod name, which is fixed")
    luaS_clearcache(g)
    found_index := false
    for i in 0..<g.strcache.count {
        // Hemera: STRCACHE_N, which the bounds prover can't see through #run
        for j in 0..<g.strcache[i].count {
            // Hemera: STRCACHE_M, as above
            entry := bit_cast[ptr[mut TString]](g.strcache[i][j])
            testing.expect(t, entry != fresh, "the white string gone")
            testing.expect(t, !iswhite(obj2gco(entry)), "only strings that won't be collected left")
            if entry == index {
                found_index = true
            }
        }
    }
    testing.expect(t, found_index, "the fixed string kept")
    close_counted(t, counted)
    return .Ok
}
