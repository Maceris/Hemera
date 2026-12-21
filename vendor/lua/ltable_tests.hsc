package lua

import compiler from "base:compiler"
import testing from "std:testing"

/*
 * Tests of ltable.hsc, upstream's behavior as the expectation.
 *
 * The pure helpers are tested alone. Tables are tested on a small state made here (fake_table_state), enough for
 * ltable and lmem without lstate: a global_State with an allocator and a white, and a thread with a few stack slots.
 * The table checks (check_*) take the state, so ltable_state_tests.hsc runs them again on a state from lua_newstate.
 * What needs a raise to be caught (the "index is nil" errors) is only there, since it needs ldebug's luaG_runerror.
 */

/*
 * -------------------------------------------------------------------------------------------------
 * Pure helpers
 */

FloatHashCase :: struct {
    name : string,
    n : f64,
    hash : u32,
}

/* The hashes C's l_hashfloat gives, from upstream's code compiled with clang on x86-64 */
FLOAT_HASHES :: FloatHashCase.[
    FloatHashCase.{name = "zero", n = 0.0, hash = 0},
    FloatHashCase.{name = "negative zero", n = -0.0, hash = 0},
    FloatHashCase.{name = "one", n = 1.0, hash = 1073741825},
    FloatHashCase.{name = "minus one", n = -1.0, hash = 1073741822},
    FloatHashCase.{name = "a half", n = 0.5, hash = 1073741824},
    FloatHashCase.{name = "one and a half", n = 1.5, hash = 1610612737},
    FloatHashCase.{name = "minus 2.75", n = -2.75, hash = 1476395005},
    FloatHashCase.{name = "pi's digits", n = 3.14159, hash = 1686628290},
    FloatHashCase.{name = "huge", n = 1e300, hash = 1603335685},
    FloatHashCase.{name = "tiny negative", n = -1e-300, hash = 1438155502},
    FloatHashCase.{name = "least subnormal", n = 4.9406564584124654e-324, hash = 1073740751},
    FloatHashCase.{name = "a large fraction", n = 1000000000000000.5, hash = 1907348682}
]

hashes_floats_as_c_does #test(FLOAT_HASHES) :: fn(t : ptr[mut testing.T], item : FloatHashCase) -> testing.Outcome {
    testing.expect_eq(t, l_hashfloat(item.n), item.hash, "the hash upstream's l_hashfloat gives")
    testing.expect(t, l_hashfloat(item.n) <= 0x7FFF_FFFF, "a hash is never above INT_MAX")
    return .Ok
}

hashes_infinities_and_nan_to_zero #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    inf :: 1e308 * 10.0
    testing.expect_eq(t, l_hashfloat(inf), 0, "frexp leaves infinity as it is, which isn't an integer: hash 0")
    testing.expect_eq(t, l_hashfloat(-inf), 0, "likewise minus infinity")
    testing.expect_eq(t, l_hashfloat(inf - inf), 0, "and NaN")
    return .Ok
}

takes_array_indices_from_one_to_maxasize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, arrayindex(0), 0, "0 is never an array index: Lua's arrays start at 1")
    testing.expect_eq(t, arrayindex(1), 1, "1 is the first")
    testing.expect_eq(t, arrayindex(-1), 0, "a negative key wraps to a huge unsigned one, out of range")
    testing.expect_eq(t, arrayindex(cast[lua_Integer](MAXASIZE)), MAXASIZE, "2^31 is the last")
    testing.expect_eq(t, arrayindex(cast[lua_Integer](MAXASIZE) + 1), 0, "past MAXASIZE isn't one")
    testing.expect_eq(t, arrayindex(LUA_MININTEGER), 0, "the least integer isn't one")
    testing.expect_eq(t, checkrange(5, 4), 0, "checkrange's limit is inclusive and 5 is past 4")
    testing.expect_eq(t, checkrange(4, 4), 4, "4 is within [1, 4]")
    return .Ok
}

sizes_array_parts_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, concretesize(0), 0, "no array part takes no memory")
    testing.expect_eq(t, concretesize(1), size_of(Value) + 1 + size_of(u32), "a value, a tag and the hint")
    testing.expect_eq(t, concretesize(10), 10 * (size_of(Value) + 1) + size_of(u32), "ten values and tags, one hint")
    return .Ok
}

computes_the_best_array_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    /*
     * keys 1..100: nums[0] = 1 (1), nums[1] = 1 (2), nums[2] = 2 (3..4), ... nums[6] = 32 (33..64), nums[7] = 36
     * (65..100)
     */
    ct : Counters
    for k in 1..=100 {
        countint(cast[lua_Integer](k), &ct)
    }
    testing.expect_eq(t, ct.na, 100, "each of 1..100 is an array index")
    testing.expect_eq(t, ct.nums[0], 1, "slice 0 holds key 1")
    testing.expect_eq(t, ct.nums[6], 32, "slice 6 holds keys 33 to 64")
    testing.expect_eq(t, ct.nums[7], 36, "slice 7 holds keys 65 to 100")
    testing.expect_eq(t, computesizes(&ct), 128, "128 slots for 100 keys: no more than 3 slots per key")
    testing.expect_eq(t, ct.na, 100, "all 100 go to the array part")

    // keys 1, 2 and 1000: 1000 alone would need 1024 slots for 3 keys, more than 3 a key
    sparse : Counters
    countint(1, &sparse)
    countint(2, &sparse)
    countint(1000, &sparse)
    testing.expect_eq(t, computesizes(&sparse), 2, "an array of 2 for keys 1 and 2")
    testing.expect_eq(t, sparse.na, 2, "1000 stays out, in the hash part")

    // nothing but 0 and negative keys
    none : Counters
    countint(0, &none)
    countint(-5, &none)
    testing.expect_eq(t, none.na, 0, "0 and negative keys aren't array indices")
    testing.expect_eq(t, computesizes(&none), 0, "so no array part")
    return .Ok
}

