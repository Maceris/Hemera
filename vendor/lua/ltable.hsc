package lua

import intrinsics from "base:intrinsics"
import math from "std:math"

/*
 * ltable.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua tables (hash)
 *
 * Where the port differs from upstream (README, Types):
 * - t.node is a view of sizenode(t) nodes. A node upstream holds as a Node pointer (a main position, a free position,
 *   a link in a chain) is its index in t.node here, an i32, -1 for upstream's NULL; gnode(t, i) checks i against the
 *   view's count (`// Bounds:`), since the prover can't see that lmod(h, sizenode(t)) and a chain's links stay below
 *   it.
 * - A value slot (upstream's const TValue *, from the getters) is still a pointer; where upstream subtracts t->node
 *   from it to get the node's index, nodeindex does the subtraction on the addresses.
 * - 'lastfree', kept in a Limbox before the nodes as upstream, is the index of the node it points to.
 * - The dummy node is global_State's dummynode, not a static.
 * - t.array is a rawptr, between the values (laid out backwards before it), the length hint and the tags, as upstream;
 *   getArrTag, getArrVal and lenhint do upstream's address arithmetic on it, and every caller checks its index
 *   against t.asize first, as upstream does.
 */

/** Whether all of ltable.c is ported. */
LTABLE_PORTED :: true

/*
 ** Implementation of tables (aka arrays, objects, or hash tables).
 ** Tables keep its elements in two parts: an array part and a hash part.
 ** Non-negative integer keys are all candidates to be kept in the array
 ** part. The actual size of the array is the largest 'n' such that
 ** more than half the slots between 1 and n are in use.
 ** Hash uses a mix of chained scatter table with Brent's variation.
 ** A main invariant of these tables is that, if an element is not
 ** in its main position (i.e. the 'original' position that its hash gives
 ** to it), then the colliding element is in its own main position.
 ** Hence even when the load factor reaches 100%, performance remains good.
 */

/*
 ** Only hash parts with at least 2^LIMFORLAST have a 'lastfree' field
 ** that optimizes finding a free slot. That field is stored just before
 ** the array of nodes, in the same block. Smaller tables do a complete
 ** search when looking for a free slot.
 */

/** log2 of the smallest hash part with a 'lastfree' field (8 nodes). */
LIMFORLAST :: 3

/*
 ** The union 'Limbox' stores 'lastfree' and ensures that what follows it
 ** is properly aligned to store a Node.
 */
Limbox_aux :: struct {
    dummy : ptr[mut Node]?,
    follows_pNode : Node,
}

Limbox :: struct {
    // Upstream: Node *lastfree; the index in t.node of the node it points to here, sizenode(t) for one past the end
    lastfree : u32,
    /*
     * Upstream: an addition (budget). The state whose budget a long walk of the chains is charged to (chaincharge):
     * the getters have no lua_State, and only a hash part with a Limbox (8 nodes or more) can hold a chain longer than
     * CHAINFREE nodes. Upstream's Limbox is a union of lastfree and padding to a Node's alignment (8 bytes); this one
     * is 16, still a multiple of it.
     */
    g : ptr[mut global_State]?,
}

/** Whether t's hash part has a 'lastfree' field before its nodes. */
haslastfree :: fn(t : ptr[Table]) -> bool {
    return t.lsizenode >= LIMFORLAST
}

/**
 * t's 'lastfree' field, in the Limbox before its nodes; t must have one (haslastfree).
 *
 * @return The field: the index of the node below which free nodes are still looked for.
 */
getlastfree :: fn(t : ptr[Table]) -> ptr[mut Limbox] {
    lua_assert(haslastfree(t))
    return cast[ptr[mut Limbox]](cast[rawptr](t.node.data) - size_of(Limbox))
}

/*
 * Upstream: an addition (budget). Integer and float keys hash with no seed (hashint, l_hashfloat), so a script can
 * choose thousands of keys of one main position, and every lookup or insertion of such a key walks their whole chain.
 * A walk past CHAINFREE links is charged to the budget, a step for each CHAINNODES links walked, as an allocation's
 * bytes are (luai_budgetbytes): after the walk, never raising, the budget down to 0 at most, so the next instruction or
 * library check raises "budget exceeded". The hashes, the nodes' layout and pairs' order stay upstream's. With no
 * budget a walk costs a count of its links and a comparison after it.
 */

/**
 * The links of a chain a walk follows for free: as many as ordinary tables' walks reach, so they're never charged
 * (measured on full hash parts of 2^17 random integer, float and string keys, where a few walks reach 5 to 8).
 */
// Upstream: an addition (budget)
CHAINFREE : u32 : 8

/**
 * The links of a chain walked for each budget step: measured on the port (-O2, lua_assert off, x86-64), a long chain
 * takes about 2.3 ns a link, and a plain loop's instruction (with a count hook) about 4.2 ns.
 */
// Upstream: an addition (budget)
CHAINNODES : u32 : 2

/**
 * Charges the budget of t's state for a walk of t's chains that followed walked links, more than CHAINFREE (so t has a
 * Limbox): a step for each CHAINNODES links. Never raises; with no budget, or a budget already spent, it does nothing.
 */
// Upstream: an addition (budget)
chaincharge :: fn(t : ptr[Table], walked : u32) {
    g := getlastfree(t).g or_return void
    if g.budget > 0 {
        budgetdebit(g, cast[i64](walked / CHAINNODES))
    }
}

/**
 * The empty entries of an array part luaH_next goes over for each budget step (nextcharge): measured on the port (-O2,
 * lua_assert off, x86-64), it skips one in about 0.2 ns, and a plain loop's instruction (with a count hook) takes
 * about 4.2 ns.
 */
// Upstream: an addition (budget)
NEXTTAGS : u32 : 16

/** The empty nodes of a hash part luaH_next goes over for each budget step (nextcharge): about 0.55 ns each. */
// Upstream: an addition (budget)
NEXTNODES : u32 : 8

/**
 * The empty entries luaH_next goes over for free (nextcharge): more than a traversal of an ordinary table skips at once
 * (measured on full hash parts of 2^17 random integer, float and string keys, where some skips pass 8).
 */
// Upstream: an addition (budget)
NEXTFREE : u32 : 16

/**
 * Takes steps off g's budget, which must be above 0, as luai_budgetbytes does: down to 0 at most, never raising, so
 * the next instruction or library check raises "budget exceeded" once it's 0.
 */
// Upstream: an addition (budget)
budgetdebit :: fn(g : ptr[mut global_State], steps : i64) {
    g.budget = if steps >= g.budget { 0 } else { g.budget - steps }
}

/*
 ** MAXABITS is the largest integer such that 2^MAXABITS fits in an
 ** unsigned int.
 */
MAXABITS :: 31

/*
 ** MAXASIZEB is the maximum number of elements in the array part such
 ** that the size of the array fits in 'size_t'. (See 'concretesize'.)
 */
// Upstream: 5.5.1 bug 5's follow-up (commit 4510575c7e), the hint's unsigned taken out first
MAXASIZEB : usize : (MAX_SIZET - size_of(u32)) / (size_of(Value) + 1)

/*
 ** MAXASIZE is the maximum size of the array part. It is the minimum
 ** between 2^MAXABITS and MAXASIZEB.
 */
MAXASIZE : u32 : 1 << MAXABITS // Upstream: the smaller of this and MAXASIZEB, which is far larger with a 64-bit size_t

/*
 ** MAXHBITS is the largest integer such that 2^MAXHBITS fits in a
 ** signed int.
 */
MAXHBITS :: MAXABITS - 1

/*
 ** MAXHSIZE is the maximum size of the hash part. It is the minimum
 ** between 2^MAXHBITS and the maximum size such that, measured in bytes,
 ** it fits in a 'size_t'.
 */
MAXHSIZE : i32 : 1 << MAXHBITS // Upstream: luaM_limitN(1 << MAXHBITS, Node), which is 1 << MAXHBITS with a 64-bit size_t

/*
 * ltable.h's macros
 */

/**
 * The node at index i of t's hash part (gnode).
 *
 * @param i The node's index: from 0 to sizenode(t) - 1.
 * @return The node; ends the program for an index past the hash part, which upstream's hashing and chains rule out.
 */
gnode :: fn(t : ptr[Table], i : i32) -> ptr[mut Node] {
    /*
     * Bounds: every index is lmod(h, sizenode(t)), a remainder by a size below it, or a chain's link, all below
     * t.node.count
     */
    if i < 0 || cast[usize](i) >= t.node.count {
        node_overrun()
    }
    return &t.node[i]
}

/** Ends the program for a node index past a table's hash part, which upstream's hashing and chains rule out. */
node_overrun :: fn(location := #caller_location) #never_returns {
    abort_state("a node index past a table's hash part", location)
}

/** n's value (gval). */
gval :: fn(n : ptr[mut Node]) -> ptr[mut TValue] {
    return &n.i_val
}

/** n's link to the next node of its chain, as an offset in nodes; 0 ends the chain (gnext). */
gnext :: fn(n : ptr[Node]) -> i32 {
    return n.u.next
}

/** Sets n's link to the next node of its chain (gnext as an lvalue). */
setgnext :: fn(n : ptr[mut Node], next : i32) {
    n.u.next = next
}

/*
 ** Clears all bits from 'flags' that represent absent metamethods. (The
 ** absence of a metamethod is cached in 'flags'. Each assignment to
 ** a table field can create a new metamethod, so it must invalidate
 ** that cache.)
 */

/** Forgets which metamethods t's metatable lacks (invalidateTMcache): every assignment may make one. */
invalidateTMcache :: fn(t : ptr[mut Table]) {
    t.flags &= ~maskflags
}

/*
 ** Bit BITDUMMY set in 'flags' means the table is using the dummy node
 ** for its hash part.
 */

/** The bit of Table.flags that says the table's hash part is the dummy node. */
BITDUMMY : lu_byte : 1 << 6

