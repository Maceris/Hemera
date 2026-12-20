package lua

/*
 * lgc.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Garbage Collector
 */

/** Whether all of lgc.c is ported. */
LGC_PORTED :: false

// lgc.h's constants
GCSpropagate     :: 0
GCSenteratomic   :: 1
GCSatomic        :: 2
GCSswpallgc      :: 3
GCSswpfinobj     :: 4
GCSswptobefnz    :: 5
GCSswpend        :: 6
GCScallfin       :: 7
GCSpause         :: 8
WHITE0BIT        :: 3
WHITE1BIT        :: 4
BLACKBIT         :: 5
FINALIZEDBIT     :: 6
TESTBIT          :: 7
G_NEW            :: 0
G_SURVIVAL       :: 1
G_OLD0           :: 2
G_OLD1           :: 3
G_OLD            :: 4
G_TOUCHED1       :: 5
G_TOUCHED2       :: 6
AGEBITS          :: 7
LUAI_MINORMAJOR  :: 70
LUAI_MAJORMINOR  :: 50
LUAI_GENMINORMUL :: 20
LUAI_GCPAUSE     :: 250
LUAI_GCMUL       :: 200
GCSTPUSR         :: 1
GCSTPGC          :: 2
GCSTPCLS         :: 4

/*
 * lgc.h's macros. Before L4 (plan.md) the collector doesn't run: luaC_checkGC and luaC_condGC do nothing while
 * LGC_PORTED is false, objects are only allocated and linked, and lua_close frees them all.
 */

/** Whether g is sweeping. */
issweepphase :: fn(g : ptr[global_State]) -> bool {
    return GCSswpallgc <= g.gcstate && g.gcstate <= GCSswpend
}

/** Whether g must keep the invariant that no black object points to a white one. */
keepinvariant :: fn(g : ptr[global_State]) -> bool {
    return g.gcstate <= GCSatomic
}

/** Clears m's bits in x. */
resetbits :: fn(x : ptr[mut lu_byte], m : i32) {
    x^ &= cast[lu_byte](~m)
}

/** Sets m's bits in x. */
setbits :: fn(x : ptr[mut lu_byte], m : i32) {
    x^ |= cast[lu_byte](m)
}

/** Whether any of m's bits are set in x. */
testbits :: fn(x : lu_byte, m : i32) -> bool {
    return (cast[i32](x) & m) != 0
}

/** Bit b alone. */
bitmask :: fn(b : i32) -> i32 {
    return 1 << cast[u32](b)
}

/** Bits b1 and b2. */
bit2mask :: fn(b1 : i32, b2 : i32) -> i32 {
    return bitmask(b1) | bitmask(b2)
}

/** Sets bit b of x. */
l_setbit :: fn(x : ptr[mut lu_byte], b : i32) {
    setbits(x, bitmask(b))
}

/** Clears bit b of x. */
resetbit :: fn(x : ptr[mut lu_byte], b : i32) {
    resetbits(x, bitmask(b))
}

/** Whether bit b of x is set. */
testbit :: fn(x : lu_byte, b : i32) -> bool {
    return testbits(x, bitmask(b))
}

/** Both white bits. */
WHITEBITS :: (1 << WHITE0BIT) | (1 << WHITE1BIT)

/** Whether x is white: not yet marked. */
iswhite :: fn(x : ptr[GCObject]) -> bool {
    return testbits(x.marked, WHITEBITS)
}

/** Whether x is black: marked, and what it points to marked too. */
isblack :: fn(x : ptr[GCObject]) -> bool {
    return testbit(x.marked, BLACKBIT)
}

/** Whether x is gray: neither white nor black. */
isgray :: fn(x : ptr[GCObject]) -> bool {
    return !testbits(x.marked, WHITEBITS | bitmask(BLACKBIT))
}

/** Whether x is marked to be finalized. */
tofinalize :: fn(x : ptr[GCObject]) -> bool {
    return testbit(x.marked, FINALIZEDBIT)
}

/** The white that isn't g's current one: dead objects' color. */
otherwhite :: fn(g : ptr[global_State]) -> i32 {
    return cast[i32](g.currentwhite) ~ WHITEBITS
}

/** Whether marks m are dead, for other white ow. */
isdeadm :: fn(ow : i32, m : lu_byte) -> bool {
    return (cast[i32](m) & ow) != 0
}

/** Whether v is dead: of the other white, so to be swept. */
isdead :: fn(g : ptr[global_State], v : ptr[GCObject]) -> bool {
    return isdeadm(otherwhite(g), v.marked)
}

/** Flips x's white. */
changewhite :: fn(x : ptr[mut GCObject]) {
    x.marked ~= cast[lu_byte](WHITEBITS)
}

/** Turns x, which isn't white, black. */
nw2black :: fn(x : ptr[mut GCObject]) {
    lua_assert(!iswhite(x))
    l_setbit(&x.marked, BLACKBIT)
}