converts_floats_to_integer_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    k : lua_Integer = 7
    testing.expect_eq(t, luaV_flttointeger(3.0, &k, .F2Ieq), 1, "3.0 has an integer value")
    testing.expect_eq(t, k, 3, "which is 3")
    testing.expect_eq(t, luaV_flttointeger(-0.0, &k, .F2Ieq), 1, "-0.0 is the key 0, as upstream normalizes it")
    testing.expect_eq(t, k, 0, "0")
    k = 7
    testing.expect_eq(t, luaV_flttointeger(3.5, &k, .F2Ieq), 0, "3.5 isn't integral")
    testing.expect_eq(t, k, 7, "and k is untouched")
    nan :: (1e308 * 10.0) - (1e308 * 10.0)
    testing.expect_eq(t, luaV_flttointeger(nan, &k, .F2Ieq), 0, "NaN isn't one")
    testing.expect_eq(t, luaV_flttointeger(9223372036854775808.0, &k, .F2Ieq), 0, "2^63 is past lua_Integer")
    testing.expect_eq(t, luaV_flttointeger(-9223372036854775808.0, &k, .F2Ieq), 1, "-2^63 is the least integer")
    testing.expect_eq(t, k, LUA_MININTEGER, "LUA_MININTEGER")
    testing.expect_eq(t, luaV_flttointeger(3.5, &k, .F2Ifloor), 1, "floor of 3.5")
    testing.expect_eq(t, k, 3, "3")
    testing.expect_eq(t, luaV_flttointeger(3.5, &k, .F2Iceil), 1, "ceiling of 3.5")
    testing.expect_eq(t, k, 4, "4")
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * A state for tables, without lstate
 */

/**
 * A state just big enough for ltable and lmem: a zeroed global_State with the context's allocator, a current white
 * and a seed, and its main thread with 16 stack slots. Free with free_fake_table_state.
 */
fake_table_state :: fn() -> ptr[mut lua_State] {
    g := new(global_State)
    g.allocator = context.allocator
    g.currentwhite = cast[lu_byte](bitmask(WHITE0BIT))
    g.seed = 0x2545F491
    g.gcstp = GCSTPGC // no collector here, a LUA_HARDMEMTESTS one at each new key included
    L := &g.mainth.l
    L.l_G = g
    L.tt = LUA_VTHREAD
    L.marked = luaC_white(g)
    stack, error :: new_array(StackValue, 16)
    L.stack = stack
    return L
}

/** Frees what fake_table_state made; the tables made in it must be freed first. */
free_fake_table_state :: fn(L : ptr[mut lua_State]) {
    free_array(L.stack)
    free(G(L))
}

/** A short string made by hand, for a state without lstate: its bytes are empty, its hash is hash. */
fake_shortstr :: fn(L : ptr[mut lua_State], hash : u32) -> ptr[mut TString] {
    ts := new(TString)
    ts.tt = LUA_VSHRSTR
    ts.marked = luaC_white(G(L))
    ts.shrlen = 0
    ts.hash = hash
    return ts
}

/*
 * -------------------------------------------------------------------------------------------------
 * Helpers for the table checks
 */

/** Whether result is Ok; a raise is a failure, recorded and released. */
no_raise :: fn(
    t : ptr[mut testing.T],
    result : Result[void, Thrown],
    what : string,
    location := #caller_location
) -> bool {
    held := result
    match compiler.take(&held) {
        case Ok => return true
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, what, location)
            return false
        }
    }
}

/** A new table, or null with a failure recorded. */
new_table :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> ptr[mut Table]? {
    result := luaH_new(L)
    match compiler.take(&result) {
        case Ok(h) => return h
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, "luaH_new raised")
            return null
        }
    }
}

/**
 * Frees table h as the collector would: unlinked from allgc first, where luaC_newobj put it, so that a real state's
 * lua_close doesn't free it again. On a fake state, whose allgc the tables are on too, the same.
 */
free_table :: fn(L : ptr[mut lua_State], h : ptr[mut Table]) {
    g := G(L)
    o := obj2gco(h)
    if g.allgc == o {
        g.allgc = o.next
    }
    else {
        p := g.allgc
        loop {
            current := p or_break
            if current.next == o {
                current.next = o.next
                break
            }
            p = current.next
        }
    }
    luaH_free(L, h)
}

/** Sets h[key] = value, an integer, through luaH_setint. */
set_int :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    h : ptr[mut Table],
    key : lua_Integer,
    value : lua_Integer
) -> bool {
    v : TValue
    setivalue(&v, value)
    return no_raise(t, luaH_setint(L, h, key, &v), "luaH_setint raised")
}