/** Every bit of Table.flags but BITDUMMY. */
NOTBITDUMMY : lu_byte : ~BITDUMMY

/** Whether t's hash part is the dummy node: it has none. */
isdummy :: fn(t : ptr[Table]) -> bool {
    return (t.flags & BITDUMMY) != 0
}

/** Marks t's hash part as its own nodes. */
setnodummy :: fn(t : ptr[mut Table]) {
    t.flags &= NOTBITDUMMY
}

/** Marks t's hash part as the dummy node. */
setdummy :: fn(t : ptr[mut Table]) {
    t.flags |= BITDUMMY
}

/* allocated size for hash nodes */

/** How many nodes t's hash part has allocated: 0 for the dummy node. */
allocsizenode :: fn(t : ptr[Table]) -> i32 {
    return if isdummy(t) { 0 } else { sizenode(t) }
}

/** The node whose value v is: a node's value is at its start (nodefromval). */
nodefromval :: fn(v : ptr[TValue]) -> ptr[Node] {
    return cast[ptr[Node]](v)
}

/**
 * The index in t's hash part of node n, which must be one of its nodes: upstream's n - t->node.
 *
 * @return From 0 to sizenode(t) - 1.
 */
nodeindex :: fn(t : ptr[Table], n : ptr[Node]) -> i32 {
    // Upstream: pointer subtraction; the addresses' difference here, which only gives the index
    offset :: cast[usize](cast[rawptr](n)) - cast[usize](cast[rawptr](t.node.data))
    i :: cast[i32](offset / size_of(Node))
    lua_assert(offset % size_of(Node) == 0 && i >= 0 && i < sizenode(t))
    return i
}

/**
 * t[k] for an integer k, looked up in the array part when it's there (luaH_fastgeti).
 *
 * @param res Where the value goes when there's one; untouched when the key is absent.
 * @return The value's tag: an empty one (tagisempty) when the key is absent.
 */
luaH_fastgeti :: fn(t : ptr[mut Table], k : lua_Integer, res : ptr[mut TValue]) -> lu_byte {
    h := t
    u := l_castS2U(k) - 1
    if u < cast[lua_Unsigned](h.asize) {
        tag := getArrTag(h, cast[u32](u))^
        if !tagisempty(tag) {
            farr2val(h, cast[u32](u), tag, res)
        }
        return tag
    }
    return luaH_getint(h, k, res)
}

/**
 * Sets t[k] for an integer k, in the array part when it's there and no __newindex can apply (luaH_fastseti).
 *
 * @return HOK when it's set; otherwise the code luaH_finishset takes: ~u for the array part's empty slot u (negative),
 *     or luaH_psetint's code.
 */
luaH_fastseti :: fn(t : ptr[mut Table], k : lua_Integer, val : ptr[mut TValue]) -> i32 {
    h := t
    u := l_castS2U(k) - 1
    if u < cast[lua_Unsigned](h.asize) {
        tag := getArrTag(h, cast[u32](u))
        if checknoTM(h.metatable, .TM_NEWINDEX) || !tagisempty(tag^) {
            fval2arr(h, cast[u32](u), tag, val)
            return HOK
        }
        return ~cast[i32](u)
    }
    return luaH_psetint(h, k, val)
}

// results from get/pset

HOK        :: 0
HNOTFOUND  :: 1
HNOTATABLE :: 2
HFIRSTNODE :: 3

/*
 ** 'luaH_get*' operations set 'res', unless the value is absent, and
 ** return the tag of the result.
 ** The 'luaH_pset*' (pre-set) operations set the given value and return
 ** HOK, unless the original value is absent. In that case, if the key
 ** is really absent, they return HNOTFOUND. Otherwise, if there is a
 ** slot with that key but with no value, 'luaH_pset*' return an encoding
 ** of where the key is (usually called 'hres'). (pset cannot set that
 ** value because there might be a metamethod.) If the slot is in the
 ** hash part, the encoding is (HFIRSTNODE + hash index); if the slot is
 ** in the array part, the encoding is (~array index), a negative value.
 ** The value HNOTATABLE is used by the fast macros to signal that the
 ** value being indexed is not a table.
 ** (The size for the array part is limited by the maximum power of two
 ** that fits in an unsigned integer; that is INT_MAX+1. So, the C-index
 ** ranges from 0, which encodes as -1, to INT_MAX, which encodes as
 ** INT_MIN. The size of the hash part is limited by the maximum power of
 ** two that fits in a signed integer; that is (INT_MAX+1)/2. So, it is
 ** safe to add HFIRSTNODE to any index there.)
 */

/*
 ** The array part of a table is represented by an inverted array of
 ** values followed by an array of tags, to avoid wasting space with
 ** padding. In between them there is an unsigned int, explained later.
 ** The 'array' pointer points between the two arrays, so that values are
 ** indexed with negative indices and tags with non-negative indices.
 *
 *           Values                              Tags
 * --------------------------------------------------------
 * ...  |   Value 1     |   Value 0     |unsigned|0|1|...
 * --------------------------------------------------------
 *                                     ^ t->array
 *
 ** All accesses to 't->array' should be through the macros 'getArrTag'
 ** and 'getArrVal'.
 */

/**
 * The tag of the array part's slot k (getArrTag); k must be below t.asize, which every caller checks first.
 *
 * @param k The slot's C index: the key minus 1.
 */
getArrTag :: fn(t : ptr[Table], k : u32) -> ptr[mut lu_byte] {
    lua_assert(k < t.asize)
    return cast[ptr[mut lu_byte]](t.array + size_of(u32) + cast[usize](k))
}

/**
 * The value of the array part's slot k (getArrVal); k must be below t.asize, which every caller checks first.
 *
 * @param k The slot's C index: the key minus 1.
 */
getArrVal :: fn(t : ptr[Table], k : u32) -> ptr[mut Value] {
    lua_assert(k < t.asize)
    return cast[ptr[mut Value]](t.array - (1 + cast[usize](k)) * size_of(Value))
}

/*
 ** The unsigned between the two arrays is used as a hint for #t;
 ** see luaH_getn. It is stored there to avoid wasting space in
 ** the structure Table for tables with no array part.
 */

/** The array part's length hint (lenhint), between the values and the tags; t must have an array part. */
lenhint :: fn(t : ptr[Table]) -> ptr[mut u32] {
    lua_assert(t.asize > 0)
    return cast[ptr[mut u32]](t.array)
}

/*
 ** Move TValues to/from arrays, using C indices
 */

/** Copies the array part's slot k, which must be below t.asize, into val (arr2obj). */
arr2obj :: fn(h : ptr[Table], k : u32, val : ptr[mut TValue]) {
    val.tt_ = getArrTag(h, k)^
    val.value_ = getArrVal(h, k)^
}

/** Copies val into the array part's slot k, which must be below t.asize (obj2arr). */
obj2arr :: fn(h : ptr[Table], k : u32, val : ptr[TValue]) {
    getArrTag(h, k)^ = val.tt_
    getArrVal(h, k)^ = val.value_
}

/*
 ** Often, we need to check the tag of a value before moving it. The
 ** following macros also move TValues to/from arrays, but receive the
 ** precomputed tag value or address as an extra argument.
 */

/** Copies the array part's slot k, whose tag is tag, into res (farr2val); k must be below t.asize. */
farr2val :: fn(h : ptr[Table], k : u32, tag : lu_byte, res : ptr[mut TValue]) {
    res.tt_ = tag
    res.value_ = getArrVal(h, k)^
}

/** Copies val into the array part's slot k, whose tag is at tag, (fval2arr); k must be below t.asize. */
fval2arr :: fn(h : ptr[Table], k : u32, tag : ptr[mut lu_byte], val : ptr[TValue]) {
    tag^ = val.tt_
    getArrVal(h, k)^ = val.value_
}

/*
 ** When the original hash value is good, hashing by a power of 2
 ** avoids the cost of '%'.
 */

/** The main position of hash n: its low bits (hashpow2). */
hashpow2 :: fn(t : ptr[Table], n : u32) -> i32 {
    return lmod(n, sizenode(t))
}

/*
 ** for other types, it is better to avoid modulo by power of 2, as
 ** they can have many 2 factors.
 */

/** The main position of hash n: its remainder by an odd number below the size (hashmod). */
hashmod :: fn(t : ptr[Table], n : u64) -> i32 {
    return cast[i32](n % cast[u64]((cast[u32](sizenode(t)) - 1) | 1))
}

/** The main position of a string, by its hash (hashstr). */
hashstr :: fn(t : ptr[Table], str : ptr[TString]) -> i32 {
    return hashpow2(t, str.hash)
}

/** The main position of a boolean, p 0 or 1 (hashboolean). */
hashboolean :: fn(t : ptr[Table], p : u32) -> i32 {
    return hashpow2(t, p)
}

/** The main position of a pointer, by its address's low bits (hashpointer). */
hashpointer :: fn(t : ptr[Table], p : rawptr) -> i32 {
    return hashmod(t, cast[u64](point2uint(p)))
}

/*
 ** Common hash part for tables with empty hash parts. That allows all
 ** tables to have a hash part, avoiding an extra check ("is there a hash
 ** part?") when indexing. Its sole node has an empty value and a key
 ** (DEADKEY, NULL) that is different from any valid TValue.
 */

/**
 * The dummy node (upstream's dummynode): global_State's, set to upstream's dummynode_ (an empty value, and a dead key
 * no valid TValue equals) each time a table takes it, so it's right however g was made.
 */
dummynode :: fn(L : ptr[mut lua_State]) -> mut Node[] {
    // Upstream: a static const Node; global_State's here (README, Types), and never written but by this
    g := G(L)
    d := &g.dummynode[0]
    d.u.value_.gc = null
    d.u.tt_ = LUA_VEMPTY
    d.u.key_tt = LUA_TDEADKEY
    d.u.next = 0
    d.u.key_val.gc = null
    return view_of(d, 1)
}

/** What a lookup gives for a key that's absent (absentkey). */
absentkey :: ABSTKEYCONSTANT