/** g's current white. */
luaC_white :: fn(g : ptr[global_State]) -> lu_byte {
    return cast[lu_byte](cast[i32](g.currentwhite) & WHITEBITS)
}

/** o's age, for the generational mode. */
getage :: fn(o : ptr[GCObject]) -> i32 {
    return cast[i32](o.marked) & AGEBITS
}

/** Sets o's age to a. */
setage :: fn(o : ptr[mut GCObject], a : i32) {
    o.marked = cast[lu_byte]((cast[i32](o.marked) & ~AGEBITS) | a)
}

/** Whether o is old. */
isold :: fn(o : ptr[GCObject]) -> bool {
    return getage(o) > G_SURVIVAL
}

/* How many bytes to allocate before next GC step */

/** Bytes to allocate before the collector's next step: 9600. */
// Upstream: 200 * sizeof(Table), 9600 with C's 48-byte Table on a 64-bit target; the port's Table is bigger
LUAI_GCSTEPSIZE :: 9600

/**
 * Sets g's collector parameter p (a LUA_GCP constant) to v percent, encoded as a floating-point byte (setgcparam).
 */
setgcparam :: fn(g : ptr[mut global_State], p : i32, v : u32) {
    if p < 0 || p >= LUA_GCPN {
        abort_state("setgcparam: not a LUA_GCP constant") // Bounds: callers pass a LUA_GCP constant
    }
    g.gcparams[p] = luaO_codeparam(v)
}

/** x times g's collector parameter p (a LUA_GCP constant), as a percentage: luaO_applyparam (applygcparam). */
applygcparam :: fn(g : ptr[global_State], p : i32, x : l_mem) -> l_mem {
    if p < 0 || p >= LUA_GCPN {
        abort_state("applygcparam: not a LUA_GCP constant") // Bounds: callers pass a LUA_GCP constant
    }
    return luaO_applyparam(g.gcparams[p], x)
}

/** Whether g's collector is running: nothing stopped it. */
gcrunning :: fn(g : ptr[global_State]) -> bool {
    return g.gcstp == 0
}

/** Runs a collector step when g's debt is due (luaC_checkGC; luaC_condGC with no pre and pos code). */
luaC_checkGC :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    if LGC_PORTED && G(L).GCdebt <= 0 {
        // Upstream: no collector before L4 (plan.md)
        luaC_step(L)?
    }
    return .Ok
}

/** The barrier for a black object p made to point to object o (luaC_objbarrier). */
luaC_objbarrier :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject], o : ptr[mut GCObject]) {
    if isblack(p) && iswhite(o) {
        luaC_barrier_(L, p, o)
    }
}

/** The barrier for an object p made to hold value v (luaC_barrier). */
luaC_barrier :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject], v : ptr[TValue]) {
    if iscollectable(v) {
        luaC_objbarrier(L, p, gcvalue(v))
    }
}

/** The backward barrier for a black object p made to point to object o (luaC_objbarrierback). */
luaC_objbarrierback :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject], o : ptr[mut GCObject]) {
    if isblack(p) && iswhite(o) {
        luaC_barrierback_(L, p)
    }
}

/** The backward barrier for an object p, a table, made to hold value v (luaC_barrierback). */
luaC_barrierback :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject], v : ptr[TValue]) {
    if iscollectable(v) {
        luaC_objbarrierback(L, p, gcvalue(v))
    }
}

/** The bytes object o holds, its own block and the arrays it owns, as freeobj frees them. */
objsize :: fn(o : ptr[mut GCObject]) -> l_mem {
    res : lu_mem = 0
    match o.tt {
        case LUA_VTABLE => {
            res = luaH_size(gco2t(o))
        }
        case LUA_VLCL => {
            cl := gco2lcl(o)
            res = sizeLclosure(cast[i32](cl.nupvalues))
        }
        case LUA_VCCL => {
            cl := gco2ccl(o)
            res = sizeCclosure(cast[i32](cl.nupvalues))
        }
        case LUA_VUSERDATA => {
            u := gco2u(o)
            res = sizeudata(cast[i32](u.nuvalue), u.len)
        }
        case LUA_VPROTO => {
            res = luaF_protosize(gco2p(o))
        }
        case LUA_VTHREAD => {
            res = luaE_threadsize(gco2th(o))
        }
        case LUA_VSHRSTR => {
            ts := gco2ts(o)
            res = sizestrshr(cast[usize](cast[u8](ts.shrlen)))
        }
        case LUA_VLNGSTR => {
            ts := gco2ts(o)
            res = luaS_sizelngstr(ts.u.lnglen, cast[i32](ts.shrlen))
        }
        case LUA_VUPVAL => {
            res = size_of(UpVal)
        }
        case _ => {
            res = 0
            lua_assert(false)
        }
    }
    return cast[l_mem](res)
}