/** Sets h[key] = value, an integer, through luaH_set. */
set_key :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    h : ptr[mut Table],
    key : ptr[TValue],
    value : lua_Integer
) -> bool {
    v : TValue
    setivalue(&v, value)
    return no_raise(t, luaH_set(L, h, key, &v), "luaH_set raised")
}

/** Removes h[key], setting it to nil through luaH_set. */
remove_key :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State], h : ptr[mut Table], key : ptr[TValue]) -> bool {
    v : TValue
    setnilvalue(&v)
    return no_raise(t, luaH_set(L, h, key, &v), "luaH_set raised")
}

/** h[key]'s integer value through luaH_getint, or null when absent (a value of another type is -999999). */
get_int :: fn(h : ptr[mut Table], key : lua_Integer) -> lua_Integer? {
    res : TValue
    tag :: luaH_getint(h, key, &res)
    if tagisempty(tag) {
        return null
    }
    return if ttisinteger(&res) { res.value_.i } else { -999999 }
}

/** h[key]'s integer value through luaH_get, or null when absent (a value of another type is -999999). */
get_key :: fn(h : ptr[mut Table], key : ptr[TValue]) -> lua_Integer? {
    res : TValue
    tag :: luaH_get(h, key, &res)
    if tagisempty(tag) {
        return null
    }
    return if ttisinteger(&res) { res.value_.i } else { -999999 }
}

/** An integer key. */
int_key :: fn(i : lua_Integer) -> TValue {
    k : TValue
    setivalue(&k, i)
    return k
}

/** A float key. */
float_key :: fn(n : lua_Number) -> TValue {
    k : TValue
    setfltvalue(&k, n)
    return k
}

/** Counts h's entries through luaH_next, checking each value is the one luaH_get gives for its key. */
count_entries :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State], h : ptr[mut Table]) -> i32 {
    slot :: L.top.p // two free slots: the key, then the value
    setnilvalue(s2v(L, slot))
    count : i32 = 0
    loop {
        result := luaH_next(L, h, slot)
        more := 0
        match compiler.take(&result) {
            case Ok(n) => more = n
            case Error(thrown) => {
                Thrown_release(thrown)
                testing.fail(t, "luaH_next raised")
                return -1
            }
        }
        if more == 0 {
            break
        }
        count += 1
        key :: s2v(L, slot)^
        testing.expect(t, !ttisnil(&key), "next never gives a nil key")
        testing.expect(t, !ttisnil(s2v(L, slot + 1)), "nor an empty value")
        res : TValue
        tag :: luaH_get(h, &key, &res)
        testing.expect(t, !tagisempty(tag), "the key next gave is in the table")
        testing.expect_eq(t, res.tt_, s2v(L, slot + 1).tt_, "with the value next gave")
        if count > 100000 {
            testing.fail(t, "next doesn't end")
            return -1
        }
    }
    return count
}

/*
 * -------------------------------------------------------------------------------------------------
 * Table checks, run on any state
 */

/** A new table: no array part, the dummy node, length 0, nothing in it, and every byte given back when freed. */
check_empty_table :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    testing.expect_eq(t, h.asize, 0, "no array part")
    testing.expect(t, isdummy(h), "the dummy node for its hash part")
    testing.expect_eq(t, luaH_size(h), size_of(Table), "only its header")
    testing.expect_eq(t, luaH_getn(L, h), 0, "length 0")
    res : TValue
    testing.expect_eq(t, luaH_getint(h, 1, &res), LUA_VABSTKEY, "t[1] is absent")
    key := float_key(1.5)
    testing.expect_eq(t, luaH_get(h, &key, &res), LUA_VABSTKEY, "t[1.5] is absent")
    nilkey : TValue
    setnilvalue(&nilkey)
    testing.expect_eq(t, luaH_get(h, &nilkey, &res), LUA_VABSTKEY, "t[nil] is absent, not an error, when read")
    testing.expect_eq(t, count_entries(t, L, h), 0, "next finds nothing")
    // setting nil inserts nothing
    one := int_key(1)
    remove_key(t, L, h, &one)
    testing.expect(t, isdummy(h), "t[1] = nil on an empty table inserts nothing")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** Keys 1 to 100 in order go to the array part, which grows by powers of 2 to 128; the length is 100. */
check_sequence :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    for i in 1..=100 {
        set_int(t, L, h, cast[lua_Integer](i), cast[lua_Integer](i) * 10)
    }
    testing.expect_eq(t, h.asize, 128, "the smallest power of 2 holding 100 keys at 3 slots a key or fewer")
    testing.expect(t, isdummy(h), "no key went to the hash part")
    for i in 1..=100 {
        testing.expect_eq(t, get_int(h, cast[lua_Integer](i)), cast[lua_Integer](i) * 10, "each value is kept")
    }
    testing.expect_eq(t, get_int(h, 101), null, "101 is absent")
    testing.expect_eq(t, get_int(h, 0), null, "0 is absent")
    testing.expect_eq(t, luaH_getn(L, h), 100, "the border is 100")
    testing.expect_eq(t, luaH_getn(L, h), 100, "again, from the hint")
    testing.expect_eq(t, count_entries(t, L, h), 100, "next goes over all 100")
    testing.expect_eq(t, luaH_size(h), size_of(Table) + concretesize(128), "the header and 128 array slots")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** Keys of every non-string type go to the hash part, and each is found again by luaH_get. */