/*
 ** Hash for integers. To allow a good hash, use the remainder operator
 ** ('%'). If integer fits as a non-negative int, compute an int
 ** remainder, which is faster. Otherwise, use an unsigned-integer
 ** remainder, which uses all bits and ensures a non-negative result.
 */

/** The main position of integer key i: its index in t.node. */
hashint :: fn(t : ptr[Table], i : lua_Integer) -> i32 {
    ui := l_castS2U(i)
    if ui <= cast[lua_Unsigned](0x7FFF_FFFF) {
        // INT_MAX
        return cast[i32](ui) % ((sizenode(t) - 1) | 1)
    }
    return hashmod(t, ui)
}

/*
 ** Hash for floating-point numbers.
 ** The main computation should be just
 **     n = frexp(n, &i); return (n * INT_MAX) + i
 ** but there are some numerical subtleties.
 ** In a two-complement representation, INT_MAX may not have an exact
 ** representation as a float, but INT_MIN does; because the absolute
 ** value of 'frexp' is smaller than 1 (unless 'n' is inf/NaN), the
 ** absolute value of the product 'frexp * -INT_MIN' is smaller or equal
 ** to INT_MAX. Next, the use of 'unsigned int' avoids overflows when
 ** adding 'i'; the use of '~u' (instead of '-u') avoids problems with
 ** INT_MIN.
 */

/**
 * A float key's hash: its fraction scaled to an int, plus its exponent.
 *
 * @return From 0 to INT_MAX; 0 for infinities and NaN.
 */
l_hashfloat :: fn(n : lua_Number) -> u32 {
    fraction, i :: math.fraction_and_exponent(n)
    scaled :: fraction * 2147483648.0 // -cast_num(INT_MIN)
    ni : lua_Integer = 0
    if !lua_numbertointeger(scaled, &ni) {
        // is 'n' inf/-inf/NaN?
        lua_assert(luai_numisnan(scaled) || abs(scaled) == math.infinity_64())
        return 0
    }
    // normal case
    u :: bit_cast[u32](i) + cast[u32](ni)
    return if u <= 0x7FFF_FFFF { u } else { ~u }
}

/*
 ** returns the 'main' position of an element in a table (that is,
 ** the index of its hash value).
 */

/**
 * The main position of key in t: the node its hash gives.
 *
 * @param key Any value but nil, and a float only if it has no integer value (those are normalized to integers).
 * @return The node's index in t.node.
 */
mainpositionTV :: fn(t : ptr[Table], key : ptr[TValue]) -> i32 {
    // Upstream: a Node pointer; its index here
    tag :: cast[lu_byte](ttypetag(key))
    if tag == LUA_VNUMINT {
        i :: ivalue(key)
        return hashint(t, i)
    }
    else if tag == LUA_VNUMFLT {
        n :: fltvalue(key)
        return hashmod(t, cast[u64](l_hashfloat(n)))
    }
    else if tag == LUA_VSHRSTR {
        ts :: tsvalue(key)
        return hashstr(t, ts)
    }
    else if tag == LUA_VLNGSTR {
        ts :: tsvalue(key)
        return hashpow2(t, luaS_hashlongstr(ts))
    }
    else if tag == LUA_VFALSE {
        return hashboolean(t, 0)
    }
    else if tag == LUA_VTRUE {
        return hashboolean(t, 1)
    }
    else if tag == LUA_VLIGHTUSERDATA {
        p :: pvalue(key)
        return hashpointer(t, p)
    }
    else if tag == LUA_VLCF {
        f :: fvalue(key)
        return hashpointer(t, cast[rawptr](f))
    }
    o :: gcvalue(key)
    return hashpointer(t, cast[rawptr](o))
}

/** The main position of the key of node nd, in t (mainpositionfromnode). */
mainpositionfromnode :: fn(t : ptr[Table], nd : ptr[Node]) -> i32 {
    key : TValue
    getnodekey(null, &key, nd)
    return mainpositionTV(t, &key)
}

/*
 ** Check whether key 'k1' is equal to the key in node 'n2'. This
 ** equality is raw, so there are no metamethods. Floats with integer
 ** values have been normalized, so integers cannot be equal to
 ** floats. It is assumed that 'eqshrstr' is simply pointer equality,
 ** so that short strings are handled in the default case.  The flag
 ** 'deadok' means to accept dead keys as equal to their original values.
 ** (Only collectable objects can produce dead keys.) Note that dead
 ** long strings are also compared by identity.  Once a key is dead,
 ** its corresponding value may be collected, and then another value
 ** can be created with the same address. If this other value is given
 ** to 'next', 'equalkey' will signal a false positive. In a regular
 ** traversal, this situation should never happen, as all keys given to
 ** 'next' came from the table itself, and therefore could not have been
 ** collected. Outside a regular traversal, we have garbage in, garbage
 ** out. What is relevant is that this false positive does not break
 ** anything.  (In particular, 'next' will return some other valid item
 ** on the table or nil.)
 */

/**
 * Whether key k1 equals node n2's key, raw (no metamethods).
 *
 * @param deadok Nonzero to take a dead key as equal to the collectable value it was.
 * @return 1 when equal, 0 when not.
 */
equalkey :: fn(k1 : ptr[TValue], n2 : ptr[Node], deadok : i32) -> i32 {
    if rawtt(k1) != keytt(n2) {
        // not the same variants?
        if keyisshrstr(n2) && ttislngstring(k1) {
            // an external string can be equal to a short-string key
            return luaS_eqstr(tsvalue(k1), keystrval(n2))
        }
        else if deadok != 0 && keyisdead(n2) && iscollectable(k1) {
            // a collectable value can be equal to a dead key
            return if gcvalue(k1) == gckey(n2) { 1 } else { 0 }
        }
        else {
            return 0 // otherwise, different variants cannot be equal
        }
    }
    // equal variants
    tag :: keytt(n2)
    equal := false
    if tag == LUA_VNIL || tag == LUA_VFALSE || tag == LUA_VTRUE {
        equal = true
    }
    else if tag == LUA_VNUMINT {
        equal = ivalue(k1) == keyival(n2)
    }
    else if tag == LUA_VNUMFLT {
        equal = fltvalue(k1) == keyval(n2).n // luai_numeq
    }
    else if tag == LUA_VLIGHTUSERDATA {
        equal = pvalue(k1) == keyval(n2).p
    }
    else if tag == LUA_VLCF {
        equal = fvalue(k1) == keyval(n2).f
    }
    else if tag == ctb(LUA_VLNGSTR) {
        return luaS_eqstr(tsvalue(k1), keystrval(n2))
    }
    else {
        equal = gcvalue(k1) == gckey(n2)
    }
    return if equal { 1 } else { 0 }
}

/*
 ** "Generic" get version. (Not that generic: not valid for integers,
 ** which may be in array part, nor for floats with integral values.)
 ** See explanation about 'deadok' in function 'equalkey'.
 */

/**
 * The value slot of key in t's hash part (getgeneric). Not for integers, which may be in the array part, nor for floats
 * with integer values.
 *
 * @param deadok Nonzero to match a dead key too (equalkey).
 * @return The slot in its node, or &absentkey when the key isn't there.
 */
getgeneric :: fn(t : ptr[mut Table], key : ptr[TValue], deadok : i32) -> ptr[TValue] {
    n := mainpositionTV(t, key)
    walked : u32 = 0 // Upstream: an addition (budget), the links followed
    loop {
        // check whether 'key' is somewhere in the chain
        if equalkey(key, gnode(t, n), deadok) != 0 {
            break // that's it
        }
        nx :: gnext(gnode(t, n))
        if nx == 0 {
            n = -1 // Upstream: an addition (budget), not found
            break
        }
        n += nx
        walked += 1
    }
    // Upstream: returns in the loop; here a long walk is charged first (budget, an addition)
    if walked > CHAINFREE {
        chaincharge(t, walked)
    }
    return if n < 0 { &absentkey } else { gval(gnode(t, n)) }
}

/*
 ** Return the index 'k' (converted to an unsigned) if it is inside
 ** the range [1, limit].
 */

/** k as an unsigned when it's from 1 to limit; 0 otherwise. */
checkrange :: fn(k : lua_Integer, limit : u32) -> u32 {
    return if l_castS2U(k) - 1 < cast[lua_Unsigned](limit) { cast[u32](k) } else { 0 }
}

/*
 ** Return the index 'k' if 'k' is an appropriate key to live in the
 ** array part of a table, 0 otherwise.
 */

/** k when it may be a key of an array part (from 1 to MAXASIZE); 0 otherwise (arrayindex). */
arrayindex :: fn(k : lua_Integer) -> u32 {
    return checkrange(k, MAXASIZE)
}

/*
 ** Check whether an integer key is in the array part of a table and
 ** return its index there, or zero.
 */

/** k when it's a key of t's array part (from 1 to t.asize); 0 otherwise (ikeyinarray). */
ikeyinarray :: fn(t : ptr[Table], k : lua_Integer) -> u32 {
    return checkrange(k, t.asize)
}

/*
 ** Check whether a key is in the array part of a table and return its
 ** index there, or zero.
 */

/** key's integer when it's a key of t's array part (from 1 to t.asize); 0 otherwise. */
keyinarray :: fn(t : ptr[mut Table], key : ptr[TValue]) -> u32 {
    return if ttisinteger(key) { ikeyinarray(t, ivalue(key)) } else { 0 }
}

/*
 ** returns the index of a 'key' for table traversals. First goes all
 ** elements in the array part, then elements in the hash part. The
 ** beginning of a traversal is signaled by 0.
 */

/**
 * Where key is in a traversal of t: 0 for nil (the start), its integer for the array part's keys (1 to asize), and
 * asize plus its node's index plus 1 for the hash part's.
 *
 * @return The index; raises "invalid key to 'next'" for a key t doesn't have (dead keys included).
 */