getgclist :: fn(o : ptr[mut GCObject]) -> ptr[mut ptr[mut GCObject]] {
    not_ported("lgc.c's getgclist isn't ported")
}

linkgclist_ :: fn(o : ptr[mut GCObject], pnext : ptr[mut ptr[mut GCObject]], list : ptr[mut ptr[mut GCObject]]) {
    not_ported("lgc.c's linkgclist_ isn't ported")
}

/*
 ** Clear keys for empty entries in tables. If entry is empty, mark its
 ** entry as dead. This allows the collection of the key, but keeps its
 ** entry in the table: its removal could break a chain and could break
 ** a table traversal.  Other places never manipulate dead keys, because
 ** its associated empty value is enough to signal that the entry is
 ** logically empty.
 */
clearkey :: fn(n : ptr[mut Node]) {
    not_ported("lgc.c's clearkey isn't ported")
}

/*
 ** tells whether a key or value can be cleared from a weak
 ** table. Non-collectable objects are never removed from weak
 ** tables. Strings behave as 'values', so are never removed too. for
 ** other objects: if really collected, cannot keep them; for objects
 ** being finalized, keep them in keys, but not in values
 */
iscleared :: fn(g : ptr[mut global_State], o : ptr[GCObject]) -> i32 {
    not_ported("lgc.c's iscleared isn't ported")
}

/*
 ** Barrier that moves collector forward, that is, marks the white object
 ** 'v' being pointed by the black object 'o'.  In the generational
 ** mode, 'v' must also become old, if 'o' is old; however, it cannot
 ** be changed directly to OLD, because it may still point to non-old
 ** objects. So, it is marked as OLD0. In the next cycle it will become
 ** OLD1, and in the next it will finally become OLD (regular old). By
 ** then, any object it points to will also be old.  If called in the
 ** incremental sweep phase, it clears the black object to white (sweep
 ** it) to avoid other barrier calls for this same object. (That cannot
 ** be done is generational mode, as its sweep does not distinguish
 ** white from dead.)
 */
luaC_barrier_ :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject], v : ptr[mut GCObject]) {
    not_ported("lgc.c's luaC_barrier_ isn't ported")
}

/*
 ** barrier that moves collector backward, that is, mark the black object
 ** pointing to a white object as gray again.
 */
luaC_barrierback_ :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject]) {
    not_ported("lgc.c's luaC_barrierback_ isn't ported")
}

/** Makes o permanent: gray and old forever, moved from allgc, whose first object it must be, to fixedgc. */
luaC_fix :: fn(L : ptr[mut lua_State], o #escaping : ptr[mut GCObject]) {
    g := G(L)
    lua_assert(g.allgc == o) // object must be 1st in 'allgc' list!
    resetbits(&o.marked, bitmask(BLACKBIT) | WHITEBITS) // set2gray: they will be gray forever
    setage(o, G_OLD) // and old forever
    g.allgc = o.next // remove object from 'allgc' list
    o.next = g.fixedgc // link it to 'fixedgc' list
    g.fixedgc = o
}

/*
 ** create a new collectable object (with given type, size, and offset)
 ** and link it to 'allgc' list.
 */

/**
 * A new collectable object of tag tt, sz bytes, zeroed, linked to allgc in g's current white.
 *
 * @param offset Where the object's header starts in the block (a thread's lua_State follows LX's extra room).
 * @return The object's header; raises a memory error.
 */
luaC_newobjdt :: fn(
    L : ptr[mut lua_State],
    tt : lu_byte,
    sz : usize,
    offset : usize
) -> Result[ptr[mut GCObject], Thrown] {
    g := G(L)
    p := luaM_newobject(L, novariant(cast[i32](tt)), sz)?
    o := cast[ptr[mut GCObject]](p + offset)
    o.marked = luaC_white(g)
    o.tt = tt
    o.next = g.allgc
    g.allgc = o
    return .Ok(o)
}

/*
 ** create a new collectable object with no offset.
 */

/** luaC_newobjdt with no offset. */
luaC_newobj :: fn(L : ptr[mut lua_State], tt : lu_byte, sz : usize) -> Result[ptr[mut GCObject], Thrown] {
    return luaC_newobjdt(L, tt, sz, 0)
}

/*
 ** Mark an object.  Userdata with no user values, strings, and closed
 ** upvalues are visited and turned black here.  Open upvalues are
 ** already indirectly linked through their respective threads in the
 ** 'twups' list, so they don't go to the gray list; nevertheless, they
 ** are kept gray to avoid barriers, as their values will be revisited
 ** by the thread or by 'remarkupvals'.  Other objects are added to the
 ** gray list to be visited (and turned black) later.  Both userdata and
 ** upvalues can call this function recursively, but this recursion goes
 ** for at most two levels: An upvalue cannot refer to another upvalue
 ** (only closures can), and a userdata's metatable must be a table.
 */