check_hash_keys :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    yes : TValue
    setbtvalue(&yes)
    no : TValue
    setbfvalue(&no)
    p1 : TValue
    setpvalue(&p1, cast[rawptr](0x1000))
    p2 : TValue
    setpvalue(&p2, cast[rawptr](0x2000))
    f1 := float_key(1.5)
    f2 := float_key(-2.75)
    f3 := float_key(1e300)
    big := int_key(1 << 40)
    neg := int_key(-3)
    zero := int_key(0)
    least := int_key(LUA_MININTEGER)
    keys : ptr[TValue][11]
    keys[0] = &yes
    keys[1] = &no
    keys[2] = &p1
    keys[3] = &p2
    keys[4] = &f1
    keys[5] = &f2
    keys[6] = &f3
    keys[7] = &big
    keys[8] = &neg
    keys[9] = &zero
    keys[10] = &least
    for key, i in keys {
        set_key(t, L, h, key, cast[lua_Integer](i) + 100)
    }
    testing.expect_eq(t, h.asize, 0, "none of these is an array index (1 to MAXASIZE)")
    testing.expect_eq(t, sizenode(h), 16, "11 keys rehash the hash part to 16 nodes")
    for key, i in keys {
        testing.expect_eq(t, get_key(h, key), cast[lua_Integer](i) + 100, "each key finds its value")
    }
    testing.expect_eq(t, get_int(h, 1 << 40), 107, "an integer key in the hash part, through luaH_getint")
    other := float_key(1.25)
    testing.expect_eq(t, get_key(h, &other), null, "a float never set is absent")
    p3 : TValue
    setpvalue(&p3, cast[rawptr](0x3000))
    testing.expect_eq(t, get_key(h, &p3), null, "a pointer never set is absent")
    testing.expect_eq(t, count_entries(t, L, h), 11, "next goes over all 11")
    testing.expect_eq(t, luaH_getn(L, h), 0, "no t[1], so the border is 0")
    // overwrite and remove
    set_key(t, L, h, &f1, 7)
    testing.expect_eq(t, get_key(h, &f1), 7, "a new value for a key that's there")
    remove_key(t, L, h, &yes)
    testing.expect_eq(t, get_key(h, &yes), null, "a removed key is absent")
    testing.expect_eq(t, count_entries(t, L, h), 10, "and next skips it")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** A float with an integer value is that integer as a key, -0.0 is 0; a float with a fraction is a key of its own. */
check_float_keys :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    two := float_key(2.0)
    set_key(t, L, h, &two, 20)
    testing.expect_eq(t, get_int(h, 2), 20, "t[2.0] = 20 sets t[2]")
    three := int_key(3)
    set_key(t, L, h, &three, 30)
    three_f := float_key(3.0)
    testing.expect_eq(t, get_key(h, &three_f), 30, "t[3.0] reads t[3]")
    negzero := float_key(-0.0)
    set_key(t, L, h, &negzero, 5)
    testing.expect_eq(t, get_int(h, 0), 5, "t[-0.0] = 5 sets t[0]")
    poszero := float_key(0.0)
    testing.expect_eq(t, get_key(h, &poszero), 5, "and t[0.0] reads it")
    half := float_key(2.5)
    set_key(t, L, h, &half, 25)
    testing.expect_eq(t, get_key(h, &half), 25, "t[2.5] is a key of its own")
    testing.expect_eq(t, get_int(h, 2), 20, "beside t[2]")
    huge := float_key(9223372036854775808.0)
    set_key(t, L, h, &huge, 63)
    testing.expect_eq(t, get_key(h, &huge), 63, "2^63 has no integer value, so it stays a float key")
    // next gives the normalized keys as integers
    slot :: L.top.p
    setnilvalue(s2v(L, slot))
    integers := 0
    floats := 0
    loop {
        result := luaH_next(L, h, slot)
        more := 0
        match compiler.take(&result) {
            case Ok(n) => more = n
            case Error(thrown) => {
                Thrown_release(thrown)
                testing.fail(t, "luaH_next raised")
                break
            }
        }
        if more == 0 {
            break
        }
        if ttisinteger(s2v(L, slot)) {
            integers += 1
        }
        else if ttisfloat(s2v(L, slot)) {
            floats += 1
        }
    }
    testing.expect_eq(t, integers, 3, "2, 3 and 0 are integer keys")
    testing.expect_eq(t, floats, 2, "2.5 and 2^63 are float keys")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** The border (#t) in the array part, after holes, and in the hash part. */
check_borders :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    for i in 1..=10 {
        set_int(t, L, h, cast[lua_Integer](i), 1)
    }
    testing.expect_eq(t, h.asize, 16, "10 keys make an array part of 16")
    testing.expect_eq(t, luaH_getn(L, h), 10, "the border is 10")
    ten := int_key(10)
    remove_key(t, L, h, &ten)
    testing.expect_eq(t, luaH_getn(L, h), 9, "t[10] = nil moves it to 9, found near the hint")
    five := int_key(5)
    remove_key(t, L, h, &five)
    testing.expect_eq(t, luaH_getn(L, h), 9, "t[5] = nil leaves 9 a border: from the hint, 9 is present and 10 not")
    set_int(t, L, h, 10, 1)
    set_int(t, L, h, 11, 1)
    testing.expect_eq(t, luaH_getn(L, h), 11, "filling 10 and 11 moves it to 11")
    for i in 1..=16 {
        key := int_key(cast[lua_Integer](i))
        remove_key(t, L, h, &key)
    }
    testing.expect_eq(t, luaH_getn(L, h), 0, "an emptied array part has border 0")
    free_table(L, h)

    // keys 1 to 10 in the hash part, made big enough first so that no rehash moves them to the array part
    g :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, g, 0, 16), "luaH_resize raised")
    for i in 1..=10 {
        set_int(t, L, g, cast[lua_Integer](i), 1)
    }
    testing.expect_eq(t, g.asize, 0, "no array part")
    testing.expect_eq(t, luaH_getn(L, g), 10, "the border is found in the hash part: 10")

    // an array part of 4, full, then 5 to 8 in the hash part
    a :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, a, 4, 8), "luaH_resize raised")
    for i in 1..=8 {
        set_int(t, L, a, cast[lua_Integer](i), 1)
    }
    testing.expect_eq(t, a.asize, 4, "the array part is still 4")
    testing.expect_eq(t, luaH_getn(L, a), 8, "the border goes on into the hash part: 8")
    testing.expect_eq(t, count_entries(t, L, a), 8, "next finds 4 in the array part and 4 in the hash part")
    free_table(L, a)
    free_table(L, g)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** Shrinking the array part moves its keys to the hash part, and luaH_resizearray to 0 moves them all. */