findindex :: fn(L : ptr[mut lua_State], t : ptr[mut Table], key : ptr[mut TValue], asize : u32) -> Result[u32, Thrown] {
    if ttisnil(key) {
        return .Ok(0) // first iteration
    }
    i := keyinarray(t, key)
    if i != 0 {
        // is 'key' inside array part?
        return .Ok(i) // yes; that's the index
    }
    n :: getgeneric(t, key, 1)
    if isabstkey(n) {
        return .Error(luaG_runerror(L, "invalid key to 'next'")) // key not found
    }
    i = cast[u32](nodeindex(t, nodefromval(n))) // key index in hash table
    // hash elements are numbered after array ones
    return .Ok((i + 1) + asize)
}

/**
 * The entry after the key in stack slot key, for a traversal (lua_next): its key goes in slot key, its value in slot
 * key + 1. Array part first, then hash part.
 *
 * @param key A stack slot holding nil to start, or the key the traversal last gave.
 * @return 1 with the entry set, 0 when there are no more; raises "invalid key to 'next'" for a key not in t.
 */
luaH_next :: fn(L : ptr[mut lua_State], t : ptr[mut Table], key : StkId) -> Result[i32, Thrown] {
    asize :: t.asize
    i := findindex(L, t, s2v(L, key), asize)? // find original key
    first :: i // Upstream: an addition (budget), where the search starts (nextcharge)
    loop {
        // try first array part
        tag :: getArrTag(t, i)^
        if !tagisempty(tag) {
            // a non-empty entry?
            setivalue(s2v(L, key), cast[lua_Integer](i) + 1)
            farr2val(t, i, tag, s2v(L, key + 1))
            nextcharge(L, first, i, asize) // Upstream: an addition (budget)
            return .Ok(1)
        }
        i += 1
    }
    while i < asize
    i -= asize
    loop {
        // hash part
        n :: gnode(t, cast[i32](i))
        if !isempty(gval(n)) {
            // a non-empty entry?
            getnodekey(L, s2v(L, key), n)
            setobj2s(L, key + 1, gval(n))
            nextcharge(L, first, i + asize, asize) // Upstream: an addition (budget)
            return .Ok(1)
        }
        i += 1
    }
    while i < cast[u32](sizenode(t))
    nextcharge(L, first, i + asize, asize) // Upstream: an addition (budget)
    return .Ok(0) // no more elements
}

/**
 * Charges the budget of L's state for the empty entries luaH_next went over, from traversal index first to reached
 * (array part's entries below asize, then the hash part's), when they're more than NEXTFREE: a step for each NEXTTAGS
 * array entries and each NEXTNODES nodes. A traversal goes over each entry once, but a `next` from the same key again
 * and again (from nil, before a million empty slots) went over them each time, charged one call. Never raises
 * (budgetdebit).
 */
// Upstream: an addition (budget)
nextcharge :: fn(L : ptr[mut lua_State], first : u32, reached : u32, asize : u32) {
    if reached - first > NEXTFREE && G(L).budget > 0 {
        tags :: min(reached, asize) - min(first, asize)
        nodes :: if reached > max(first, asize) { reached - max(first, asize) } else { 0 } // none when it ends in the array
        budgetdebit(G(L), cast[i64](tags / NEXTTAGS) + cast[i64](nodes / NEXTNODES))
    }
}

/* Extra space in Node array if it has a lastfree entry */

/** The bytes before t's nodes in their block: a Limbox when t has a 'lastfree' field (extraLastfree). */
extraLastfree :: fn(t : ptr[Table]) -> usize {
    return if haslastfree(t) { size_of(Limbox) } else { 0 }
}

/* 'node' size in bytes */

/** The size in bytes of t's hash part's block: its nodes and its Limbox. */
sizehash :: fn(t : ptr[mut Table]) -> usize {
    return cast[usize](sizenode(t)) * size_of(Node) + extraLastfree(t)
}

/** Frees t's hash part, unless it's the dummy node; t.node is left as it was. */
freehash :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) {
    if !isdummy(t) {
        // get pointer to the beginning of Node array
        arr :: cast[rawptr](t.node.data) - extraLastfree(t)
        luaM_freemem(L, arr, sizehash(t))
    }
}

/*
 ** {=============================================================
 ** Rehash
 ** ==============================================================
 */

/*
 ** Structure to count the keys in a table.
 ** 'total' is the total number of keys in the table.
 ** 'na' is the number of *array indices* in the table (see 'arrayindex').
 ** 'deleted' is true if there are deleted nodes in the hash part.
 ** 'nums' is a "count array" where 'nums[i]' is the number of integer
 ** keys between 2^(i - 1) + 1 and 2^i. Note that 'na' is the summation
 ** of 'nums'.
 */
Counters :: struct {
    total   : u32,
    na      : u32,
    deleted : i32,
    nums    : u32[MAXABITS + 1],
}

/*
 ** Check whether it is worth to use 'na' array entries instead of 'nh'
 ** hash nodes. (A hash node uses ~3 times more memory than an array
 ** entry: Two values plus 'next' versus one value.) Evaluate with size_t
 ** to avoid overflows.
 */

/** Whether na array slots take no more memory than nh hash nodes would (arrayXhash). */
arrayXhash :: fn(na : u32, nh : u32) -> bool {
    return cast[usize](na) <= cast[usize](nh) * 3
}

/*
 ** Compute the optimal size for the array part of table 't'.
 ** This size maximizes the number of elements going to the array part
 ** while satisfying the condition 'arrayXhash' with the use of memory if
 ** all those elements went to the hash part.
 ** 'ct->na' enters with the total number of array indices in the table
 ** and leaves with the number of keys that will go to the array part;
 ** return the optimal size for the array part.
 */

/**
 * The best size for the array part, from ct's counts: a power of 2, or 0.
 *
 * @param ct Its na enters as how many keys are array indices, and leaves as how many of them go to the array part.
 */
computesizes :: fn(ct : ptr[mut Counters]) -> u32 {
    i := 0
    twotoi : u32 = 1 // 2^i (candidate for optimal size)
    a : u32 = 0 // number of elements smaller than 2^i
    na : u32 = 0 // number of elements to go to array part
    optimal : u32 = 0 // optimal size for array part
    /*
     * traverse slices while 'twotoi' does not overflow and total of array indices still can satisfy 'arrayXhash'
     * against the array size
     */
    loop {
        // Bounds: twotoi wraps to 0 at i == MAXABITS + 1, which ends the loop before
        if i > MAXABITS {
            break
        }
        nums :: ct.nums[i]
        a += nums
        if nums > 0 && arrayXhash(twotoi, a) {
            // grows array only if it gets more elements... ...while using "less memory"
            optimal = twotoi // optimal size (till now)
            na = a // all elements up to 'optimal' will go to array part
        }
        i += 1
        twotoi *= 2
    }
    while twotoi > 0 && arrayXhash(twotoi, ct.na)
    ct.na = na
    return optimal
}

/** Counts key in ct when it's an array index: in nums, by its slice, and in na. */
countint :: fn(key : lua_Integer, ct : ptr[mut Counters]) {
    k :: arrayindex(key)
    if k != 0 {
        // is 'key' an array index?
        lg :: luaO_ceillog2(k)
        // Bounds: k is at most MAXASIZE, 2^MAXABITS, so its ceillog2 is at most MAXABITS
        if lg > MAXABITS {
            abort_state("an array index past MAXASIZE")
        }
        ct.nums[lg] += 1 // count as such
        ct.na += 1
    }
}

/** Whether the array part's slot for key, from 1 to t.asize, is empty. */
arraykeyisempty :: fn(t : ptr[Table], key : u32) -> bool {
    tag :: getArrTag(t, key - 1)^
    return tagisempty(tag)
}

/*
 ** Count keys in array part of table 't'.
 */

/** Adds t's array part's keys to ct: in nums by slice, in total and in na. */
numusearray :: fn(t : ptr[Table], ct : ptr[mut Counters]) {
    ttlg : u32 = 1 // 2^lg
    ause : u32 = 0 // summation of 'nums'
    i : u32 = 1 // index to traverse all array keys
    asize :: t.asize
    // traverse each slice
    for lg in 0..=MAXABITS {
        lc : u32 = 0 // counter
        lim := ttlg
        if lim > asize {
            lim = asize // adjust upper limit
            if i > lim {
                break // no more elements to count
            }
        }
        // count elements in range (2^(lg - 1), 2^lg]
        loop {
            if !arraykeyisempty(t, i) {
                lc += 1
            }
            i += 1
        }
        while i <= lim
        ct.nums[lg] += lc
        ause += lc
        ttlg *= 2
    }
    ct.total += ause
    ct.na += ause
}

/*
 ** Count keys in hash part of table 't'. As this only happens during
 ** a rehash, all nodes have been used. A node can have a nil value only
 ** if it was deleted after being created.
 */

/** Adds t's hash part's keys to ct: total, and the array indices among them; sets deleted if any node was emptied. */
numusehash :: fn(t : ptr[Table], ct : ptr[mut Counters]) {
    i := sizenode(t)
    total : u32 = 0
    loop {
        i -= 1
        n :: gnode(t, i)
        if isempty(gval(n)) {
            lua_assert(!keyisnil(n)) // entry was deleted; key cannot be nil
            ct.deleted = 1
        }
        else {
            total += 1
            if keyisinteger(n) {
                countint(keyival(n), ct)
            }
        }
    }
    while i > 0
    ct.total += total
}

/*
 ** Convert an "abstract size" (number of slots in an array) to
 ** "concrete size" (number of bytes in the array).
 */

/** The bytes an array part of size slots takes: its values, its tags and the hint between them; 0 for 0. */
concretesize :: fn(size : u32) -> usize {
    if size == 0 {
        return 0
    }
    // space for the two arrays plus an unsigned in between
    return cast[usize](size) * (size_of(Value) + 1) + size_of(u32)
}