reallymarkobject :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]) {
    not_ported("lgc.c's reallymarkobject isn't ported")
}

/*
 ** mark metamethods for basic types
 */
markmt :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's markmt isn't ported")
}

/*
 ** mark all objects in list of being-finalized
 */
markbeingfnz :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's markbeingfnz isn't ported")
}

/*
 ** For each non-marked thread, simulates a barrier between each open
 ** upvalue and its value. (If the thread is collected, the value will be
 ** assigned to the upvalue, but then it can be too late for the barrier
 ** to act. The "barrier" does not need to check colors: A non-marked
 ** thread must be young; upvalues cannot be older than their threads; so
 ** any visited upvalue must be young too.) Also removes the thread from
 ** the list, as it was already visited. Removes also threads with no
 ** upvalues, as they have nothing to be checked. (If the thread gets an
 ** upvalue later, it will be linked in the list again.)
 */
remarkupvals :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's remarkupvals isn't ported")
}

cleargraylists :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's cleargraylists isn't ported")
}

/*
 ** mark root set and reset all gray lists, to start a new collection.
 ** 'GCmarked' is initialized to count the total number of live bytes
 ** during a cycle.
 */
restartcollection :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's restartcollection isn't ported")
}

/*
 ** Check whether object 'o' should be kept in the 'grayagain' list for
 ** post-processing by 'correctgraylist'. (It could put all old objects
 ** in the list and leave all the work to 'correctgraylist', but it is
 ** more efficient to avoid adding elements that will be removed.) Only
 ** TOUCHED1 objects need to be in the list. TOUCHED2 doesn't need to go
 ** back to a gray list, but then it must become OLD. (That is what
 ** 'correctgraylist' does when it finds a TOUCHED2 object.)
 ** This function is a no-op in incremental mode, as objects cannot be
 ** marked as touched in that mode.
 */
genlink :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]) {
    not_ported("lgc.c's genlink isn't ported")
}

/*
 ** Traverse a table with weak values and link it to proper list. During
 ** propagate phase, keep it in 'grayagain' list, to be revisited in the
 ** atomic phase. In the atomic phase, if table has any white value,
 ** put it in 'weak' list, to be cleared; otherwise, call 'genlink'
 ** to check table age in generational mode.
 */
traverseweakvalue :: fn(g : ptr[mut global_State], h : ptr[mut Table]) {
    not_ported("lgc.c's traverseweakvalue isn't ported")
}

/*
 ** Traverse the array part of a table.
 */
traversearray :: fn(g : ptr[mut global_State], h : ptr[mut Table]) -> i32 {
    not_ported("lgc.c's traversearray isn't ported")
}

/*
 ** Traverse an ephemeron table and link it to proper list. Returns true
 ** iff any object was marked during this traversal (which implies that
 ** convergence has to continue). During propagation phase, keep table
 ** in 'grayagain' list, to be visited again in the atomic phase. In
 ** the atomic phase, if table has any white->white entry, it has to
 ** be revisited during ephemeron convergence (as that key may turn
 ** black). Otherwise, if it has any white key, table has to be cleared
 ** (in the atomic phase). In generational mode, some tables
 ** must be kept in some gray list for post-processing; this is done
 ** by 'genlink'.
 */
traverseephemeron :: fn(g : ptr[mut global_State], h : ptr[mut Table], inv : i32) -> i32 {
    not_ported("lgc.c's traverseephemeron isn't ported")
}

traversestrongtable :: fn(g : ptr[mut global_State], h : ptr[mut Table]) {
    not_ported("lgc.c's traversestrongtable isn't ported")
}

/*
 ** (result & 1) iff weak values; (result & 2) iff weak keys.
 */
getmode :: fn(g : ptr[mut global_State], h : ptr[mut Table]) -> i32 {
    not_ported("lgc.c's getmode isn't ported")
}

traversetable :: fn(g : ptr[mut global_State], h : ptr[mut Table]) -> l_mem {
    not_ported("lgc.c's traversetable isn't ported")
}

traverseudata :: fn(g : ptr[mut global_State], u : ptr[mut Udata]) -> l_mem {
    not_ported("lgc.c's traverseudata isn't ported")
}

/*
 ** Traverse a prototype. (While a prototype is being build, its
 ** arrays can be larger than needed; the extra slots are filled with
 ** NULL, so the use of 'markobjectN')
 */
traverseproto :: fn(g : ptr[mut global_State], f : ptr[mut Proto]) -> l_mem {
    not_ported("lgc.c's traverseproto isn't ported")
}

traverseCclosure :: fn(g : ptr[mut global_State], cl : ptr[mut CClosure]) -> l_mem {
    not_ported("lgc.c's traverseCclosure isn't ported")
}

/*
 ** Traverse a Lua closure, marking its prototype and its upvalues.
 ** (Both can be NULL while closure is being created.)
 */