check_resize :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    for i in 1..=64 {
        set_int(t, L, h, cast[lua_Integer](i), cast[lua_Integer](i))
    }
    testing.expect_eq(t, h.asize, 64, "64 keys fill an array part of 64")
    no_raise(t, luaH_resize(L, h, 8, 64), "luaH_resize raised")
    testing.expect_eq(t, h.asize, 8, "the array part is now 8")
    testing.expect_eq(t, sizenode(h), 64, "the hash part 64")
    for i in 1..=64 {
        testing.expect_eq(t, get_int(h, cast[lua_Integer](i)), cast[lua_Integer](i), "every key is kept")
    }
    testing.expect_eq(t, luaH_getn(L, h), 64, "the border is still 64, now in the hash part")
    no_raise(t, luaH_resizearray(L, h, 0), "luaH_resizearray raised")
    testing.expect_eq(t, h.asize, 0, "no array part")
    for i in 1..=64 {
        testing.expect_eq(t, get_int(h, cast[lua_Integer](i)), cast[lua_Integer](i), "every key is kept again")
    }
    testing.expect_eq(t, count_entries(t, L, h), 64, "next finds all 64")
    testing.expect_eq(
        t,
        luaH_size(h),
        size_of(Table) + 64 * size_of(Node) + size_of(Limbox),
        "the header, and 64 nodes after their Limbox"
    )
    // growing back: the hash keys move into the array part
    no_raise(t, luaH_resize(L, h, 64, 0), "luaH_resize raised")
    testing.expect(t, isdummy(h), "the hash part is the dummy node again")
    for i in 1..=64 {
        testing.expect_eq(t, get_int(h, cast[lua_Integer](i)), cast[lua_Integer](i), "every key is kept a third time")
    }
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** Many integer keys colliding in the hash part, deletions among them, and reinsertion after rehashes. */
check_hash_churn :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    // multiples of 1024: far from the array part's range, and colliding often by hashint's remainder
    for i in 1..=200 {
        set_int(t, L, h, cast[lua_Integer](i) * 1024 + (1 << 33), cast[lua_Integer](i))
    }
    testing.expect_eq(t, h.asize, 0, "none is an array index")
    for i in 1..=200 {
        testing.expect_eq(t, get_int(h, cast[lua_Integer](i) * 1024 + (1 << 33)), cast[lua_Integer](i), "each is found")
    }
    // remove the odd ones
    for i in 1..=200 {
        if i % 2 == 1 {
            key := int_key(cast[lua_Integer](i) * 1024 + (1 << 33))
            remove_key(t, L, h, &key)
        }
    }
    testing.expect_eq(t, count_entries(t, L, h), 100, "100 left")
    // insert new ones: the dead nodes stay until a rehash, which gives the hash part room (nsize + nsize / 4)
    for i in 201..=400 {
        set_int(t, L, h, cast[lua_Integer](i) * 1024 + (1 << 33), cast[lua_Integer](i))
    }
    for i in 1..=400 {
        expected : lua_Integer? = if i <= 200 && i % 2 == 1 { null } else { cast[lua_Integer](i) }
        testing.expect_eq(
            t,
            get_int(h, cast[lua_Integer](i) * 1024 + (1 << 33)),
            expected,
            "each is where it should be"
        )
    }
    testing.expect_eq(t, count_entries(t, L, h), 300, "300 in all")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** luaH_pset gives HNOTFOUND for a new key and HOK for one that's there, and luaH_finishset inserts. */