/*
 * Upstream: 5.5.1 bug 5 (commit 65c3845d78, with its follow-ups 9c85631ecd, 1ef81bdd6c and 4510575c7e): luaH_resize
 * allocates both new parts before it changes anything in the table, so an emergency collection while it allocates sees
 * the table whole. resizearray, setnodevector and exchangehashpart went with it.
 */

/*
 ** Allocate a new array part with the given size, or reuse the
 ** original array if the size fits. Raises an error if there is
 ** a memory allocation error. ('luaM_newblock' does that.)
 */

/**
 * The block for t's new array part of newasize slots: t's own when its size is already newasize, else a new one,
 * nothing in it set. t is left as it was.
 *
 * @return The block's start (concretesize(newasize) bytes), not the array pointer into it; null for size 0. Raises a
 *     memory error.
 */
allocarray :: fn(L : ptr[mut lua_State], t : ptr[mut Table], newasize : u32) -> Result[rawptr, Thrown] {
    if t.asize == newasize {
        // not changing size?
        if t.array == null {
            return .Ok(null) // Upstream: t->array - t->asize, NULL for no array
        }
        return .Ok(t.array - cast[usize](t.asize) * size_of(Value)) // keep original array
    }
    return luaM_newblock(L, concretesize(newasize))
}

/** Frees t's array part, if it has one; t is left as it was. */
freearray :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) {
    if t.array != null {
        luaM_freemem(L, t.array - cast[usize](t.asize) * size_of(Value), concretesize(t.asize))
    }
}

/*
 ** Copy the values from the array part of 'oldt' to the array part of
 ** 'newt'. (The number of elements to move is the smallest between
 ** how many elements there are in 'oldt' and how many elements fit in
 ** 'newt'.)
 */

/** Copies the first slots of oldt's array part, as many as both have, to newt's, values and tags (copyarray). */
copyarray :: fn(oldt : ptr[mut Table], newt : ptr[mut Table]) {
    oldasize :: oldt.asize
    if oldasize > 0 {
        // is there an old array?
        newasize :: newt.asize
        tomove :: if oldasize < newasize { oldasize } else { newasize }
        tomoveb :: concretesize(tomove) // size in bytes
        intrinsics.mem_copy_non_overlapping(
            cast[mut rawptr](newt.array - cast[usize](tomove) * size_of(Value)),
            oldt.array - cast[usize](tomove) * size_of(Value),
            tomoveb
        )
    }
}

/** Gives t the dummy node as its hash part: no nodes (setdummynode). */
setdummynode :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) {
    t.node = dummynode(L) // use common 'dummynode'
    t.lsizenode = 0
    setdummy(t) // signal that it is using dummy node
}

/** Makes t's first size nodes free: no next, a nil key, an empty value (inithashempty). */
inithashempty :: fn(t : ptr[mut Table], size : i32) {
    for i in 0..<size {
        // mark all entries as empty
        n :: gnode(t, i)
        setgnext(n, 0)
        setnilkey(n)
        setempty(gval(n))
    }
}

/*
 ** Creates an array for the hash part of a table with the given size.
 ** Returns a boolean, true iff there were no (allocation) errors. When
 ** this function is called, the new array part has been already
 ** allocated; so, if it allocates the new hash array successfully, no
 ** more errors are possible and the code is free to modify the table.
 */

/**
 * Gives t a new hash part of 2^lsize nodes, all free; the old one isn't freed. t is left as it was when there isn't
 * the memory.
 *
 * @param lsize 0 to MAXHBITS.
 * @return Whether it was allocated (false when there wasn't the memory, even after an emergency collection). Raises
 *     only what the emergency collection raises (luaM_realloc_).
 */
allochash :: fn(L : ptr[mut lua_State], t : ptr[mut Table], lsize : i32) -> Result[bool, Thrown] {
    size :: twoto(lsize) // number of entries in the new array
    if lsize < LIMFORLAST {
        /*
         * no 'lastfree' field?
         * Upstream: luaM_reallocvector(L, NULL, 0, size, Node)
         */
        newhash :: luaM_realloc_(L, null, 0, cast[usize](size) * size_of(Node))?
        if newhash == null {
            return .Ok(false) // allocation error
        }
        t.node = view_of(cast[ptr[mut Node]](newhash), cast[usize](size))
    }
    else {
        // must add space for lastfree and initialize it
        bsize :: cast[usize](size) * size_of(Node) + size_of(Limbox)
        newhash :: luaM_realloc_(L, null, 0, bsize)? // Upstream: luaM_reallocvector(L, NULL, 0, bsize, char)
        if newhash == null {
            return .Ok(false) // allocation error
        }
        t.node = view_of(cast[ptr[mut Node]](newhash + size_of(Limbox)), cast[usize](size))
        t.lsizenode = cast[lu_byte](lsize) // Upstream: set below; getlastfree reads it first here
        getlastfree(t).lastfree = cast[u32](size) // all positions are free
        getlastfree(t).g = G(L) // Upstream: an addition (budget), chaincharge's state
    }
    t.lsizenode = cast[lu_byte](lsize)
    setnodummy(t) // signal that it is not using dummy node
    inithashempty(t, size) // mark all entries as empty
    return .Ok(true) // no errors
}

/*
 ** Insert all elements from the hash part of 'ot' into table 't'.
 */

/** Inserts every entry of ot's hash part into t, which must have room for them. */
reinserthash :: fn(L : ptr[mut lua_State], ot : ptr[mut Table], t : ptr[mut Table]) {
    size :: sizenode(ot)
    for j in 0..<size {
        old :: gnode(ot, j)
        if !isempty(gval(old)) {
            // doesn't need barrier/invalidate cache, as entry was already present in the table
            k : TValue
            getnodekey(L, &k, old)
            newcheckedkey(t, &k, gval(old))
        }
    }
}

/*
 ** Insert into the hash part of table 'newt' the elements from the
 ** vanishing slice of the array part in 'oldt'.
 */

/**
 * Inserts oldt's array entries from newt's array size to oldt's into newt's hash part, which must have room for them.
 */
reinsertOldSlice :: fn(oldt : ptr[mut Table], newt : ptr[mut Table]) {
    oldasize :: oldt.asize
    newasize :: newt.asize
    for i in newasize..<oldasize {
        // traverse vanishing slice
        tag :: getArrTag(oldt, i)^
        if !tagisempty(tag) {
            // a non-empty entry?
            key : TValue
            aux : TValue
            setivalue(&key, l_castU2S(cast[lua_Unsigned](i)) + 1) // make the key
            farr2val(oldt, i, tag, &aux) // copy value into 'aux'
            insertkey(newt, &key, &aux) // insert entry into the hash part
        }
    }
}

/*
 ** Clear new slice of the array.
 */

/** Empties the array part's slots from oldasize to newasize. */
clearNewSlice :: fn(t : ptr[mut Table], oldasize : u32, newasize : u32) {
    for i in oldasize..<newasize {
        getArrTag(t, i)^ = LUA_VEMPTY
    }
}

/**
 * Frees the block allocarray gave for t's new array part of newasize slots, unless it's t's own (luaH_resize's
 * cleanup after its hash part's allocation failed).
 */
freeotherarray :: fn(L : ptr[mut lua_State], t : ptr[mut Table], otherarray : rawptr, newasize : u32) {
    if newasize != t.asize {
        // created a new array?
        luaM_freemem(L, otherarray, concretesize(newasize)) // free it
    }
}

/** freeotherarray, then gives thrown back: luaH_resize's cleanup when its hash part's allocation raised. */
freeotherarray_raised :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    otherarray : rawptr,
    newasize : u32,
    thrown : Thrown
) -> Thrown {
    freeotherarray(L, t, otherarray, newasize)
    return thrown // Hemera: `.Error(thrown)` in the caller's match arm isn't seen as moving it (E4035)
}

/*
 ** Resize table 't' for the new given sizes. Both allocations (for the
 ** array part and for the hash part) can fail, so the function first
 ** allocates both parts, before changing anything in the table.  If the
 ** first allocation, for the array part, fails, the allocation raised an
 ** error and that is it.  (We could reallocate the array part, but we
 ** still would need to move the elements to their new position, so the
 ** copy implicit in realloc would be a waste. Moreover, most allocators
 ** would allocate a new array anyway when the new size is double the old
 ** one, the most common case.)  Then it allocates a new hash part. Then,
 ** it handles the values of the vanishing array part (if any), first
 ** copying those that fit into the new array part and then inserting
 ** the others into the new hash part; then it frees the old array
 ** part. Finally, it reinserts the elements from the old hash part into
 ** the table and frees the old hash part.
 **
 ** Note that if the new size for the array part ('newasize') is equal to
 ** the old size, this function will do nothing with that part.
 */

/**
 * Resizes t to an array part of newasize slots and a hash part of at least nhsize nodes, keeping every entry. Both new
 * parts are allocated before t changes, so a collection while allocating (an emergency one) sees t as it was.
 *
 * @return Raises "table overflow" past MAXASIZE slots or MAXHSIZE nodes, or a memory error; t is then as it was.
 */
luaH_resize :: fn(L : ptr[mut lua_State], t : ptr[mut Table], newasize : u32, nhsize : u32) -> Result[void, Thrown] {
    origt : Table // to keep some of the original table's parts
    lhsize : i32 = if nhsize == 0 { 0 } else { cast[i32](luaO_ceillog2(nhsize)) }
    if newasize > MAXASIZE || lhsize > MAXHBITS || (1 << cast[u32](lhsize)) > MAXHSIZE {
        return .Error(luaG_runerror(L, "table overflow"))
    }
    origt.flags = t.flags
    origt.lsizenode = t.lsizenode
    origt.asize = t.asize
    origt.array = t.array
    origt.node = t.node
    otherarray :: allocarray(L, t, newasize)? // doesn't return if error
    if nhsize == 0 {
        // no hash part?
        setdummynode(L, t)
    }
    else {
        // Upstream: else if (!allochash(...)); a raise from its emergency collection frees the new array too here
        hashok := false
        match allochash(L, t, lhsize) {
            case Ok(ok) => hashok = ok
            case Error(thrown) => return .Error(freeotherarray_raised(L, t, otherarray, newasize, thrown))
        }
        if !hashok {
            // hash allocation failed?
            freeotherarray(L, t, otherarray, newasize)
            return .Error(luaM_error(L)) // raise memory error
        }
    }
    // both new parts allocated; no errors after this point
    if newasize != t.asize {
        // not reusing original array?
        if newasize == 0 {
            t.array = null
            t.asize = 0
        }
        else {
            t.array = otherarray + cast[usize](newasize) * size_of(Value) // points to the end of value segment
            t.asize = newasize // now 't' is using the new arrays
            clearNewSlice(t, origt.asize, newasize)
            copyarray(&origt, t)
            lenhint(t)^ = newasize / 2 // set a valid initial hint
        }
        reinsertOldSlice(&origt, t)
        freearray(L, &origt) // free original array part
    }
    reinserthash(L, &origt, t)
    freehash(L, &origt) // free original hash part
    return .Ok
}