traverseLclosure :: fn(g : ptr[mut global_State], cl : ptr[mut LClosure]) -> l_mem {
    not_ported("lgc.c's traverseLclosure isn't ported")
}

/*
 ** Traverse a thread, marking the elements in the stack up to its top
 ** and cleaning the rest of the stack in the final traversal. That
 ** ensures that the entire stack have valid (non-dead) objects.
 ** Threads have no barriers. In gen. mode, old threads must be visited
 ** at every cycle, because they might point to young objects.  In inc.
 ** mode, the thread can still be modified before the end of the cycle,
 ** and therefore it must be visited again in the atomic phase. To ensure
 ** these visits, threads must return to a gray list if they are not new
 ** (which can only happen in generational mode) or if the traverse is in
 ** the propagate phase (which can only happen in incremental mode).
 */
traversethread :: fn(g : ptr[mut global_State], th : ptr[mut lua_State]) -> Result[l_mem, Thrown] {
    not_ported("lgc.c's traversethread isn't ported")
}

/*
 ** traverse one gray object, turning it to black. Return an estimate
 ** of the number of slots traversed.
 */
propagatemark :: fn(g : ptr[mut global_State]) -> Result[l_mem, Thrown] {
    not_ported("lgc.c's propagatemark isn't ported")
}

propagateall :: fn(g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's propagateall isn't ported")
}

/*
 ** Traverse all ephemeron tables propagating marks from keys to values.
 ** Repeat until it converges, that is, nothing new is marked. 'dir'
 ** inverts the direction of the traversals, trying to speed up
 ** convergence on chains in the same table.
 */
convergeephemerons :: fn(g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's convergeephemerons isn't ported")
}

/*
 ** clear entries with unmarked keys from all weaktables in list 'l'
 */
clearbykeys :: fn(g : ptr[mut global_State], l : ptr[mut GCObject]) {
    not_ported("lgc.c's clearbykeys isn't ported")
}

/*
 ** clear entries with unmarked values from all weaktables in list 'l' up
 ** to element 'f'
 */
clearbyvalues :: fn(g : ptr[mut global_State], l : ptr[mut GCObject], f : ptr[mut GCObject]) {
    not_ported("lgc.c's clearbyvalues isn't ported")
}

/** Frees upvalue uv, unlinking it from its thread's open upvalues first if it's open. */
freeupval :: fn(L : ptr[mut lua_State], uv : ptr[mut UpVal]) {
    if upisopen(uv) {
        luaF_unlinkupval(uv)
    }
    luaM_free(L, uv)
}

/**
 * Frees object o and what it owns, through L; a short string leaves the string table first, and an external string
 * whose memory it owns frees that with its falloc.
 */
freeobj :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject]) {
    newmem := if LUAI_ASSERT { gettotalbytes(G(L)) - objsize(o) } else { 0 } // assert_code
    match o.tt {
        case LUA_VPROTO => {
            luaF_freeproto(L, gco2p(o))
        }
        case LUA_VUPVAL => {
            freeupval(L, gco2upv(o))
        }
        case LUA_VLCL => {
            cl := gco2lcl(o)
            luaM_freemem(L, cast[rawptr](cl), sizeLclosure(cast[i32](cl.nupvalues)))
        }
        case LUA_VCCL => {
            cl := gco2ccl(o)
            luaM_freemem(L, cast[rawptr](cl), sizeCclosure(cast[i32](cl.nupvalues)))
        }
        case LUA_VTABLE => {
            luaH_free(L, gco2t(o))
        }
        case LUA_VTHREAD => {
            luaE_freethread(L, gco2th(o))
        }
        case LUA_VUSERDATA => {
            u := gco2u(o)
            luaM_freemem(L, cast[rawptr](o), sizeudata(cast[i32](u.nuvalue), u.len))
        }
        case LUA_VSHRSTR => {
            ts := gco2ts(o)
            luaS_remove(L, ts) // remove it from hash table
            luaM_freemem(L, cast[rawptr](ts), sizestrshr(cast[usize](cast[u8](ts.shrlen))))
        }
        case LUA_VLNGSTR => {
            ts := gco2ts(o)
            if ts.shrlen == LSTRMEM {
                // must free external string?
                falloc := ts.falloc or_else abort_state("an external string with no falloc")
                falloc(ts.ud, cast[rawptr](ts.contents.data), ts.u.lnglen + 1, 0)
            }
            luaM_freemem(L, cast[rawptr](ts), luaS_sizelngstr(ts.u.lnglen, cast[i32](ts.shrlen)))
        }
        case _ => lua_assert(false)
    }
    lua_assert(!LUAI_ASSERT || gettotalbytes(G(L)) == newmem)
}

/*
 ** sweep at most 'countin' elements from a list of GCObjects erasing dead
 ** objects, where a dead object is one marked with the old (non current)
 ** white; change all non-dead objects back to white (and new), preparing
 ** for next collection cycle. Return where to continue the traversal or
 ** NULL if list is finished.
 */