check_pset :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    key := float_key(0.25)
    v : TValue
    setivalue(&v, 1)
    testing.expect_eq(t, luaH_pset(h, &key, &v), HNOTFOUND, "a new key in a table with no hash part")
    nilkey : TValue
    setnilvalue(&nilkey)
    testing.expect_eq(t, luaH_pset(h, &nilkey, &v), HNOTFOUND, "nil: luaH_finishset raises for it")
    no_raise(t, luaH_finishset(L, h, &key, &v, HNOTFOUND), "luaH_finishset raised")
    setivalue(&v, 2)
    testing.expect_eq(t, luaH_pset(h, &key, &v), HOK, "the key is there now: set in place")
    testing.expect_eq(t, get_key(h, &key), 2, "to 2")
    // an array slot that's empty: luaH_fastseti sets it when no __newindex can apply
    no_raise(t, luaH_resize(L, h, 4, 1), "luaH_resize raised")
    testing.expect_eq(t, luaH_fastseti(h, 3, &v), HOK, "t[3] in the array part, with no metatable")
    testing.expect_eq(t, get_int(h, 3), 2, "is set")
    res : TValue
    testing.expect_eq(t, luaH_fastgeti(h, 3, &res), LUA_VNUMINT, "luaH_fastgeti reads it from the array part")
    testing.expect_eq(t, luaH_fastgeti(h, 4, &res), LUA_VEMPTY, "an empty array slot gives the empty tag")
    testing.expect_eq(t, luaH_fastgeti(h, 9, &res), LUA_VABSTKEY, "a key past it goes to the hash part: absent")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/*
 * The expected values of the checks below come from upstream's C (5.5.1's ltable.c, built with clang, on a state
 * whose seed is 0x2545F491, as both states here have): the same calls, and what they gave.
 */

/** One entry luaH_next gives: an integer key, or a float one, and its integer value. */
NextEntry :: struct {
    key : f64,
    float : bool,
    value : lua_Integer,
}

/** Checks that luaH_next walks h's entries in exactly the order and with the values of expected. */
expect_next_order :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    h : ptr[mut Table],
    expected : NextEntry[],
    why : string
) {
    slot :: L.top.p // two free slots: the key, then the value
    setnilvalue(s2v(L, slot))
    count : usize = 0
    loop {
        result := luaH_next(L, h, slot)
        more := 0
        match compiler.take(&result) {
            case Ok(n) => more = n
            case Error(thrown) => {
                Thrown_release(thrown)
                testing.fail(t, "luaH_next raised")
                return void
            }
        }
        if more == 0 {
            break
        }
        if count >= expected.count {
            testing.fail(t, why)
            return void
        }
        e :: expected[count]
        key :: s2v(L, slot)
        if e.float {
            testing.expect(t, ttisfloat(key) && fltvalue(key) == e.key, why)
        }
        else {
            testing.expect(t, ttisinteger(key) && cast[f64](ivalue(key)) == e.key, why)
        }
        value :: s2v(L, slot + 1)
        testing.expect(t, ttisinteger(value) && ivalue(value) == e.value, why)
        count += 1
    }
    testing.expect_eq(t, count, expected.count, why)
}

/**
 * Borders in the hash part (hash_search), past the 10 keys of check_borders: a run of 30 keys, and two runs whose
 * probes, steered by the seed's bits, land in the second.
 */
check_hash_search :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, h, 0, 64), "luaH_resize raised")
    for i in 1..=30 {
        set_int(t, L, h, cast[lua_Integer](i), cast[lua_Integer](i))
    }
    testing.expect_eq(t, h.asize, 0, "all 30 in the hash part")
    testing.expect_eq(t, luaH_getn(L, h), 30, "the only border, 30")
    free_table(L, h)
    // 1 to 20 and 22 to 40: borders 20 and 40; probes 1, 2, 5, 10, 20, 40, then 81 is absent, so 40
    g :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, g, 0, 64), "luaH_resize raised")
    for i in 1..=40 {
        if i != 21 {
            set_int(t, L, g, cast[lua_Integer](i), cast[lua_Integer](i))
        }
    }
    testing.expect_eq(t, g.asize, 0, "all 39 in the hash part")
    testing.expect_eq(t, luaH_getn(L, g), 40, "upstream finds 40, not 20")
    free_table(L, g)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/**
 * The keys hash_search probes in a table with no array part and the given seed, as upstream's loop makes them: 1, then
 * 2, then each doubled plus the seed's next bit, till one past LUA_MAXINTEGER / 2 - 1.
 *
 * @param keys Room for them all (63 for any seed).
 * @return How many there are.
 */
probe_chain :: fn(seed : u32, keys : mut lua_Unsigned[]) -> usize {
    if keys.count == 0 {
        return 0
    }
    keys[0] = 1
    n : usize = 1
    j : lua_Unsigned = 2
    rnd := seed
    loop {
        if n >= keys.count {
            break
        }
        keys[n] = j
        n += 1
        if j > l_castS2U(LUA_MAXINTEGER) / 2 - 1 {
            break
        }
        j = j * 2 + cast[lua_Unsigned](rnd & 1)
        rnd >>= 1
    }
    return n
}