/** Resizes t's array part to nasize slots, keeping its hash part's size (luaH_resize). */
luaH_resizearray :: fn(L : ptr[mut lua_State], t : ptr[mut Table], nasize : u32) -> Result[void, Thrown] {
    nsize :: cast[u32](allocsizenode(t))
    return luaH_resize(L, t, nasize, nsize)
}

/*
 ** Rehash a table. First, count its keys. If there are array indices
 ** outside the array part, compute the new best size for that part.
 ** Then, resize the table.
 */

/**
 * Resizes t for its keys and ek, a key about to be inserted: the array part to the best size for the integer keys,
 * the hash part for the rest.
 *
 * @return Raises what luaH_resize raises.
 */
rehash :: fn(L : ptr[mut lua_State], t : ptr[mut Table], ek : ptr[TValue]) -> Result[void, Thrown] {
    asize : u32 // optimal size for array part
    ct : Counters
    // reset counts
    for i in 0..=MAXABITS {
        ct.nums[i] = 0
    }
    ct.na = 0
    ct.deleted = 0
    ct.total = 1 // count extra key
    if ttisinteger(ek) {
        countint(ivalue(ek), &ct) // extra key may go to array
    }
    numusehash(t, &ct) // count keys in hash part
    if ct.na == 0 {
        // no new keys to enter array part; keep it with the same size
        asize = t.asize
    }
    else {
        // compute best size for array part
        numusearray(t, &ct) // count keys in array part
        asize = computesizes(&ct) // compute new size for array part
    }
    // all keys not in the array part go to the hash part
    nsize := ct.total - ct.na
    if ct.deleted != 0 {
        /*
         * table has deleted entries?
         * insertion-deletion-insertion: give hash some extra size to avoid repeated resizings
         */
        nsize += nsize >> 2
    }
    // resize the table to new computed sizes
    return luaH_resize(L, t, asize, nsize)
}

/*
 ** }=============================================================
 */

/**
 * A new empty table: no metatable, no array part, the dummy node for its hash part.
 *
 * @return The table, linked to the collector's objects; raises a memory error.
 */
luaH_new :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut Table], Thrown] {
    o :: luaC_newobj(L, LUA_VTABLE, size_of(Table))?
    t :: gco2t(o)
    t.metatable = null
    t.flags = maskflags // table has no metamethod fields
    t.array = null
    t.asize = 0
    setdummynode(L, t)
    return .Ok(t)
}

/** The bytes t takes: its header, its array part and its hash part (the dummy node counts as none). */
luaH_size :: fn(t : ptr[mut Table]) -> lu_mem {
    sz := cast[lu_mem](size_of(Table)) + concretesize(t.asize)
    if !isdummy(t) {
        sz += sizehash(t)
    }
    return sz
}

/*
 ** Frees a table.
 */

/** Frees t, its hash part and its array part. */
luaH_free :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) {
    freehash(L, t)
    freearray(L, t)
    luaM_free(L, t)
}

/**
 * A free node of t's hash part, one whose key is nil, looked for from the end down (below 'lastfree' when t has it).
 *
 * @return The node's index, or -1 when there's none left.
 */
getfreepos :: fn(t : ptr[mut Table]) -> i32 {
    // Upstream: a Node pointer, NULL for none; an index here, -1 for none
    if haslastfree(t) {
        /*
         * does it have 'lastfree' information?
         * look for a spot before 'lastfree', updating 'lastfree'
         */
        box :: getlastfree(t)
        loop {
            box.lastfree -= 1
            free :: cast[i32](box.lastfree)
            if keyisnil(gnode(t, free)) {
                return free
            }
        }
        while box.lastfree > 0
    }
    else {
        // no 'lastfree' information
        i := sizenode(t)
        loop {
            // do a linear search
            i -= 1
            if keyisnil(gnode(t, i)) {
                return i
            }
        }
        while i > 0
    }
    return -1 // could not find a free place
}

/*
 ** Inserts a new key into a hash table; first, check whether key's main
 ** position is free. If not, check whether colliding node is in its main
 ** position or not: if it is not, move colliding node to an empty place
 ** and put new key in its main position; otherwise (colliding node is in
 ** its main position), new key goes to an empty position. Return 0 if
 ** could not insert key (could not find a free space).
 */

/**
 * Inserts key, which t mustn't have, with value into t's hash part (Brent's variation).
 *
 * @param key A valid key: not nil, not NaN, a float only if it has no integer value.
 * @return 1 when inserted, 0 when there was no free node (t is then unchanged).
 */
insertkey :: fn(t : ptr[mut Table], key : ptr[TValue], value : ptr[TValue]) -> i32 {
    // Upstream: Node pointers mp, othern and f; their indices here
    mp := mainpositionTV(t, key)
    // table cannot already contain the key
    lua_assert(isabstkey(getgeneric(t, key, 0)))
    if !isempty(gval(gnode(t, mp))) || isdummy(t) {
        // main position is taken?
        f :: getfreepos(t) // get a free place
        if f < 0 {
            // cannot find a free place?
            return 0
        }
        lua_assert(!isdummy(t))
        othern := mainpositionfromnode(t, gnode(t, mp))
        if othern != mp {
            /*
             * is colliding node out of its main position?
             * yes; move colliding node into free position
             */
            walked : u32 = 0 // Upstream: an addition (budget), the links followed
            loop {
                // find previous
                othern += gnext(gnode(t, othern))
                walked += 1
            }
            while othern + gnext(gnode(t, othern)) != mp
            if walked > CHAINFREE {
                chaincharge(t, walked) // Upstream: an addition (budget)
            }
            setgnext(gnode(t, othern), f - othern) // rechain to point to 'f'
            gnode(t, f)^ = gnode(t, mp)^ // copy colliding node into free pos. (mp->next also goes)
            if gnext(gnode(t, mp)) != 0 {
                setgnext(gnode(t, f), gnext(gnode(t, f)) + (mp - f)) // correct 'next'
                setgnext(gnode(t, mp), 0) // now 'mp' is free
            }
            setempty(gval(gnode(t, mp)))
        }
        else {
            /*
             * colliding node is in its own main position
             * new node will go into free position
             */
            if gnext(gnode(t, mp)) != 0 {
                setgnext(gnode(t, f), (mp + gnext(gnode(t, mp))) - f) // chain new position
            }
            else {
                lua_assert(gnext(gnode(t, f)) == 0)
            }
            setgnext(gnode(t, mp), f - mp)
            mp = f
        }
    }
    n :: gnode(t, mp)
    setnodekey(n, key)
    lua_assert(isempty(gval(n)))
    setobj2t(null, gval(n), value)
    return 1
}

/*
 ** Insert a key in a table where there is space for that key, the
 ** key is valid, and the value is not nil.
 */

/** Inserts key with value into t, which must have room for it: in the array part when it's an index there. */
newcheckedkey :: fn(t : ptr[mut Table], key : ptr[TValue], value : ptr[TValue]) {
    i :: keyinarray(t, key)
    if i > 0 {
        // is key in the array part?
        obj2arr(t, i - 1, value) // set value in the array
    }
    else {
        done :: insertkey(t, key, value) // insert key in the hash part
        lua_assert(done != 0) // it cannot fail
    }
}

/**
 * Inserts key, which t doesn't have, with value: a nil value inserts nothing. Grows t (rehash) when its hash part is
 * full.
 *
 * @param key A valid key: not nil, not NaN, a float only if it has no integer value.
 * @return Raises what rehash raises.
 */
luaH_newkey :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : ptr[TValue],
    value : ptr[TValue]
) -> Result[void, Thrown] {
    if !ttisnil(value) {
        // do not insert nil values
        done :: insertkey(t, key, value)
        if done == 0 {
            // could not find a free place?
            rehash(L, t, key)? // grow table
            newcheckedkey(t, key, value) // insert key in grown table
        }
        luaC_barrierback(L, obj2gco(t), key)
        // for debugging only: any new key may force an emergency collection
        condchangemem(L, 1)?
    }
    return .Ok
}

/**
 * The value slot of integer key in t's hash part; key mustn't be in t's array part.
 *
 * @return The slot, or &absentkey when the key isn't there.
 */
getintfromhash :: fn(t : ptr[mut Table], key : lua_Integer) -> ptr[TValue] {
    n := hashint(t, key)
    lua_assert(ikeyinarray(t, key) == 0)
    walked : u32 = 0 // Upstream: an addition (budget), the links followed
    loop {
        // check whether 'key' is somewhere in the chain
        nd :: gnode(t, n)
        if keyisinteger(nd) && keyival(nd) == key {
            break // that's it
        }
        nx :: gnext(nd)
        if nx == 0 {
            n = -1 // Upstream: an addition (budget), not found
            break
        }
        n += nx
        walked += 1
    }
    // Upstream: returns in the loop; here a long walk is charged first (budget, an addition)
    if walked > CHAINFREE {
        chaincharge(t, walked)
    }
    return if n < 0 { &absentkey } else { gval(gnode(t, n)) }
}