sweeplist :: fn(
    L : ptr[mut lua_State],
    p : ptr[mut ptr[mut GCObject]],
    countin : l_mem
) -> Result[ptr[mut ptr[mut GCObject]], Thrown] {
    not_ported("lgc.c's sweeplist isn't ported")
}

/*
 ** sweep a list until a live object (or end of list)
 */
sweeptolive :: fn(
    L : ptr[mut lua_State],
    p : ptr[mut ptr[mut GCObject]]
) -> Result[ptr[mut ptr[mut GCObject]], Thrown] {
    not_ported("lgc.c's sweeptolive isn't ported")
}

/*
 ** If possible, shrink string table.
 */
checkSizes :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's checkSizes isn't ported")
}

/*
 ** Get the next udata to be finalized from the 'tobefnz' list, and
 ** link it back into the 'allgc' list.
 */
udata2finalize :: fn(g : ptr[mut global_State]) -> ptr[mut GCObject] {
    not_ported("lgc.c's udata2finalize isn't ported")
}

// Upstream: a Pfunc; its type is that function type's
dothecall :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("lgc.c's dothecall isn't ported")
}

GCTM :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's GCTM isn't ported")
}

/*
 ** call all pending finalizers
 */
callallpendingfinalizers :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's callallpendingfinalizers isn't ported")
}

/*
 ** find last 'next' field in list 'p' list (to add elements in its end)
 */
findlast :: fn(p : ptr[mut ptr[mut GCObject]]) -> ptr[mut ptr[mut GCObject]] {
    not_ported("lgc.c's findlast isn't ported")
}

/*
 ** Move all unreachable objects (or 'all' objects) that need
 ** finalization from list 'finobj' to list 'tobefnz' (to be finalized).
 ** (Note that objects after 'finobjold1' cannot be white, so they
 ** don't need to be traversed. In incremental mode, 'finobjold1' is NULL,
 ** so the whole list is traversed.)
 */
separatetobefnz :: fn(g : ptr[mut global_State], all : i32) {
    not_ported("lgc.c's separatetobefnz isn't ported")
}

/*
 ** If pointer 'p' points to 'o', move it to the next element.
 */
checkpointer :: fn(p : ptr[mut ptr[mut GCObject]], o : ptr[mut GCObject]) {
    not_ported("lgc.c's checkpointer isn't ported")
}

/*
 ** Correct pointers to objects inside 'allgc' list when
 ** object 'o' is being removed from the list.
 */
correctpointers :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]) {
    not_ported("lgc.c's correctpointers isn't ported")
}

/*
 ** if object 'o' has a finalizer, remove it from 'allgc' list (must
 ** search the list to find it) and link it in 'finobj' list.
 */
/**
 * Marks o, whose metatable is now mt, for finalizing if mt has a __gc and the state isn't closing: o moves from
 * allgc to finobj, where the collector finds it.
 *
 * Upstream: before L4 (no collector, so nothing is ever finalized) it does nothing, leaving o in allgc, where
 * lua_close frees it; L4 ports the move.
 */
luaC_checkfinalizer :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject], mt : ptr[mut Table]) -> Result[void, Thrown] {
    if !LGC_PORTED {
        return .Ok
    }
    not_ported("lgc.c's luaC_checkfinalizer isn't ported")
}

/*
 ** Set the "time" to wait before starting a new incremental cycle;
 ** cycle will start when number of bytes in use hits the threshold of
 ** approximately (marked * pause / 100).
 */
setpause :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's setpause isn't ported")
}

/*
 ** Sweep a list of objects to enter generational mode.  Deletes dead
 ** objects and turns the non dead to old. All non-dead threads---which
 ** are now old---must be in a gray list. Everything else is not in a
 ** gray list. Open upvalues are also kept gray.
 */
sweep2old :: fn(L : ptr[mut lua_State], p : ptr[mut ptr[mut GCObject]]) -> Result[void, Thrown] {
    not_ported("lgc.c's sweep2old isn't ported")
}

/*
 ** Sweep for generational mode. Delete dead objects. (Because the
 ** collection is not incremental, there are no "new white" objects
 ** during the sweep. So, any white object must be dead.) For
 ** non-dead objects, advance their ages and clear the color of
 ** new objects. (Old objects keep their colors.)
 ** The ages of G_TOUCHED1 and G_TOUCHED2 objects cannot be advanced
 ** here, because these old-generation objects are usually not swept
 ** here.  They will all be advanced in 'correctgraylist'. That function
 ** will also remove objects turned white here from any gray list.
 */