/**
 * A table holding exactly the keys hash_search probes: the doubling runs out, so it tries LUA_MAXINTEGER, whose absence
 * ends in a binary search and whose presence makes it the border ("weird case").
 */
check_hash_search_max :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    keys : lua_Unsigned[100]
    n :: probe_chain(G(L).seed, keys)
    testing.expect_eq(t, n, 63, "upstream's chain has 63 keys")
    h :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, h, 0, 128), "luaH_resize raised")
    last : lua_Unsigned = 0
    for key, i in keys {
        if i >= n {
            break
        }
        set_int(t, L, h, l_castU2S(key), 1)
        last = key
    }
    testing.expect_eq(t, last, 5847348334972370944, "the last of them, past LUA_MAXINTEGER / 2 - 1")
    testing.expect_eq(t, h.asize, 0, "all in the hash part")
    testing.expect_eq(t, luaH_getn(L, h), 5847348334972370944, "LUA_MAXINTEGER absent: the last probe is the border")
    set_int(t, L, h, LUA_MAXINTEGER, 1)
    testing.expect_eq(t, luaH_getn(L, h), l_castS2U(LUA_MAXINTEGER), "LUA_MAXINTEGER present: it's the border")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/** Shrinking the array part into a hash part that already holds keys: all kept, in upstream's next order. */
check_shrink_into_used_hash :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, h, 8, 4), "luaH_resize raised")
    for i in 1..=8 {
        set_int(t, L, h, cast[lua_Integer](i), cast[lua_Integer](i) * 10)
    }
    set_int(t, L, h, 100, 1)
    set_int(t, L, h, 200, 2)
    set_int(t, L, h, 300, 3)
    half := float_key(0.5)
    set_key(t, L, h, &half, 5)
    testing.expect_eq(t, h.asize, 8, "8 in the array part")
    testing.expect_eq(t, sizenode(h), 4, "and 4 filling the hash part")
    before :: NextEntry.[
        NextEntry.{key = 1.0, value = 10},
        NextEntry.{key = 2.0, value = 20},
        NextEntry.{key = 3.0, value = 30},
        NextEntry.{key = 4.0, value = 40},
        NextEntry.{key = 5.0, value = 50},
        NextEntry.{key = 6.0, value = 60},
        NextEntry.{key = 7.0, value = 70},
        NextEntry.{key = 8.0, value = 80},
        NextEntry.{key = 300.0, value = 3},
        NextEntry.{key = 100.0, value = 1},
        NextEntry.{key = 200.0, value = 2},
        NextEntry.{key = 0.5, float = true, value = 5}
    ]
    expect_next_order(t, L, h, before, "upstream's order before")
    no_raise(t, luaH_resize(L, h, 2, 16), "luaH_resize raised")
    testing.expect_eq(t, h.asize, 2, "the array part shrinks to 2")
    testing.expect_eq(t, sizenode(h), 16, "the hash part grows to 16")
    testing.expect_eq(t, luaH_getn(L, h), 8, "the border is 8, now in the hash part")
    after :: NextEntry.[
        NextEntry.{key = 1.0, value = 10},
        NextEntry.{key = 2.0, value = 20},
        NextEntry.{key = 300.0, value = 3},
        NextEntry.{key = 3.0, value = 30},
        NextEntry.{key = 4.0, value = 40},
        NextEntry.{key = 5.0, value = 50},
        NextEntry.{key = 6.0, value = 60},
        NextEntry.{key = 7.0, value = 70},
        NextEntry.{key = 8.0, value = 80},
        NextEntry.{key = 100.0, value = 1},
        NextEntry.{key = 0.5, float = true, value = 5},
        NextEntry.{key = 200.0, value = 2}
    ]
    expect_next_order(t, L, h, after, "upstream's order after")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/**
 * luaH_finishset's other two codes: a node whose key is there with an empty value (HFIRSTNODE + its index), and an
 * empty array slot luaH_fastseti couldn't fill because a metatable may have __newindex (~ its index).
 */
check_finishset_codes :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    set_int(t, L, h, 100, 1)
    key := int_key(100)
    remove_key(t, L, h, &key) // the node keeps its key, with an empty value
    v : TValue
    setivalue(&v, 7)
    hres :: luaH_pset(h, &key, &v)
    testing.expect_eq(t, hres, HFIRSTNODE, "upstream gives node 0's code, 3")
    no_raise(t, luaH_finishset(L, h, &key, &v, hres), "luaH_finishset raised")
    testing.expect_eq(t, get_int(h, 100), 7, "the node's value is set")
    testing.expect_eq(t, sizenode(h), 1, "in place: no new node")
    testing.expect_eq(t, count_entries(t, L, h), 1, "one entry")
    free_table(L, h)

    a :: new_table(t, L) or_return .Ok
    mt :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, a, 4, 0), "luaH_resize raised")
    invalidateTMcache(mt) // no absent metamethod cached, __newindex may be there; the dummy node bit stays
    a.metatable = mt
    setivalue(&v, 9)
    code :: luaH_fastseti(a, 3, &v)
    testing.expect_eq(t, code, -3, "upstream gives ~2 for the empty slot of key 3")
    no_raise(t, luaH_finishset(L, a, &key, &v, code), "luaH_finishset raised")
    testing.expect_eq(t, get_int(a, 3), 9, "the array slot is set")
    setivalue(&v, 11)
    testing.expect_eq(t, luaH_fastseti(a, 3, &v), HOK, "a slot with a value is set at once")
    mt.flags |= maskflags
    testing.expect_eq(t, luaH_fastseti(a, 1, &v), HOK, "with __newindex's absence cached, an empty one too")
    entries :: NextEntry.[NextEntry.{key = 1.0, value = 11}, NextEntry.{key = 3.0, value = 11}]
    expect_next_order(t, L, a, entries, "1 and 3 set")
    a.metatable = null
    free_table(L, mt)
    free_table(L, a)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/**
 * luaH_psetshortstr refuses to insert a white key into a black table, which needs a barrier: HNOTFOUND for an absent
 * key, the node's code for one there with an empty value.
 */