/** Whether t[key] is empty, for a key not in t's array part. */
hashkeyisempty :: fn(t : ptr[mut Table], key : lua_Unsigned) -> bool {
    val :: getintfromhash(t, l_castU2S(key))
    return isempty(val)
}

/** Copies the value in slot val into res unless it's nil, and gives its tag. */
finishnodeget :: fn(val : ptr[TValue], res : ptr[mut TValue]) -> lu_byte {
    if !ttisnil(val) {
        setobj(null, res, val)
    }
    return cast[lu_byte](ttypetag(val))
}

/**
 * t[key] for an integer key.
 *
 * @param res Where the value goes when there's one; untouched when the key is absent.
 * @return The value's tag: a nil variant (tagisempty) when the key is absent.
 */
luaH_getint :: fn(t : ptr[mut Table], key : lua_Integer, res : ptr[mut TValue]) -> lu_byte {
    k :: ikeyinarray(t, key)
    if k > 0 {
        tag :: getArrTag(t, k - 1)^
        if !tagisempty(tag) {
            farr2val(t, k - 1, tag, res)
        }
        return tag
    }
    return finishnodeget(getintfromhash(t, key), res)
}

/*
 ** search function for short strings
 */

/**
 * The value slot of short string key in t.
 *
 * @return The slot, or &absentkey when the key isn't there.
 */
luaH_Hgetshortstr :: fn(t : ptr[mut Table], key : ptr[mut TString]) -> ptr[TValue] {
    n := hashstr(t, key)
    lua_assert(strisshr(key))
    loop {
        // check whether 'key' is somewhere in the chain
        nd :: gnode(t, n)
        // lstring.h's eqshrstr(keystrval(nd), key): interned short strings are equal when they're the same string
        if keyisshrstr(nd) && keystrval(nd) == key {
            return gval(nd) // that's it
        }
        nx :: gnext(nd)
        if nx == 0 {
            return &absentkey // not found
        }
        n += nx
    }
}

/** t[key] for a short string key: as luaH_getint. */
luaH_getshortstr :: fn(t : ptr[mut Table], key : ptr[mut TString], res : ptr[mut TValue]) -> lu_byte {
    return finishnodeget(luaH_Hgetshortstr(t, key), res)
}

/** The value slot of long string key in t, or &absentkey. */
Hgetlongstr :: fn(t : ptr[mut Table], key #escaping : ptr[mut TString]) -> ptr[TValue] {
    ko : TValue
    lua_assert(!strisshr(key))
    setsvalue(null, &ko, key)
    return getgeneric(t, &ko, 0) // for long strings, use generic case
}

/** The value slot of string key in t, or &absentkey. */
Hgetstr :: fn(t : ptr[mut Table], key #escaping : ptr[mut TString]) -> ptr[TValue] {
    if strisshr(key) {
        return luaH_Hgetshortstr(t, key)
    }
    return Hgetlongstr(t, key)
}

/** t[key] for a string key: as luaH_getint. */
luaH_getstr :: fn(t : ptr[mut Table], key #escaping : ptr[mut TString], res : ptr[mut TValue]) -> lu_byte {
    return finishnodeget(Hgetstr(t, key), res)
}

/*
 ** main search function
 */

/**
 * t[key], raw: a float key with an integer value is looked up as that integer.
 *
 * @param res Where the value goes when there's one; untouched when the key is absent.
 * @return The value's tag: a nil variant (tagisempty) when the key is absent, nil included.
 */
luaH_get :: fn(t : ptr[mut Table], key : ptr[TValue], res : ptr[mut TValue]) -> lu_byte {
    slot : ptr[TValue] = &absentkey
    tag :: cast[lu_byte](ttypetag(key))
    if tag == LUA_VSHRSTR {
        slot = luaH_Hgetshortstr(t, tsvalue(key))
    }
    else if tag == LUA_VNUMINT {
        return luaH_getint(t, ivalue(key), res)
    }
    else if tag == LUA_VNIL {
        slot = &absentkey
    }
    else {
        if tag == LUA_VNUMFLT {
            k : lua_Integer = 0
            if luaV_flttointeger(fltvalue(key), &k, .F2Ieq) != 0 {
                // integral index?
                return luaH_getint(t, k, res) // use specialized version
            }
            // else... FALLTHROUGH
        }
        slot = getgeneric(t, key, 0)
    }
    return finishnodeget(slot, res)
}

/*
 ** When a 'pset' cannot be completed, this function returns an encoding
 ** of its result, to be used by 'luaH_finishset'.
 */

/** HNOTFOUND for &absentkey; otherwise HFIRSTNODE plus the index of slot's node in t. */
retpsetcode :: fn(t : ptr[mut Table], slot : ptr[TValue]) -> i32 {
    if isabstkey(slot) {
        return HNOTFOUND // no slot with that key
    }
    // return node encoded
    return nodeindex(t, nodefromval(slot)) + HFIRSTNODE
}

/** Sets slot to val when it has a value (HOK); otherwise gives retpsetcode's code. */
finishnodeset :: fn(t : ptr[mut Table], slot : ptr[TValue], val : ptr[TValue]) -> i32 {
    if !ttisnil(slot) {
        setobj(null, cast[ptr[mut TValue]](slot), val)
        return HOK // success
    }
    return retpsetcode(t, slot)
}

/** Sets slot to val unless it's &absentkey: 1 when set, 0 when not. */
rawfinishnodeset :: fn(slot : ptr[TValue], val : ptr[TValue]) -> i32 {
    if isabstkey(slot) {
        return 0 // no slot with that key
    }
    setobj(null, cast[ptr[mut TValue]](slot), val)
    return 1 // success
}

/**
 * Sets t[key] for an integer key not in t's array part, when it has a value already.
 *
 * @return HOK when set; otherwise the code luaH_finishset takes (HNOTFOUND, or HFIRSTNODE plus a node's index).
 */
luaH_psetint :: fn(t : ptr[mut Table], key : lua_Integer, val : ptr[TValue]) -> i32 {
    lua_assert(ikeyinarray(t, key) == 0)
    return finishnodeset(t, getintfromhash(t, key), val)
}

/** Sets t[key] for an integer key, as luaH_fastseti. */
psetint :: fn(t : ptr[mut Table], key : lua_Integer, val : ptr[mut TValue]) -> i32 {
    return luaH_fastseti(t, key, val)
}

/*
 ** This function could be just this:
 **    return finishnodeset(t, luaH_Hgetshortstr(t, key), val);
 ** However, it optimizes the common case created by constructors (e.g.,
 ** {x=1, y=2}), which creates a key in a table that has no metatable,
 ** it is not old/black, and it already has space for the key.
 */

/**
 * Sets t[key] for a short string key: when it has a value, and when it's absent but can be inserted with no
 * metamethod, barrier or rehash.
 *
 * @return HOK when done; otherwise the code luaH_finishset takes.
 */
luaH_psetshortstr :: fn(t : ptr[mut Table], key #escaping : ptr[mut TString], val : ptr[TValue]) -> i32 {
    slot :: luaH_Hgetshortstr(t, key)
    if !ttisnil(slot) {
        // key already has a value? (all too common)
        setobj(null, cast[ptr[mut TValue]](slot), val) // update it
        return HOK // done
    }
    if checknoTM(t.metatable, .TM_NEWINDEX) {
        // no metamethod?
        if ttisnil(val) {
            // new value is nil?
            return HOK // done (value is already nil/absent)
        }
        if isabstkey(slot) && !(isblack(obj2gco(t)) && iswhite(obj2gco(key))) {
            // key is absent? and don't need barrier?
            tk : TValue // key as a TValue
            setsvalue(null, &tk, key)
            if insertkey(t, &tk, val) != 0 {
                // insert key, if there is space
                invalidateTMcache(t)
                return HOK
            }
        }
    }
    /*
     * Else, either table has new-index metamethod, or it needs barrier, or it needs to rehash for the new key. In any
     * of these cases, the operation cannot be completed here. Return a code for the caller.
     */
    return retpsetcode(t, slot)
}

/** Sets t[key] for a string key: as luaH_psetshortstr, or for a long string, only when it has a value. */
luaH_psetstr :: fn(t : ptr[mut Table], key #escaping : ptr[mut TString], val : ptr[TValue]) -> i32 {
    if strisshr(key) {
        return luaH_psetshortstr(t, key, val)
    }
    return finishnodeset(t, Hgetlongstr(t, key), val)
}

/**
 * Sets t[key], raw, when that needs no new key, no metamethod and no barrier ('pre-set').
 *
 * @return HOK when set; otherwise the code luaH_finishset takes: HNOTFOUND (a nil key included), HFIRSTNODE plus a
 *     node's index, or ~u for the array part's slot u.
 */
luaH_pset :: fn(t : ptr[mut Table], key : ptr[TValue], val : ptr[mut TValue]) -> i32 {
    tag :: cast[lu_byte](ttypetag(key))
    if tag == LUA_VSHRSTR {
        return luaH_psetshortstr(t, tsvalue(key), val)
    }
    else if tag == LUA_VNUMINT {
        return psetint(t, ivalue(key), val)
    }
    else if tag == LUA_VNIL {
        return HNOTFOUND
    }
    else if tag == LUA_VNUMFLT {
        k : lua_Integer = 0
        if luaV_flttointeger(fltvalue(key), &k, .F2Ieq) != 0 {
            // integral index?
            return psetint(t, k, val) // use specialized version
        }
        // else... FALLTHROUGH
    }
    return finishnodeset(t, getgeneric(t, key, 0), val)
}

/*
 ** Finish a raw "set table" operation, where 'hres' encodes where the
 ** value should have been (the result of a previous 'pset' operation).
 ** Beware: when using this function the caller probably need to check a
 ** GC barrier and invalidate the TM cache.
 */