sweepgen :: fn(
    L : ptr[mut lua_State],
    g : ptr[mut global_State],
    p : ptr[mut ptr[mut GCObject]],
    limit : ptr[mut GCObject],
    pfirstold1 : ptr[mut ptr[mut GCObject]],
    paddedold : ptr[mut l_mem]
) -> Result[ptr[mut ptr[mut GCObject]], Thrown] {
    not_ported("lgc.c's sweepgen isn't ported")
}

/*
 ** Correct a list of gray objects. Return a pointer to the last element
 ** left on the list, so that we can link another list to the end of
 ** this one.
 ** Because this correction is done after sweeping, young objects might
 ** be turned white and still be in the list. They are only removed.
 ** 'TOUCHED1' objects are advanced to 'TOUCHED2' and remain on the list;
 ** Non-white threads also remain on the list. 'TOUCHED2' objects and
 ** anything else become regular old, are marked black, and are removed
 ** from the list.
 */
correctgraylist :: fn(p : ptr[mut ptr[mut GCObject]]) -> ptr[mut ptr[mut GCObject]] {
    not_ported("lgc.c's correctgraylist isn't ported")
}

/*
 ** Correct all gray lists, coalescing them into 'grayagain'.
 */
correctgraylists :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's correctgraylists isn't ported")
}

/*
 ** Mark black 'OLD1' objects when starting a new young collection.
 ** Gray objects are already in some gray list, and so will be visited in
 ** the atomic step.
 */
markold :: fn(g : ptr[mut global_State], from : ptr[mut GCObject], to : ptr[mut GCObject]) {
    not_ported("lgc.c's markold isn't ported")
}

/*
 ** Finish a young-generation collection.
 */
finishgencycle :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's finishgencycle isn't ported")
}

/*
 ** Shifts from a minor collection to major collections. It starts in
 ** the "sweep all" state to clear all objects, which are mostly black
 ** in generational mode.
 */
minor2inc :: fn(L : ptr[mut lua_State], g : ptr[mut global_State], kind : lu_byte) -> Result[void, Thrown] {
    not_ported("lgc.c's minor2inc isn't ported")
}

/*
 ** Decide whether to shift to major mode. It shifts if the accumulated
 ** number of added old bytes (counted in 'GCmarked') is larger than
 ** 'minormajor'% of the number of lived bytes after the last major
 ** collection. (This number is kept in 'GCmajorminor'.)
 */
checkminormajor :: fn(g : ptr[mut global_State]) -> i32 {
    not_ported("lgc.c's checkminormajor isn't ported")
}

/*
 ** Does a young collection. First, mark 'OLD1' objects. Then does the
 ** atomic step. Then, check whether to continue in minor mode. If so,
 ** sweep all lists and advance pointers. Finally, finish the collection.
 */
youngcollection :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's youngcollection isn't ported")
}

/*
 ** Clears all gray lists, sweeps objects, and prepare sublists to enter
 ** generational mode. The sweeps remove dead objects and turn all
 ** surviving objects to old. Threads go back to 'grayagain'; everything
 ** else is turned black (not in any gray list).
 */
atomic2gen :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's atomic2gen isn't ported")
}

/*
 ** Set debt for the next minor collection, which will happen when
 ** total number of bytes grows 'genminormul'% in relation to
 ** the base, GCmajorminor, which is the number of bytes being used
 ** after the last major collection.
 */
setminordebt :: fn(g : ptr[mut global_State]) {
    not_ported("lgc.c's setminordebt isn't ported")
}

/*
 ** Enter generational mode. Must go until the end of an atomic cycle
 ** to ensure that all objects are correctly marked and weak tables
 ** are cleared. Then, turn all objects into old and finishes the
 ** collection.
 */
entergen :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's entergen isn't ported")
}

/*
 ** Change collector mode to 'newmode'.
 */
/**
 * Changes the collector's mode to newmode (KGC_INC or KGC_GENMINOR), finishing what the old mode needs first.
 *
 * Upstream: until lgc is ported (L4) the collector stays incremental: asked for the mode it's in, it does nothing, as
 * upstream's; asked for the other, it raises "'luaC_changemode' is not ported yet", an error a script can catch
 * (collectgarbage("generational")), rather than ending the program.
 */
luaC_changemode :: fn(L : ptr[mut lua_State], newmode : i32) -> Result[void, Thrown] {
    if !LGC_PORTED {
        if newmode == cast[i32](G(L).gckind) {
            return .Ok // does it need to change?
        }
        return .Error(luaG_runerror(L, "'luaC_changemode' is not ported yet"))
    }
    not_ported("lgc.c's luaC_changemode isn't ported")
}

/*
 ** Does a full collection in generational mode.
 */
fullgen :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's fullgen isn't ported")
}

/*
 ** After an atomic incremental step from a major collection,
 ** check whether collector could return to minor collections.
 ** It checks whether the number of bytes 'tobecollected'
 ** is greater than 'majorminor'% of the number of bytes added
 ** since the last collection ('addedbytes').
 */