check_psetshortstr_barrier :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    no_raise(t, luaH_resize(L, h, 0, 4), "luaH_resize raised")
    key :: fake_shortstr(L, 0) // white; its main position is node 0
    white :: h.marked
    black :: cast[lu_byte]((cast[u32](white) & ~cast[u32](WHITEBITS)) | (cast[u32](1) << BLACKBIT))
    v : TValue
    setivalue(&v, 1)
    h.marked = black
    testing.expect(t, isblack(obj2gco(h)) && iswhite(obj2gco(key)), "a black table, a white key")
    testing.expect_eq(t, luaH_psetshortstr(h, key, &v), HNOTFOUND, "upstream won't insert it: HNOTFOUND")
    res : TValue
    testing.expect_eq(t, luaH_getshortstr(h, key, &res), LUA_VABSTKEY, "nothing was inserted")
    h.marked = white
    testing.expect_eq(t, luaH_psetshortstr(h, key, &v), HOK, "a white table takes it")
    setnilvalue(&v)
    testing.expect_eq(t, luaH_psetshortstr(h, key, &v), HOK, "setting it to nil keeps the node")
    setivalue(&v, 2)
    h.marked = black
    testing.expect_eq(t, luaH_psetshortstr(h, key, &v), HFIRSTNODE, "black again: node 0's code, 3")
    h.marked = white
    free_table(L, h)
    free(key)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * The checks, on the state made here
 */

empty_tables_have_nothing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_empty_table(t, L)
}

sequences_go_to_the_array_part #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_sequence(t, L)
}

other_keys_go_to_the_hash_part #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_hash_keys(t, L)
}

float_keys_are_normalized #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_float_keys(t, L)
}

borders_are_found_in_both_parts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_borders(t, L)
}

resizing_keeps_every_entry #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_resize(t, L)
}

hash_parts_survive_churn #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_hash_churn(t, L)
}

presets_and_finishes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_pset(t, L)
}

borders_are_searched_in_the_hash_part #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_hash_search(t, L)
}

border_search_reaches_maxinteger #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_hash_search_max(t, L)
}

shrinking_into_a_used_hash_part #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_shrink_into_used_hash(t, L)
}

finishset_takes_every_code #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_finishset_codes(t, L)
}

psetshortstr_leaves_barriers_to_the_caller #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    return check_psetshortstr_barrier(t, L)
}

/** Short strings with one hash all collide; each is still found, and a rehash keeps them. */
colliding_short_strings_are_chained #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L :: fake_table_state()
    defer free_fake_table_state(L)
    debt :: G(L).GCdebt
    h :: new_table(t, L) or_return .Ok
    strings : ptr[mut TString][24]
    for i in 0..<24 {
        // 16 with the same hash, 8 with their own
        strings[i] = fake_shortstr(L, if i < 16 { 7 } else { cast[u32](i) * 977 })
    }
    for s, i in strings {
        key : TValue
        setsvalue(null, &key, s)
        set_key(t, L, h, &key, cast[lua_Integer](i))
    }
    testing.expect_eq(t, sizenode(h), 32, "24 keys rehash to 32 nodes")
    for s, i in strings {
        res : TValue
        testing.expect_eq(t, luaH_getshortstr(h, s, &res), LUA_VNUMINT, "each string is found")
        testing.expect_eq(t, res.value_.i, cast[lua_Integer](i), "with its value")
        testing.expect_eq(t, luaH_getstr(h, s, &res), LUA_VNUMINT, "through luaH_getstr too")
    }
    absent :: fake_shortstr(L, 7)
    res : TValue
    testing.expect_eq(t, luaH_getshortstr(h, absent, &res), LUA_VABSTKEY, "a string with the same hash but not there")
    testing.expect_eq(t, count_entries(t, L, h), 24, "next finds all 24")
    // psetshortstr updates a key that's there, and inserts one that isn't when there's room
    v : TValue
    setivalue(&v, 99)
    testing.expect_eq(t, luaH_psetshortstr(h, strings[3], &v), HOK, "an update")
    testing.expect_eq(t, luaH_psetshortstr(h, absent, &v), HOK, "an insert into a free node, with no metatable")
    testing.expect_eq(t, luaH_getshortstr(h, absent, &res), LUA_VNUMINT, "found after")
    free_table(L, h)
    testing.expect_eq(t, G(L).GCdebt, debt, "every byte is given back")
    for s in strings {
        free(s)
    }
    free(absent)
    return .Ok
}