/**
 * Sets t[key] = value where a luaH_pset* couldn't: inserts the key for HNOTFOUND, or sets the slot hres encodes.
 *
 * @param hres What the luaH_pset* gave, never HOK.
 * @return Raises "table index is nil" or "table index is NaN" for such keys, or what inserting raises.
 */
luaH_finishset :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : ptr[TValue],
    value : ptr[mut TValue],
    hres : i32
) -> Result[void, Thrown] {
    lua_assert(hres != HOK)
    if hres == HNOTFOUND {
        aux : TValue
        actk := key // actual key to insert
        if ttisnil(key) {
            return .Error(luaG_runerror(L, "table index is nil"))
        }
        else if ttisfloat(key) {
            f :: fltvalue(key)
            k : lua_Integer = 0
            if luaV_flttointeger(f, &k, .F2Ieq) != 0 {
                // is key equal to an integer?
                setivalue(&aux, k)
                actk = &aux // use the integer as the key
            }
            else if luai_numisnan(f) {
                return .Error(luaG_runerror(L, "table index is NaN"))
            }
        }
        else if isextstr(key) {
            /*
             * external string?
             * If string is short, must internalize it to be used as table key
             */
            ts :: luaS_normstr(L, tsvalue(key))?
            setsvalue2s(L, L.top.p, ts) // anchor 'ts' (EXTRA_STACK)
            L.top.p += 1
            luaH_newkey(L, t, s2v(L, L.top.p - 1), value)?
            L.top.p -= 1
            return .Ok
        }
        return luaH_newkey(L, t, actk, value)
    }
    else if hres > 0 {
        // regular Node?
        setobj2t(L, gval(gnode(t, hres - HFIRSTNODE)), value)
    }
    else {
        // array entry
        u :: cast[u32](~hres) // real index
        // Bounds: luaH_fastseti encoded an index below t.asize
        if u >= t.asize {
            abort_state("an array part slot past the table's array part")
        }
        obj2arr(t, u, value)
    }
    return .Ok
}

/*
 ** beware: when using this function you probably need to check a GC
 ** barrier and invalidate the TM cache.
 */

/**
 * Sets t[key] = value, raw, inserting the key when it's new.
 *
 * @return Raises "table index is nil" or "table index is NaN" for such keys, or what inserting raises.
 */
luaH_set :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : ptr[TValue],
    value : ptr[mut TValue]
) -> Result[void, Thrown] {
    hres :: luaH_pset(t, key, value)
    if hres != HOK {
        luaH_finishset(L, t, key, value, hres)?
    }
    return .Ok
}

/*
 ** Ditto for a GC barrier. (No need to invalidate the TM cache, as
 ** integers cannot be keys to metamethods.)
 */

/**
 * Sets t[key] = value for an integer key, raw, inserting the key when it's new.
 *
 * @return Raises what inserting raises.
 */
luaH_setint :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : lua_Integer,
    value : ptr[mut TValue]
) -> Result[void, Thrown] {
    ik :: ikeyinarray(t, key)
    if ik > 0 {
        obj2arr(t, ik - 1, value)
    }
    else {
        ok :: rawfinishnodeset(getintfromhash(t, key), value)
        if ok == 0 {
            k : TValue
            setivalue(&k, key)
            luaH_newkey(L, t, &k, value)?
        }
    }
    return .Ok
}

/*
 ** Try to find a boundary in the hash part of table 't'. From the
 ** caller, we know that 'asize + 1' is present. We want to find a larger
 ** key that is absent from the table, so that we can do a binary search
 ** between the two keys to find a boundary. We keep doubling 'j' until
 ** we get an absent index.  If the doubling would overflow, we try
 ** LUA_MAXINTEGER. If it is absent, we are ready for the binary search.
 ** ('j', being max integer, is larger or equal to 'i', but it cannot be
 ** equal because it is absent while 'i' is present.) Otherwise, 'j' is a
 ** boundary. ('j + 1' cannot be a present integer key because it is not
 ** a valid integer in Lua.)
 ** About 'rnd': If we used a fixed algorithm, a bad actor could fill
 ** a table with only the keys that would be probed, in such a way that
 ** a small table could result in a huge length. To avoid that, we use
 ** the state's seed as a source of randomness. For the first probe,
 ** we "randomly double" 'i' by adding to it a random number roughly its
 ** width.
 */

/**
 * A border of t in its hash part, given that t[asize + 1] is present: probes doubling keys (from G(L).seed's bits) for
 * an absent one, then searches between.
 *
 * @return A border: t[n] present and t[n + 1] absent, or LUA_MAXINTEGER when that's present.
 */
hash_search :: fn(L : ptr[mut lua_State], t : ptr[mut Table], asize : u32) -> lua_Unsigned {
    i := cast[lua_Unsigned](asize) + 1 // caller ensures t[i] is present
    rnd := G(L).seed
    n :: if asize > 0 { cast[u32](luaO_ceillog2(asize)) } else { 0 } // width of 'asize'
    mask :: (cast[u32](1) << n) - 1 // 11...111 with the width of 'asize'
    incr :: (rnd & mask) + 1 // first increment (at least 1)
    j := if cast[lua_Unsigned](incr) <= l_castS2U(LUA_MAXINTEGER) - i { i + cast[lua_Unsigned](incr) } else { i + 1 }
    rnd >>= n // used 'n' bits from 'rnd'
    loop {
        // repeat until an absent t[j]
        i = j // 'i' is a present index
        if j <= l_castS2U(LUA_MAXINTEGER) / 2 - 1 {
            j = j * 2 + cast[lua_Unsigned](rnd & 1) // try again with 2j or 2j+1
            rnd >>= 1
        }
        else {
            j = l_castS2U(LUA_MAXINTEGER)
            if hashkeyisempty(t, j) {
                // t[j] not present?
                break // 'j' now is an absent index
            }
            else {
                // weird case
                return j // well, max integer is a boundary...
            }
        }
    }
    while !hashkeyisempty(t, j)
    // i < j  &&  t[i] present  &&  t[j] absent
    loop {
        // do a binary search between them
        m :: (i + j) / 2
        if hashkeyisempty(t, m) {
            j = m
        }
        else {
            i = m
        }
    }
    while j - i > 1
    return i
}

/** A border of t's array part between i and j: t[i] present (or i 0) and t[j] absent, both at most t.asize. */
binsearch :: fn(array : ptr[mut Table], i : u32, j : u32) -> u32 {
    lo := i
    hi := j
    lua_assert(lo <= hi)
    loop {
        // binary search
        m :: (lo + hi) / 2
        if arraykeyisempty(array, m) {
            hi = m
        }
        else {
            lo = m
        }
    }
    while hi - lo > 1
    return lo
}

/* return a border, saving it as a hint for next call */

/** Saves hint, a border at most t.asize, as t's length hint, and gives it. */
newhint :: fn(t : ptr[mut Table], hint : u32) -> lua_Unsigned {
    lua_assert(hint <= t.asize)
    lenhint(t)^ = hint
    return cast[lua_Unsigned](hint)
}

/*
 ** Try to find a border in table 't'. (A 'border' is an integer index
 ** such that t[i] is present and t[i+1] is absent, or 0 if t[1] is absent,
 ** or 'maxinteger' if t[maxinteger] is present.)
 ** If there is an array part, try to find a border there. First try
 ** to find it in the vicinity of the previous result (hint), to handle
 ** cases like 't[#t + 1] = val' or 't[#t] = nil', that move the border
 ** by one entry. Otherwise, do a binary search to find the border.
 ** If there is no array part, or its last element is non empty, the
 ** border may be in the hash part.
 */

/**
 * A border of t, #t without metamethods: t[n] present and t[n + 1] absent, 0 when t[1] is absent.
 *
 * @return The border; saves it as t's length hint when it's in the array part.
 */
luaH_getn :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) -> lua_Unsigned {
    asize :: t.asize
    if asize > 0 {
        // is there an array part?
        maxvicinity :: 4
        limit := lenhint(t)^ // start with the hint
        if limit == 0 {
            limit = 1 // make limit a valid index in the array
        }
        // Bounds: the hint is a border saved by newhint or luaH_resize, at most asize
        if limit > asize {
            abort_state("a length hint past the table's array part")
        }
        if arraykeyisempty(t, limit) {
            /*
             * t[limit] empty?
             * there must be a border before 'limit'
             * look for a border in the vicinity of the hint
             */
            i := 0
            loop {
                limit -= 1
                if !arraykeyisempty(t, limit) {
                    return newhint(t, limit) // 'limit' is a border
                }
                i += 1
            }
            while i < maxvicinity && limit > 1
            // t[limit] still empty; search for a border in [0, limit)
            return newhint(t, binsearch(t, 0, limit))
        }
        else {
            /*
             * 'limit' is present in table; look for a border after it
             * look for a border in the vicinity of the hint
             */
            i := 0
            loop {
                limit += 1
                if arraykeyisempty(t, limit) {
                    return newhint(t, limit - 1) // 'limit - 1' is a border
                }
                i += 1
            }
            while i < maxvicinity && limit < asize
            if arraykeyisempty(t, asize) {
                /*
                 * last element empty?
                 * t[limit] not empty; search for a border in [limit, asize)
                 */
                return newhint(t, binsearch(t, limit, asize))
            }
        }
        /*
         * last element non empty; set a hint to speed up finding that again
         * (keys in the hash part cannot be hints)
         */
        lenhint(t)^ = asize
    }
    // no array part or t[asize] is not empty; check the hash part
    lua_assert(asize == 0 || !arraykeyisempty(t, asize))
    if isdummy(t) || hashkeyisempty(t, cast[lua_Unsigned](asize) + 1) {
        return cast[lua_Unsigned](asize) // 'asize + 1' is empty
    }
    // 'asize + 1' is also non empty
    return hash_search(L, t, asize)
}

/* export this function for the test library */

/** The main position of key in t: its node's index (luaH_mainposition, for the test library under LUA_DEBUG). */
luaH_mainposition :: fn(t : ptr[Table], key : ptr[TValue]) -> i32 {
    return mainpositionTV(t, key)
}