checkmajorminor :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[i32, Thrown] {
    not_ported("lgc.c's checkmajorminor isn't ported")
}

/*
 ** Enter first sweep phase.
 ** The call to 'sweeptolive' makes the pointer point to an object
 ** inside the list (instead of to the header), so that the real sweep do
 ** not need to skip objects created between "now" and the start of the
 ** real sweep.
 */
entersweep :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's entersweep isn't ported")
}

/*
 ** Delete all objects in list 'p' until (but not including) object
 ** 'limit'.
 */

/** Frees every object of list p, linked through next, up to limit (not freed), or to the list's end for null. */
deletelist :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject]?, limit : ptr[mut GCObject]?) {
    current := p
    loop {
        o := current or_break
        if limit is_some && o == bit_cast[ptr[mut GCObject]](limit) {
            break
        }
        next := o.next
        freeobj(L, o)
        current = next
    }
}

/*
 ** Call all finalizers of the objects in the given Lua state, and
 ** then free all objects, except for the main thread.
 */

/**
 * Runs every pending finalizer of L's state, then frees all its objects but the main thread: those in allgc and the
 * fixed ones. After it no finalizer runs (gcstp is GCSTPCLS).
 *
 * @return Raises only what a finalizer would.
 */
luaC_freeallobjects :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    g.gcstp = GCSTPCLS // no extra finalizers after here
    if LGC_PORTED {
        // Upstream: no finalizers before L4 (plan.md), so no mode to change and nothing to separate or call
        luaC_changemode(L, KGC_INC)?
        separatetobefnz(g, 1) // separate all objects with finalizers
        lua_assert(g.finobj is_none)
        callallpendingfinalizers(L)?
    }
    lua_assert(g.finobj is_none && g.tobefnz is_none)
    deletelist(L, g.allgc, obj2gco(mainthread(g)))
    lua_assert(g.finobj is_none) // no new finalizers
    deletelist(L, g.fixedgc, null) // collect fixed objects
    lua_assert(g.strt.nuse == 0)
    return .Ok
}

atomic :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's atomic isn't ported")
}

/*
 ** Do a sweep step. The normal case (not fast) sweeps at most GCSWEEPMAX
 ** elements. The fast case sweeps the whole list.
 */
sweepstep :: fn(
    L : ptr[mut lua_State],
    g : ptr[mut global_State],
    nextstate : lu_byte,
    nextlist : ptr[mut ptr[mut GCObject]],
    fast : i32
) -> Result[void, Thrown] {
    not_ported("lgc.c's sweepstep isn't ported")
}

singlestep :: fn(L : ptr[mut lua_State], fast : i32) -> Result[l_mem, Thrown] {
    not_ported("lgc.c's singlestep isn't ported")
}

/*
 ** Advances the garbage collector until it reaches the given state.
 ** (The option 'fast' is only for testing; in normal code, 'fast'
 ** here is always true.)
 */
luaC_runtilstate :: fn(L : ptr[mut lua_State], state : i32, fast : i32) -> Result[void, Thrown] {
    not_ported("lgc.c's luaC_runtilstate isn't ported")
}

/*
 ** Performs a basic incremental step. The step size is
 ** converted from bytes to "units of work"; then the function loops
 ** running single steps until adding that many units of work or
 ** finishing a cycle (pause state). Finally, it sets the debt that
 ** controls when next step will be performed.
 */
incstep :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's incstep isn't ported")
}

/*
 ** Performs a basic GC step if collector is running. (If collector was
 ** stopped by the user, set a reasonable debt to avoid it being called
 ** at every single check.)
 */
luaC_step :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's luaC_step isn't ported")
}

/*
 ** Perform a full collection in incremental mode.
 ** Before running the collection, check 'keepinvariant'; if it is true,
 ** there may be some objects marked as black, so the collector has
 ** to sweep all objects to turn them back to white (as white has not
 ** changed, nothing will be collected).
 */
fullinc :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's fullinc isn't ported")
}

/*
 ** Performs a full GC cycle; if 'isemergency', set a flag to avoid
 ** some operations which could change the interpreter state in some
 ** unexpected ways (running finalizers and shrinking some structures).
 */
/**
 * Runs a full collection; an emergency one (isemergency 1) runs no finalizers and shrinks nothing.
 *
 * Upstream: until lgc is ported (L4) nothing is collected: it raises "'luaC_fullgc' is not ported yet", an error a
 * script can catch (collectgarbage("collect")), rather than ending the program. Its emergency callers (lmem's
 * tryagain, lstring's growstrtab) don't reach it before L4.
 */
luaC_fullgc :: fn(L : ptr[mut lua_State], isemergency : i32) -> Result[void, Thrown] {
    if !LGC_PORTED {
        return .Error(luaG_runerror(L, "'luaC_fullgc' is not ported yet"))
    }
    not_ported("lgc.c's luaC_fullgc isn't ported")
}
