package lua

import intrinsics from "base:intrinsics"

/*
 * lgc.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Garbage Collector
 *
 * The collector is upstream's: incremental, and generational with incremental major collections. Its objects are a
 * trusted heap of raw pointers (plan.md 2.5), linked through their 'next' fields (allgc, finobj, tobefnz, fixedgc)
 * and their 'gclist' fields (the gray lists). Upstream's GCObject ** (a pointer to a list's link) is a GCObjectLink.
 */

/** Whether all of lgc.c is ported. */
LGC_PORTED :: true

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
 * Collectable objects may have one of three colors: white, which means
 * the object is not marked; gray, which means the object is marked, but
 * its references may be not marked; and black, which means that the
 * object and all its references are marked.  The main invariant of the
 * garbage collector, while marking objects, is that a black object can
 * never point to a white one. Moreover, any gray object must be in a
 * "gray list" (gray, grayagain, weak, allweak, ephemeron) so that it
 * can be visited again before finishing the collection cycle. (Open
 * upvalues are an exception to this rule, as they are attached to
 * a corresponding thread.)  These lists have no meaning when the
 * invariant is not being enforced (e.g., sweep phase).
 */

/** Whether g is sweeping. */
issweepphase :: fn(g : ptr[global_State]) -> bool {
    return GCSswpallgc <= g.gcstate && g.gcstate <= GCSswpend
}

/*
 * macro to tell when main invariant (white objects cannot point to black
 * ones) must be kept. During a collection, the sweep phase may break
 * the invariant, as objects turned white may point to still-black
 * objects. The invariant is restored when sweep ends and all objects
 * are white again.
 */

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

/*
 * Layout for bit use in 'marked' field. First three bits are
 * used for object "age" in generational mode. Last bit is used
 * by tests.
 */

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

/*
 * object age in generational mode: G_NEW, created in current cycle; G_SURVIVAL, created in previous cycle; G_OLD0,
 * marked old by frw. barrier in this cycle; G_OLD1, first full cycle as old; G_OLD, really old object (not to be
 * visited); G_TOUCHED1, old object touched this cycle; G_TOUCHED2, old object touched in previous cycle.
 */

/** o's age, for the generational mode: G_NEW to G_TOUCHED2. */
getage :: fn(o : ptr[GCObject]) -> i32 {
    return cast[i32](o.marked) & AGEBITS
}

/** Sets o's age to a, G_NEW to G_TOUCHED2. */
setage :: fn(o : ptr[mut GCObject], a : i32) {
    o.marked = cast[lu_byte]((cast[i32](o.marked) & ~AGEBITS) | a)
}

/** Whether o is old: any age past G_SURVIVAL. */
isold :: fn(o : ptr[GCObject]) -> bool {
    return getage(o) > G_SURVIVAL
}

/*
 * In generational mode, objects are created 'new'. After surviving one
 * cycle, they become 'survival'. Both 'new' and 'survival' can point
 * to any other object, as they are traversed at the end of the cycle.
 * We call them both 'young' objects.
 * If a survival object survives another cycle, it becomes 'old1'.
 * 'old1' objects can still point to survival objects (but not to
 * new objects), so they still must be traversed. After another cycle
 * (that, being old, 'old1' objects will "survive" no matter what)
 * finally the 'old1' object becomes really 'old', and then they
 * are no more traversed.
 *
 * To keep its invariants, the generational mode uses the same barriers
 * also used by the incremental mode. If a young object is caught in a
 * forward barrier, it cannot become old immediately, because it can
 * still point to other young objects. Instead, it becomes 'old0',
 * which in the next cycle becomes 'old1'. So, 'old0' objects is
 * old but can point to new and survival objects; 'old1' is old
 * but cannot point to new objects; and 'old' cannot point to any
 * young object.
 *
 * If any old object ('old0', 'old1', 'old') is caught in a back
 * barrier, it becomes 'touched1' and goes into a gray list, to be
 * visited at the end of the cycle.  There it evolves to 'touched2',
 * which can point to survivals but not to new objects. In yet another
 * cycle then it becomes 'old' again.
 *
 * The generational mode must also control the colors of objects,
 * because of the barriers.  While the mutator is running, young objects
 * are kept white. 'old', 'old1', and 'touched2' objects are kept black,
 * as they cannot point to new objects; exceptions are threads and open
 * upvalues, which age to 'old1' and 'old' but are kept gray. 'old0'
 * objects may be gray or black, as in the incremental mode. 'touched1'
 * objects are kept gray, as they must be visited again at the end of
 * the cycle.
 */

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

/*
 * Does one step of collection when debt becomes zero. 'pre'/'pos'
 * allows some adjustments to be done only when needed. macro
 * 'condchangemem' is used only for heavy tests (forcing a full
 * GC cycle on every opportunity)
 */

/**
 * Runs a collector step when g's debt is due (luaC_checkGC; luaC_condGC with no pre and pos code). Callers with pre
 * and pos code (the VM's checkGC, lua_gc's LUA_GCSTEP) write luaC_condGC out.
 *
 * Then, in a LUA_HARDMEMTESTS build, a full collection (condchangemem).
 *
 * @return Raises what luaC_step raises: a finalizer's error is a warning, so nothing but, in the test build, what
 *     luai_tracegc's traced function raises.
 */
luaC_checkGC :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    if G(L).GCdebt <= 0 {
        luaC_step(L)?
    }
    condchangemem(L, 0)?
    return .Ok
}

/**
 * A full collection while the collector runs, in a LUA_HARDMEMTESTS build only (condchangemem, with no pre and pos
 * code: a caller with some writes it around the call). Nothing otherwise.
 *
 * @param emg 1 for an emergency collection (luaH_newkey's), which runs no finalizers; 0 for a full one.
 * @return Raises what luaC_fullgc raises.
 */
condchangemem :: fn(L : ptr[mut lua_State], emg : i32) -> Result[void, Thrown] {
    if LUA_HARDMEMTESTS && gcrunning(G(L)) {
        luaC_fullgc(L, emg)?
    }
    return .Ok
}

/*
 * Upstream: the two barriers' tests carry no l_unlikely. In C, luaC_barrier_ and luaC_barrierback_ live in lgc.c, so
 * lvm.c only calls them; here LLVM inlines them into luaV_execute, and their bodies on a path it guesses warm made it
 * keep pc on the stack (a store and a reload every instruction: fannkuch 1.39x C -> 1.77x). The hint restores
 * upstream's shape, the barrier's work out of the hot path (fannkuch 1.43x).
 */

/** The barrier for a black object p made to point to object o (luaC_objbarrier). */
luaC_objbarrier :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject], o : ptr[mut GCObject]) {
    if intrinsics.unlikely(isblack(p) && iswhite(o)) {
        // Upstream: no l_unlikely (see above)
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
    if intrinsics.unlikely(isblack(p) && iswhite(o)) {
        // Upstream: no l_unlikely (see luaC_objbarrier)
        luaC_barrierback_(L, p)
    }
}

/** The backward barrier for an object p, a table, made to hold value v (luaC_barrierback). */
luaC_barrierback :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject], v : ptr[TValue]) {
    if iscollectable(v) {
        luaC_objbarrierback(L, p, gcvalue(v))
    }
}

/*
 * Maximum number of elements to sweep in each single step.
 * (Large enough to dissipate fixed overheads but small enough
 * to allow small steps for the collector.)
 */
GCSWEEPMAX :: 20

/*
 * Cost (in work units) of running one finalizer.
 */
CWUFIN :: 10

/** mask with all color bits */
maskcolors :: (1 << BLACKBIT) | WHITEBITS

/** mask with all GC bits */
maskgcbits :: maskcolors | AGEBITS

/**
 * A link in one of the collector's lists: the 'next' (or 'gclist', 'twups'...) field holding the following object,
 * or the list's head in global_State.
 *
 * Upstream: GCObject **.
 */
GCObjectLink :: alias ptr[mut Optional[ptr[mut GCObject]]]

/*
 * A collectable object is never on the stack: luaC_newobj makes it, or it's the main thread inside the global_State
 * block. But a function's pointer parameter is local to it unless marked #escaping (docs/memory.md), which would
 * spread from the collector to every barrier's caller; so where the collector links an object it was given into a
 * list, it says the object is on the heap, as lstate's onheap does for a thread.
 */

/** A collectable object, known to be on the heap: what gcheap gives. */
GCObjectHandle :: distinct alias ptr[mut GCObject] #unrestricted

/** Object o as a handle, which the heap may hold: o must be a collectable object (never a copy on the stack). */
gcheap :: fn(o : ptr[mut GCObject]) -> GCObjectHandle {
    return cast[GCObjectHandle](o)
}

/** Erases all of x's color bits, then sets only g's current white (makewhite). */
makewhite :: fn(g : ptr[global_State], x : ptr[mut GCObject]) {
    x.marked = cast[lu_byte]((cast[i32](x.marked) & ~maskcolors) | cast[i32](luaC_white(g)))
}

/** Makes x gray: neither white nor black (set2gray). */
set2gray :: fn(x : ptr[mut GCObject]) {
    resetbits(&x.marked, maskcolors)
}

/** Makes x black, from any color (set2black). */
set2black :: fn(x : ptr[mut GCObject]) {
    x.marked = cast[lu_byte]((cast[i32](x.marked) & ~WHITEBITS) | bitmask(BLACKBIT))
}

/** Whether x holds a white object (valiswhite). */
valiswhite :: fn(x : ptr[TValue]) -> bool {
    return iscollectable(x) && iswhite(gcvalue(x))
}

/** Whether node n's key is a white object (keyiswhite). */
keyiswhite :: fn(n : ptr[Node]) -> bool {
    return keyiscollectable(n) && iswhite(gckey(n))
}

/*
 * Protected access to objects in values
 */

/** o's object, or null when o isn't collectable (gcvalueN). */
gcvalueN :: fn(o : ptr[TValue]) -> ptr[mut GCObject]? {
    return if iscollectable(o) { gcvalue(o) } else { null }
}

/*
 * Access to collectable objects in array part of tables
 */

/** The object in slot i (below t.asize) of t's array part, or null when it holds none (gcvalarr). */
gcvalarr :: fn(t : ptr[Table], i : u32) -> ptr[mut GCObject]? {
    return if (getArrTag(t, i)^ & BIT_ISCOLLECTABLE) != 0 { getArrVal(t, i).gc } else { null }
}

/** Marks o's object if it's white (markvalue); checks first, under LUAI_ASSERT, that it's alive. */
markvalue :: fn(g : ptr[mut global_State], o : ptr[TValue]) {
    checkliveness(mainthread(g), o)
    if valiswhite(o) {
        reallymarkobject(g, gcvalue(o))
    }
}

/** Marks node n's key if it's a white object (markkey). */
markkey :: fn(g : ptr[mut global_State], n : ptr[Node]) {
    if keyiswhite(n) {
        reallymarkobject(g, gckey(n))
    }
}

/** Marks t, any collectable object, if it's white (markobject). */
markobject :: fn[T](g : ptr[mut global_State], t : ptr[mut T]) {
    o := obj2gco(t)
    if iswhite(o) {
        reallymarkobject(g, o)
    }
}

/*
 * mark an object that can be NULL (either because it is really optional,
 * or it was stripped as debug info, or inside an uncompleted structure)
 */

/** markobject for t, or nothing when t is null (markobjectN). */
markobjectN :: fn[T](g : ptr[mut global_State], t : ptr[mut T]?) {
    o := t or_return void
    markobject(g, o)
}

/*
 * {======================================================
 * Generic functions
 * =======================================================
 */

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

/**
 * The link to the next gray object in o, the 'gclist' field of o's type: o must be a table, a closure, a thread, a
 * prototype, or a userdata with user values (the others have none).
 */
getgclist :: fn(o : ptr[mut GCObject]) -> GCObjectLink {
    match o.tt {
        case LUA_VTABLE => return &gco2t(o).gclist
        case LUA_VLCL => return &gco2lcl(o).gclist
        case LUA_VCCL => return &gco2ccl(o).gclist
        case LUA_VTHREAD => return &gco2th(o).gclist
        case LUA_VPROTO => return &gco2p(o).gclist
        case LUA_VUSERDATA => {
            u := gco2u(o)
            lua_assert(u.nuvalue > 0)
            return &u.gclist
        }
        // Upstream: lua_assert(0) and NULL; the port has no null link to give, so it aborts in every build
        case _ => abort_state("getgclist: an object with no gray-list link")
    }
}

/*
 * Link a collectable object 'o' with a known type into the list 'p'.
 * (Must be a macro to access the 'gclist' field in different types.)
 * Upstream: linkgclist(o, p); written out as linkgclist_(obj2gco(o), &o.gclist, &p) here.
 */

/**
 * Links o, which isn't gray, at the head of the gray list whose head is list, through o's link pnext, and makes o
 * gray: it's in a gray list now.
 */
linkgclist_ :: fn(o : ptr[mut GCObject], pnext : GCObjectLink, list : GCObjectLink) {
    lua_assert(!isgray(o)) // cannot be in a gray list
    pnext^ = list^
    list^ = cast[ptr[mut GCObject]](gcheap(o))
    set2gray(o) // now it is
}

/*
 * Link a generic collectable object 'o' into the list 'p'.
 */

/** Links o, of any type with a gray-list link, into the gray list whose head is list (linkobjgclist). */
linkobjgclist :: fn(o : ptr[mut GCObject], list : GCObjectLink) {
    linkgclist_(o, getgclist(o), list)
}

/*
 * Clear keys for empty entries in tables. If entry is empty, mark its
 * entry as dead. This allows the collection of the key, but keeps its
 * entry in the table: its removal could break a chain and could break
 * a table traversal.  Other places never manipulate dead keys, because
 * its associated empty value is enough to signal that the entry is
 * logically empty.
 */

/** Marks the key of n, whose value is empty, dead when it's collectable, so the key can be collected. */
clearkey :: fn(n : ptr[mut Node]) {
    lua_assert(isempty(gval(n)))
    if keyiscollectable(n) {
        setdeadkey(n) // unused key; remove it
    }
}

/*
 * tells whether a key or value can be cleared from a weak
 * table. Non-collectable objects are never removed from weak
 * tables. Strings behave as 'values', so are never removed too. for
 * other objects: if really collected, cannot keep them; for objects
 * being finalized, keep them in keys, but not in values
 */

/**
 * Whether o, a weak table's key's or value's object, is to be cleared from the table: it's white. Null (not
 * collectable) never is; a string never is, and is marked here.
 */
iscleared :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]?) -> bool {
    obj := o or_return false // non-collectable value
    if novariant(cast[i32](obj.tt)) == LUA_TSTRING {
        markobject(g, obj) // strings are 'values', so are never weak
        return false
    }
    return iswhite(obj)
}

/*
 * Barrier that moves collector forward, that is, marks the white object
 * 'v' being pointed by the black object 'o'.  In the generational
 * mode, 'v' must also become old, if 'o' is old; however, it cannot
 * be changed directly to OLD, because it may still point to non-old
 * objects. So, it is marked as OLD0. In the next cycle it will become
 * OLD1, and in the next it will finally become OLD (regular old). By
 * then, any object it points to will also be old.  If called in the
 * incremental sweep phase, it clears the black object to white (sweep
 * it) to avoid other barrier calls for this same object. (That cannot
 * be done is generational mode, as its sweep does not distinguish
 * white from dead.)
 */

/** The forward barrier: black o, alive, was made to point to white v, alive. */
luaC_barrier_ :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject], v : ptr[mut GCObject]) {
    g := G(L)
    lua_assert(isblack(o) && iswhite(v) && !isdead(g, v) && !isdead(g, o))
    if keepinvariant(g) {
        // must keep invariant?
        reallymarkobject(g, v) // restore invariant
        if isold(o) {
            lua_assert(!isold(v)) // white object could not be old
            setage(v, G_OLD0) // restore generational invariant
        }
    }
    else {
        // sweep phase
        lua_assert(issweepphase(g))
        if g.gckind != KGC_GENMINOR {
            // incremental mode?
            makewhite(g, o) // mark 'o' as white to avoid other barriers
        }
    }
}

/*
 * barrier that moves collector backward, that is, mark the black object
 * pointing to a white object as gray again.
 */

/** The backward barrier: black o, alive (a table, a userdata...), now points to a white object. */
luaC_barrierback_ :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject]) {
    g := G(L)
    lua_assert(isblack(o) && !isdead(g, o))
    lua_assert(g.gckind != KGC_GENMINOR || (isold(o) && getage(o) != G_TOUCHED1))
    if getage(o) == G_TOUCHED2 {
        // already in gray list?
        set2gray(o) // make it gray to become touched1
    }
    else {
        // link it in 'grayagain' and paint it gray
        linkobjgclist(o, &g.grayagain)
    }
    if isold(o) {
        // generational mode?
        setage(o, G_TOUCHED1) // touched in current cycle
    }
}

/** Makes o permanent: gray and old forever, moved from allgc, whose first object it must be, to fixedgc. */
luaC_fix :: fn(L : ptr[mut lua_State], o #escaping : ptr[mut GCObject]) {
    g := G(L)
    lua_assert(g.allgc == o) // object must be 1st in 'allgc' list!
    set2gray(o) // they will be gray forever
    setage(o, G_OLD) // and old forever
    g.allgc = o.next // remove object from 'allgc' list
    o.next = g.fixedgc // link it to 'fixedgc' list
    g.fixedgc = o
}

/*
 * create a new collectable object (with given type, size, and offset)
 * and link it to 'allgc' list.
 */

/**
 * A new collectable object of tag tt, sz bytes, linked to allgc in g's current white.
 *
 * @param offset Where the object's header starts in the block (a thread's lua_State follows LX's extra room).
 * @param zeroed Whether the rest of the object is zeroed; false when the caller sets all of it that's read, before
 *     anything that can collect.
 * @return The object's header; raises a memory error.
 */
luaC_newobjdt :: fn(
    L : ptr[mut lua_State],
    tt : lu_byte,
    sz : usize,
    offset : usize,
    zeroed : bool = true
) -> Result[ptr[mut GCObject], Thrown] {
    g := G(L)
    p := luaM_newobject(L, novariant(cast[i32](tt)), sz, zeroed)?
    o := cast[ptr[mut GCObject]](p + offset)
    o.marked = luaC_white(g)
    o.tt = tt
    o.next = g.allgc
    g.allgc = o
    return .Ok(o)
}

/*
 * create a new collectable object with no offset.
 */

/** luaC_newobjdt with no offset. */
luaC_newobj :: fn(
    L : ptr[mut lua_State],
    tt : lu_byte,
    sz : usize,
    zeroed : bool = true
) -> Result[ptr[mut GCObject], Thrown] {
    return luaC_newobjdt(L, tt, sz, 0, zeroed)
}

/* }====================================================== */

/*
 * {======================================================
 * Mark functions
 * =======================================================
 */

/*
 * Mark an object.  Userdata with no user values, strings, and closed
 * upvalues are visited and turned black here.  Open upvalues are
 * already indirectly linked through their respective threads in the
 * 'twups' list, so they don't go to the gray list; nevertheless, they
 * are kept gray to avoid barriers, as their values will be revisited
 * by the thread or by 'remarkupvals'.  Other objects are added to the
 * gray list to be visited (and turned black) later.  Both userdata and
 * upvalues can call this function recursively, but this recursion goes
 * for at most two levels: An upvalue cannot refer to another upvalue
 * (only closures can), and a userdata's metatable must be a table.
 */

/** Marks white object o, counting its bytes in GCmarked: black now, or gray and in the gray list. */
reallymarkobject :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]) {
    g.GCmarked += objsize(o)
    match o.tt {
        case LUA_VSHRSTR, LUA_VLNGSTR => {
            set2black(o) // nothing to visit
        }
        case LUA_VUPVAL => {
            uv := gco2upv(o)
            if upisopen(uv) {
                set2gray(o) // open upvalues are kept gray
            }
            else {
                set2black(o) // closed upvalues are visited here
            }
            markvalue(g, bit_cast[ptr[mut TValue]](uv.v.p)) // mark its content
        }
        case LUA_VUSERDATA => {
            u := gco2u(o)
            if u.nuvalue == 0 {
                // no user values?
                markobjectN(g, u.metatable) // mark its metatable
                set2black(o) // nothing else to mark
            }
            else {
                // Upstream: falls through to the case below
                linkobjgclist(o, &g.gray) // to be visited later
            }
        }
        case LUA_VLCL, LUA_VCCL, LUA_VTABLE, LUA_VTHREAD, LUA_VPROTO => {
            linkobjgclist(o, &g.gray) // to be visited later
        }
        case _ => lua_assert(false)
    }
}

/*
 * mark metamethods for basic types
 */

/** Marks the basic types' metatables. */
markmt :: fn(g : ptr[mut global_State]) {
    for i in 0..<LUA_NUMTYPES {
        markobjectN(g, g.mt[i])
    }
}

/*
 * mark all objects in list of being-finalized
 */

/** Marks every object in tobefnz. */
markbeingfnz :: fn(g : ptr[mut global_State]) {
    o := g.tobefnz
    loop {
        current := o or_break
        markobject(g, current)
        o = current.next
    }
}

/*
 * For each non-marked thread, simulates a barrier between each open
 * upvalue and its value. (If the thread is collected, the value will be
 * assigned to the upvalue, but then it can be too late for the barrier
 * to act. The "barrier" does not need to check colors: A non-marked
 * thread must be young; upvalues cannot be older than their threads; so
 * any visited upvalue must be young too.) Also removes the thread from
 * the list, as it was already visited. Removes also threads with no
 * upvalues, as they have nothing to be checked. (If the thread gets an
 * upvalue later, it will be linked in the list again.)
 */

/**
 * Marks the values of the visited open upvalues of every unmarked thread in twups, and takes out of twups those
 * threads and the ones with no open upvalues.
 */
remarkupvals :: fn(g : ptr[mut global_State]) {
    p : ptr[mut Optional[ptr[mut lua_State]]] = &g.twups
    loop {
        thread := p^ or_break
        if !iswhite(obj2gco(thread)) && thread.openupval is_some {
            p = &thread.twups // keep marked thread with upvalues in the list
        }
        else {
            // thread is not marked or without upvalues
            lua_assert(!isold(obj2gco(thread)) || thread.openupval is_none)
            p^ = thread.twups // remove thread from the list
            thread.twups = thread // mark that it is out of list
            next := thread.openupval
            loop {
                uv := next or_break
                lua_assert(getage(obj2gco(uv)) <= getage(obj2gco(thread)))
                if !iswhite(obj2gco(uv)) {
                    // upvalue already visited?
                    lua_assert(upisopen(uv) && isgray(obj2gco(uv)))
                    markvalue(g, bit_cast[ptr[mut TValue]](uv.v.p)) // mark its value
                }
                next = uv.u.open.next
            }
        }
    }
}

/** Empties every gray list. */
cleargraylists :: fn(g : ptr[mut global_State]) {
    g.gray = null
    g.grayagain = null
    g.weak = null
    g.allweak = null
    g.ephemeron = null
}

/*
 * mark root set and reset all gray lists, to start a new collection.
 * 'GCmarked' is initialized to count the total number of live bytes
 * during a cycle.
 */

/** Starts a cycle: empties the gray lists and GCmarked, and marks the roots. */
restartcollection :: fn(g : ptr[mut global_State]) {
    cleargraylists(g)
    g.GCmarked = 0
    markobject(g, mainthread(g))
    markvalue(g, &g.l_registry)
    markmt(g)
    markbeingfnz(g) // mark any finalizing object left from previous cycle
}

/* }====================================================== */

/*
 * {======================================================
 * Traverse functions
 * =======================================================
 */

/*
 * Check whether object 'o' should be kept in the 'grayagain' list for
 * post-processing by 'correctgraylist'. (It could put all old objects
 * in the list and leave all the work to 'correctgraylist', but it is
 * more efficient to avoid adding elements that will be removed.) Only
 * TOUCHED1 objects need to be in the list. TOUCHED2 doesn't need to go
 * back to a gray list, but then it must become OLD. (That is what
 * 'correctgraylist' does when it finds a TOUCHED2 object.)
 * This function is a no-op in incremental mode, as objects cannot be
 * marked as touched in that mode.
 */

/** Links black o back into grayagain if it's G_TOUCHED1; a G_TOUCHED2 one becomes G_OLD. */
genlink :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]) {
    lua_assert(isblack(o))
    if getage(o) == G_TOUCHED1 {
        // touched in this cycle?
        linkobjgclist(o, &g.grayagain) // link it back in 'grayagain'
    }
    else if getage(o) == G_TOUCHED2 {
        // everything else do not need to be linked back
        setage(o, G_OLD) // advance age
    }
}

/*
 * Traverse a table with weak values and link it to proper list. During
 * propagate phase, keep it in 'grayagain' list, to be revisited in the
 * atomic phase. In the atomic phase, if table has any white value,
 * put it in 'weak' list, to be cleared; otherwise, call 'genlink'
 * to check table age in generational mode.
 */

/** Traverses h, whose values are weak: marks its keys, and links it where its weak values will be seen to. */
traverseweakvalue :: fn(g : ptr[mut global_State], h : ptr[mut Table]) {
    /*
     * if there is array part, assume it may have white values (it is not
     * worth traversing it now just to check)
     */
    hasclears := h.asize > 0
    for i in 0..<h.node.count {
        // traverse hash part
        n := &h.node[i]
        if isempty(gval(n)) {
            // entry is empty?
            clearkey(n) // clear its key
        }
        else {
            lua_assert(!keyisnil(n))
            markkey(g, n)
            if !hasclears && iscleared(g, gcvalueN(gval(n))) {
                // a white value?
                hasclears = true // table will have to be cleared
            }
        }
    }
    if g.gcstate == GCSpropagate {
        linkgclist_(obj2gco(h), &h.gclist, &g.grayagain) // must retraverse it in atomic phase
    }
    else if hasclears {
        linkgclist_(obj2gco(h), &h.gclist, &g.weak) // has to be cleared later
    }
    else {
        genlink(g, obj2gco(h))
    }
}

/*
 * Traverse the array part of a table.
 */

/** Marks the white objects of h's array part; whether it marked any. */
traversearray :: fn(g : ptr[mut global_State], h : ptr[mut Table]) -> bool {
    asize := h.asize
    marked := false // true if some object is marked in this traversal
    for i in 0..<asize {
        found := gcvalarr(h, i)
        if found is_some {
            o := bit_cast[ptr[mut GCObject]](found)
            if iswhite(o) {
                marked = true
                reallymarkobject(g, o)
            }
        }
    }
    return marked
}

/*
 * Traverse an ephemeron table and link it to proper list. Returns true
 * iff any object was marked during this traversal (which implies that
 * convergence has to continue). During propagation phase, keep table
 * in 'grayagain' list, to be visited again in the atomic phase. In
 * the atomic phase, if table has any white->white entry, it has to
 * be revisited during ephemeron convergence (as that key may turn
 * black). Otherwise, if it has any white key, table has to be cleared
 * (in the atomic phase). In generational mode, some tables
 * must be kept in some gray list for post-processing; this is done
 * by 'genlink'.
 */

/**
 * Traverses ephemeron table h (weak keys): marks its array part, and each value whose key is marked.
 *
 * @param inv Whether to traverse the hash part from its end (convergeephemerons alternates).
 * @return Whether it marked anything.
 */
traverseephemeron :: fn(g : ptr[mut global_State], h : ptr[mut Table], inv : bool) -> bool {
    hasclears := false // true if table has white keys
    hasww := false // true if table has entry "white-key -> white-value"
    nsize := h.node.count
    marked := traversearray(g, h) // traverse array part
    /*
     * traverse hash part; if 'inv', traverse descending
     * (see 'convergeephemerons')
     */
    for i in 0..<nsize {
        n := if inv { &h.node[nsize - 1 - i] } else { &h.node[i] }
        if isempty(gval(n)) {
            // entry is empty?
            clearkey(n) // clear its key
        }
        else if iscleared(g, gckeyN(n)) {
            // key is not marked (yet)?
            hasclears = true // table must be cleared
            if valiswhite(gval(n)) {
                // value not marked yet?
                hasww = true // white-white entry
            }
        }
        else if valiswhite(gval(n)) {
            // value not marked yet?
            marked = true
            reallymarkobject(g, gcvalue(gval(n))) // mark it now
        }
    }
    // link table into proper list
    if g.gcstate == GCSpropagate {
        linkgclist_(obj2gco(h), &h.gclist, &g.grayagain) // must retraverse it in atomic phase
    }
    else if hasww {
        // table has white->white entries?
        linkgclist_(obj2gco(h), &h.gclist, &g.ephemeron) // have to propagate again
    }
    else if hasclears {
        // table has white keys?
        linkgclist_(obj2gco(h), &h.gclist, &g.allweak) // may have to clean white keys
    }
    else {
        genlink(g, obj2gco(h)) // check whether collector still needs to see it
    }
    return marked
}

/** Traverses h, which isn't weak: marks everything it holds. */
traversestrongtable :: fn(g : ptr[mut global_State], h : ptr[mut Table]) {
    _ = traversearray(g, h)
    for i in 0..<h.node.count {
        // traverse hash part
        n := &h.node[i]
        if isempty(gval(n)) {
            // entry is empty?
            clearkey(n) // clear its key
        }
        else {
            lua_assert(!keyisnil(n))
            markkey(g, n)
            markvalue(g, gval(n))
        }
    }
    genlink(g, obj2gco(h))
}

/*
 * (result & 1) iff weak values; (result & 2) iff weak keys.
 */

/**
 * h's weakness, from its metatable's __mode: 1 for weak values ('v' in it), 2 for weak keys ('k'), 3 for both, 0
 * when neither or when __mode isn't a string. The string is read up to its first '\0', as upstream's strchr.
 */
getmode :: fn(g : ptr[mut global_State], h : ptr[mut Table]) -> i32 {
    found := gfasttm(g, h.metatable, .TM_MODE)
    mode := found or_return 0
    if !ttisstring(mode) {
        return 0 // ignore non-string modes
    }
    smode := getstr(tsvalue(mode))
    weakkey : i32 = 0
    weakvalue : i32 = 0
    for b in smode {
        if b == 0 {
            break // Upstream: strchr stops at the C string's end
        }
        if b == cast[u8]('k') {
            weakkey = 1
        }
        else if b == cast[u8]('v') {
            weakvalue = 1
        }
    }
    return (weakkey << 1) | weakvalue
}

/** Traverses table h by its weakness, marking its metatable; the work done, in slots. */
traversetable :: fn(g : ptr[mut global_State], h : ptr[mut Table]) -> l_mem {
    markobjectN(g, h.metatable)
    mode := getmode(g, h)
    match mode {
        case 0 => traversestrongtable(g, h) // not weak
        case 1 => traverseweakvalue(g, h) // weak values
        case 2 => _ = traverseephemeron(g, h, false) // weak keys
        case _ => {
            // all weak; nothing to traverse
            if g.gcstate == GCSpropagate {
                linkgclist_(obj2gco(h), &h.gclist, &g.grayagain) // must visit again its metatable
            }
            else {
                linkgclist_(obj2gco(h), &h.gclist, &g.allweak) // must clear collected entries
            }
        }
    }
    return cast[l_mem](1 + 2 * sizenode(h) + cast[l_mem](h.asize))
}

/** Traverses userdata u: its metatable and user values; the work done, in slots. */
traverseudata :: fn(g : ptr[mut global_State], u : ptr[mut Udata]) -> l_mem {
    markobjectN(g, u.metatable) // mark its metatable
    uv := udata_uv(u)
    for i in 0..<uv.count {
        markvalue(g, &uv[i].uv)
    }
    genlink(g, obj2gco(u))
    return 1 + cast[l_mem](u.nuvalue)
}

/*
 * Traverse a prototype. (While a prototype is being build, its
 * arrays can be larger than needed; the extra slots are filled with
 * NULL, so the use of 'markobjectN')
 */

/** Traverses prototype f: its source, constants, names and nested prototypes; the work done, in slots. */
traverseproto :: fn(g : ptr[mut global_State], f : ptr[mut Proto]) -> l_mem {
    markobjectN(g, f.source)
    for i in 0..<f.k.count {
        // mark literals
        markvalue(g, &f.k[i])
    }
    for i in 0..<f.upvalues.count {
        // mark upvalue names
        markobjectN(g, f.upvalues[i].name)
    }
    for i in 0..<f.p.count {
        // mark nested protos
        markobjectN(g, f.p[i])
    }
    for i in 0..<f.locvars.count {
        // mark local-variable names
        markobjectN(g, f.locvars[i].varname)
    }
    return cast[l_mem](1 + f.sizek + f.sizeupvalues + f.sizep + f.sizelocvars)
}

/** Traverses C closure cl: its upvalues; the work done, in slots. */
traverseCclosure :: fn(g : ptr[mut global_State], cl : ptr[mut CClosure]) -> l_mem {
    upvalue := cclosure_upvalue(cl)
    for i in 0..<upvalue.count {
        // mark its upvalues
        markvalue(g, &upvalue[i])
    }
    return 1 + cast[l_mem](cl.nupvalues)
}

/*
 * Traverse a Lua closure, marking its prototype and its upvalues.
 * (Both can be NULL while closure is being created.)
 */

/** Traverses Lua closure cl: its prototype and upvalues, either of which may be null still; the work, in slots. */
traverseLclosure :: fn(g : ptr[mut global_State], cl : ptr[mut LClosure]) -> l_mem {
    markobjectN(g, cl.p) // mark its prototype
    upvals := lclosure_upvals(cl)
    for i in 0..<upvals.count {
        // visit its upvalues
        markobjectN(g, upvals[i]) // mark upvalue
    }
    return 1 + cast[l_mem](cl.nupvalues)
}

/*
 * Traverse a thread, marking the elements in the stack up to its top
 * and cleaning the rest of the stack in the final traversal. That
 * ensures that the entire stack have valid (non-dead) objects.
 * Threads have no barriers. In gen. mode, old threads must be visited
 * at every cycle, because they might point to young objects.  In inc.
 * mode, the thread can still be modified before the end of the cycle,
 * and therefore it must be visited again in the atomic phase. To ensure
 * these visits, threads must return to a gray list if they are not new
 * (which can only happen in generational mode) or if the traverse is in
 * the propagate phase (which can only happen in incremental mode).
 */

/**
 * Traverses thread th: marks its stack up to its top and its open upvalues. In the atomic phase, also shrinks its
 * stack (not in an emergency) and sets the rest of the stack nil.
 *
 * @return The work done, in slots; raises only what the stack's shrinking raises, which can't fail.
 */
traversethread :: fn(g : ptr[mut global_State], th : ptr[mut lua_State]) -> Result[l_mem, Thrown] {
    if isold(obj2gco(th)) || g.gcstate == GCSpropagate {
        linkgclist_(obj2gco(th), &th.gclist, &g.grayagain) // insert into 'grayagain' list
    }
    if th.stack.count == 0 {
        return .Ok(0) // stack not completely built yet
    }
    lua_assert(g.gcstate == GCSatomic || th.openupval is_none || isintwups(th))
    for o in 0..<th.top.p {
        // mark live elements in the stack
        markvalue(g, s2v(th, o))
    }
    next := th.openupval
    loop {
        uv := next or_break
        markobject(g, uv) // open upvalues cannot be collected
        next = uv.u.open.next
    }
    if g.gcstate == GCSatomic {
        // final traversal?
        if g.gcemergency == 0 {
            luaD_shrinkstack(th)? // do not change stack in emergency cycle
        }
        // up to stack_last + EXTRA_STACK, the whole allocation
        for o in th.top.p..<cast[StkId](th.stack.count) {
            setnilvalue2s(th, o) // clear dead stack slice
        }
        // 'remarkupvals' may have removed thread from 'twups' list
        if !isintwups(th) && th.openupval is_some {
            th.twups = g.twups // link it back to the list
            g.twups = cast[ptr[mut lua_State]](onheap(th))
        }
    }
    return .Ok(1 + cast[l_mem](th.top.p))
}

/*
 * traverse one gray object, turning it to black. Return an estimate
 * of the number of slots traversed.
 */

/**
 * Takes the first object off the gray list, which mustn't be empty, makes it black and traverses it.
 *
 * @return The work done, in slots; raises only what traversethread raises.
 */
propagatemark :: fn(g : ptr[mut global_State]) -> Result[l_mem, Thrown] {
    o := bit_cast[ptr[mut GCObject]](g.gray)
    nw2black(o)
    g.gray = getgclist(o)^ // remove from 'gray' list
    match o.tt {
        case LUA_VTABLE => return .Ok(traversetable(g, gco2t(o)))
        case LUA_VUSERDATA => return .Ok(traverseudata(g, gco2u(o)))
        case LUA_VLCL => return .Ok(traverseLclosure(g, gco2lcl(o)))
        case LUA_VCCL => return .Ok(traverseCclosure(g, gco2ccl(o)))
        case LUA_VPROTO => return .Ok(traverseproto(g, gco2p(o)))
        case LUA_VTHREAD => return traversethread(g, gco2th(o))
        case _ => {
            lua_assert(false)
            return .Ok(0)
        }
    }
}

/** Traverses gray objects until the gray list is empty. */
propagateall :: fn(g : ptr[mut global_State]) -> Result[void, Thrown] {
    loop {
        _ = propagatemark(g)?
    }
    while g.gray is_some
    return .Ok
}

/*
 * Traverse all ephemeron tables propagating marks from keys to values.
 * Repeat until it converges, that is, nothing new is marked. 'dir'
 * inverts the direction of the traversals, trying to speed up
 * convergence on chains in the same table.
 */

/** Traverses the ephemeron tables, and what they mark, until a pass marks nothing. */
convergeephemerons :: fn(g : ptr[mut global_State]) -> Result[void, Thrown] {
    changed := false
    dir := false
    loop #at_least_once {
        next := g.ephemeron // get ephemeron list
        g.ephemeron = null // tables may return to this list when traversed
        changed = false
        loop {
            w := next or_break // for each ephemeron table
            h := gco2t(w)
            next = h.gclist // list is rebuilt during loop
            nw2black(w) // out of the list (for now)
            if traverseephemeron(g, h, dir) {
                // marked some value?
                propagateall(g)? // propagate changes
                changed = true // will have to revisit all ephemeron tables
            }
        }
        dir = !dir // invert direction next time
    }
    while changed // repeat until no more changes
    return .Ok
}

/* }====================================================== */

/*
 * {======================================================
 * Sweep Functions
 * =======================================================
 */

/*
 * clear entries with unmarked keys from all weaktables in list 'l'
 */

/** Empties the entries of unmarked keys of every table in gray list l. */
clearbykeys :: fn(g : ptr[mut global_State], l : ptr[mut GCObject]?) {
    next := l
    loop {
        o := next or_break
        h := gco2t(o)
        for i in 0..<h.node.count {
            n := &h.node[i]
            if iscleared(g, gckeyN(n)) {
                // unmarked key?
                setempty(gval(n)) // remove entry
            }
            if isempty(gval(n)) {
                // is entry empty?
                clearkey(n) // clear its key
            }
        }
        next = h.gclist
    }
}

/*
 * clear entries with unmarked values from all weaktables in list 'l' up
 * to element 'f'
 */

/** Empties the entries of unmarked values of every table in gray list l before f (null: the whole list). */
clearbyvalues :: fn(g : ptr[mut global_State], l : ptr[mut GCObject]?, f : ptr[mut GCObject]?) {
    next := l
    loop {
        h := gco2t(bit_cast[ptr[mut GCObject]](next))
        asize := h.asize
        for i in 0..<asize {
            o := gcvalarr(h, i)
            if iscleared(g, o) {
                // value was collected?
                getArrTag(h, i)^ = LUA_VEMPTY // remove entry
            }
        }
        for i in 0..<h.node.count {
            n := &h.node[i]
            if iscleared(g, gcvalueN(gval(n))) {
                // unmarked value?
                setempty(gval(n)) // remove entry
            }
            if isempty(gval(n)) {
                // is entry empty?
                clearkey(n) // clear its key
            }
        }
        next = h.gclist
    }
    while next != f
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
 * sweep at most 'countin' elements from a list of GCObjects erasing dead
 * objects, where a dead object is one marked with the old (non current)
 * white; change all non-dead objects back to white (and new), preparing
 * for next collection cycle. Return where to continue the traversal or
 * NULL if list is finished.
 */

/**
 * Sweeps at most countin objects of the list from link p on: frees the dead ones (of the other white), and makes the
 * others g's current white and G_NEW.
 *
 * @return The link to continue from, or null when the list is done.
 */
sweeplist :: fn(L : ptr[mut lua_State], p : GCObjectLink, countin : l_mem) -> GCObjectLink? {
    g := G(L)
    ow := otherwhite(g)
    white := cast[i32](luaC_white(g)) // current white
    link := p
    count := countin
    loop {
        curr := link^ or_break
        if count <= 0 {
            break
        }
        count -= 1
        marked := curr.marked
        if isdeadm(ow, marked) {
            // is 'curr' dead?
            link^ = curr.next // remove 'curr' from list
            freeobj(L, curr) // erase 'curr'
        }
        else {
            // change mark to 'white' and age to 'new'
            curr.marked = cast[lu_byte]((cast[i32](marked) & ~maskgcbits) | white | G_NEW)
            link = &curr.next // go to next element
        }
    }
    return if link^ is_none { null } else { link }
}

/*
 * sweep a list until a live object (or end of list)
 */

/** Sweeps the list from link p on until a live object: the link to it, or null when the list ended first. */
sweeptolive :: fn(L : ptr[mut lua_State], p : GCObjectLink) -> GCObjectLink? {
    old := p
    link : GCObjectLink? = p
    loop #at_least_once {
        link = sweeplist(L, bit_cast[GCObjectLink](link), 1)
    }
    while link == old
    return link
}

/* }====================================================== */

/*
 * {======================================================
 * Finalization
 * =======================================================
 */

/*
 * If possible, shrink string table.
 */

/**
 * Halves the string table when under a quarter of it is used, unless this is an emergency collection.
 *
 * @return Raises only what the table's reallocation raises (an emergency collection, which can't run here).
 */
checkSizes :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    if g.gcemergency == 0 {
        if g.strt.nuse < g.strt.size / 4 {
            // string table too big?
            luaS_resize(L, g.strt.size / 2)?
        }
    }
    return .Ok
}

/*
 * Get the next udata to be finalized from the 'tobefnz' list, and
 * link it back into the 'allgc' list.
 */

/** The first object of tobefnz, which mustn't be empty, moved back to allgc and no longer marked for finalizing. */
udata2finalize :: fn(g : ptr[mut global_State]) -> ptr[mut GCObject] {
    o := bit_cast[ptr[mut GCObject]](g.tobefnz) // get first element
    lua_assert(tofinalize(o))
    g.tobefnz = o.next // remove it from 'tobefnz' list
    o.next = g.allgc // return it to 'allgc' list
    g.allgc = o
    resetbit(&o.marked, FINALIZEDBIT) // object is "normal" again
    if issweepphase(g) {
        makewhite(g, o) // "sweep" object
    }
    else if getage(o) == G_OLD1 {
        g.firstold1 = o // it is the first OLD1 object in the list
    }
    return o
}

/** Calls the finalizer below L's top with the object on the top, wanting no results (a Pfunc for GCTM). */
// Upstream: a Pfunc; its type is that function type's
dothecall :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    luaD_callnoyield(L, L.top.p - 2, 0)?
    return .Ok
}

/**
 * Runs the finalizer (__gc) of the first object in tobefnz, which mustn't be empty, after moving the object back to
 * allgc. The call is protected, with collector steps and hooks stopped; its error becomes a warning, "error in __gc
 * (...)". Never in an emergency collection.
 *
 * @return Raises nothing (luaD_pcall catches what the finalizer raises).
 */
GCTM :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    lua_assert(g.gcemergency == 0)
    v : TValue
    setgcovalue(L, &v, udata2finalize(g))
    tm := luaT_gettmbyobj(L, &v, .TM_GC)
    if !notm(tm) {
        // is there a finalizer?
        oldah := L.allowhook
        oldgcstp := g.gcstp
        g.gcstp |= GCSTPGC // avoid GC steps
        L.allowhook = 0 // stop debug hooks during GC metamethod
        setobj2s(L, L.top.p, tm) // push finalizer...
        L.top.p += 1
        setobj2s(L, L.top.p, &v) // ... and its argument
        L.top.p += 1
        ci := bit_cast[ptr[mut CallInfo]](L.ci)
        ci.callstatus |= CIST_FIN // will run a finalizer
        status := luaD_pcall(L, dothecall, null, cast[int](savestack(L, L.top.p - 2)), 0)?
        bit_cast[ptr[mut CallInfo]](L.ci).callstatus &= ~CIST_FIN // not running a finalizer anymore
        L.allowhook = oldah // restore hooks
        g.gcstp = oldgcstp // restore state
        if intrinsics.unlikely(status != LUA_OK) {
            // error while running __gc?
            luaE_warnerror(L, "__gc")
            L.top.p -= 1 // pops error object
        }
    }
    return .Ok
}

/*
 * call all pending finalizers
 */

/** Runs every finalizer in tobefnz (GCTM), including those of objects finalizers add. */
callallpendingfinalizers :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    loop {
        GCTM(L)?
    }
    while g.tobefnz is_some
    return .Ok
}

/*
 * find last 'next' field in list 'p' list (to add elements in its end)
 */

/** The null link at the end of the list from link p: where to append to it. */
findlast :: fn(p : GCObjectLink) -> GCObjectLink {
    link := p
    loop {
        o := link^ or_break
        link = &o.next
    }
    return link
}

/*
 * Move all unreachable objects (or 'all' objects) that need
 * finalization from list 'finobj' to list 'tobefnz' (to be finalized).
 * (Note that objects after 'finobjold1' cannot be white, so they
 * don't need to be traversed. In incremental mode, 'finobjold1' is NULL,
 * so the whole list is traversed.)
 */

/** Moves finobj's white objects (every one, for all) before finobjold1 to the end of tobefnz, in order. */
separatetobefnz :: fn(g : ptr[mut global_State], all : bool) {
    p : GCObjectLink = &g.finobj
    lastnext := findlast(&g.tobefnz)
    loop {
        // traverse all finalizable objects
        curr := bit_cast[ptr[mut GCObject]](p^)
        lua_assert(tofinalize(curr))
        if !(iswhite(curr) || all) {
            // not being collected?
            p = &curr.next // don't bother with it
        }
        else {
            if g.finobjsur == curr {
                // removing 'finobjsur'?
                g.finobjsur = curr.next // correct it
            }
            p^ = curr.next // remove 'curr' from 'finobj' list
            curr.next = lastnext^ // link at the end of 'tobefnz' list
            lastnext^ = curr
            lastnext = &curr.next
        }
    }
    while p^ != g.finobjold1
}

/*
 * If pointer 'p' points to 'o', move it to the next element.
 */

/** Moves list pointer p on to o's next if it's o. */
checkpointer :: fn(p : GCObjectLink, o : ptr[mut GCObject]) {
    if p^ == o {
        p^ = o.next
    }
}

/*
 * Correct pointers to objects inside 'allgc' list when
 * object 'o' is being removed from the list.
 */

/** Moves the generational pointers into allgc that point to o, leaving the list, on past it. */
correctpointers :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]) {
    checkpointer(&g.survival, o)
    checkpointer(&g.old1, o)
    checkpointer(&g.reallyold, o)
    checkpointer(&g.firstold1, o)
}

/*
 * if object 'o' has a finalizer, remove it from 'allgc' list (must
 * search the list to find it) and link it in 'finobj' list.
 */

/**
 * Marks o, whose metatable is now mt, for finalizing if mt has a __gc, o isn't marked already, and the state isn't
 * closing: o moves from allgc, where it must be, to finobj.
 */
luaC_checkfinalizer :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject], mt : ptr[mut Table]) {
    g := G(L)
    if tofinalize(o) || gfasttm(g, mt, .TM_GC) is_none || (g.gcstp & GCSTPCLS) != 0 {
        /*
         * obj. is already marked... or has no finalizer... or closing state?
         */
        return void // nothing to be done
    }
    // move 'o' to 'finobj' list
    if issweepphase(g) {
        makewhite(g, o) // "sweep" object 'o'
        if g.sweepgc == &o.next {
            // should not remove 'sweepgc' object
            g.sweepgc = sweeptolive(L, bit_cast[GCObjectLink](g.sweepgc)) // change 'sweepgc'
        }
    }
    else {
        correctpointers(g, o)
    }
    // search for pointer pointing to 'o'
    p : GCObjectLink = &g.allgc
    loop {
        current := p^ or_else abort_state("luaC_checkfinalizer: the object isn't in allgc")
        p = &current.next
    }
    while p^ != o
    p^ = o.next // remove 'o' from 'allgc' list
    o.next = g.finobj // link it in 'finobj' list
    g.finobj = cast[ptr[mut GCObject]](gcheap(o))
    l_setbit(&o.marked, FINALIZEDBIT) // mark it as such
}

/* }====================================================== */

/*
 * {======================================================
 * Generational Collector
 * =======================================================
 */

/*
 * Fields 'GCmarked' and 'GCmajorminor' are used to control the pace and
 * the mode of the collector. They play several roles, depending on the
 * mode of the collector:
 * * KGC_INC:
 *     GCmarked: number of marked bytes during a cycle.
 *     GCmajorminor: not used.
 * * KGC_GENMINOR
 *     GCmarked: number of bytes that became old since last major collection.
 *     GCmajorminor: number of bytes marked in last major collection.
 * * KGC_GENMAJOR
 *     GCmarked: number of bytes that became old since last major collection.
 *     GCmajorminor: number of bytes marked in last major collection.
 */

/*
 * Set the "time" to wait before starting a new incremental cycle;
 * cycle will start when number of bytes in use hits the threshold of
 * approximately (marked * pause / 100).
 */

/** Sets the debt so the next cycle starts when the bytes in use reach GCmarked times the pause parameter. */
setpause :: fn(g : ptr[mut global_State]) {
    threshold := applygcparam(g, LUA_GCPPAUSE, g.GCmarked)
    debt := threshold - gettotalbytes(g)
    if debt < 0 {
        debt = 0
    }
    luaE_setdebt(g, debt)
}

/*
 * Sweep a list of objects to enter generational mode.  Deletes dead
 * objects and turns the non dead to old. All non-dead threads---which
 * are now old---must be in a gray list. Everything else is not in a
 * gray list. Open upvalues are also kept gray.
 */

/**
 * Frees the list's white objects from link p on, and makes the others G_OLD: threads gray in grayagain, open upvalues
 * gray, the rest black.
 */
sweep2old :: fn(L : ptr[mut lua_State], p : GCObjectLink) {
    g := G(L)
    link := p
    loop {
        curr := link^ or_break
        if iswhite(curr) {
            // is 'curr' dead?
            lua_assert(isdead(g, curr))
            link^ = curr.next // remove 'curr' from list
            freeobj(L, curr) // erase 'curr'
        }
        else {
            // all surviving objects become old
            setage(curr, G_OLD)
            if curr.tt == LUA_VTHREAD {
                // threads must be watched
                th := gco2th(curr)
                linkgclist_(curr, &th.gclist, &g.grayagain) // insert into 'grayagain' list
            }
            else if curr.tt == LUA_VUPVAL && upisopen(gco2upv(curr)) {
                set2gray(curr) // open upvalues are always gray
            }
            else {
                // everything else is black
                nw2black(curr)
            }
            link = &curr.next // go to next element
        }
    }
}

/** sweepgen's next age for each age (G_NEW to G_TOUCHED2). */
// Upstream: sweepgen's static nextage
sweepgen_nextage :: lu_byte.[
    G_SURVIVAL, // from G_NEW
    G_OLD1, // from G_SURVIVAL
    G_OLD1, // from G_OLD0
    G_OLD, // from G_OLD1
    G_OLD, // from G_OLD (do not change)
    G_TOUCHED1, // from G_TOUCHED1 (do not change)
    G_TOUCHED2 // from G_TOUCHED2 (do not change)
]

/*
 * Sweep for generational mode. Delete dead objects. (Because the
 * collection is not incremental, there are no "new white" objects
 * during the sweep. So, any white object must be dead.) For
 * non-dead objects, advance their ages and clear the color of
 * new objects. (Old objects keep their colors.)
 * The ages of G_TOUCHED1 and G_TOUCHED2 objects cannot be advanced
 * here, because these old-generation objects are usually not swept
 * here.  They will all be advanced in 'correctgraylist'. That function
 * will also remove objects turned white here from any gray list.
 */

/**
 * Sweeps the list from link p up to limit (null: its end) in generational mode: frees white objects, makes G_NEW ones
 * G_SURVIVAL and white, and advances the others' ages.
 *
 * @param pfirstold1 Set to the first object that became G_OLD1, if it's null.
 * @param paddedold Increased by the bytes of the objects that became G_OLD1.
 * @return The link to limit.
 */
sweepgen :: fn(
    L : ptr[mut lua_State],
    g : ptr[mut global_State],
    p : GCObjectLink,
    limit : ptr[mut GCObject]?,
    pfirstold1 : GCObjectLink,
    paddedold : ptr[mut l_mem]
) -> GCObjectLink {
    addedold : l_mem = 0
    white := cast[i32](luaC_white(g))
    link := p
    loop {
        curr := bit_cast[ptr[mut GCObject]](link^)
        if iswhite(curr) {
            // is 'curr' dead?
            lua_assert(!isold(curr) && isdead(g, curr))
            link^ = curr.next // remove 'curr' from list
            freeobj(L, curr) // erase 'curr'
        }
        else {
            // correct mark and age
            age := getage(curr)
            if age == G_NEW {
                // new objects go back to white
                marked := cast[i32](curr.marked) & ~maskgcbits // erase GC bits
                curr.marked = cast[lu_byte](marked | G_SURVIVAL | white)
            }
            else {
                // all other objects will be old, and so keep their color
                lua_assert(age != G_OLD1) // advanced in 'markold'
                if cast[usize](age) >= sweepgen_nextage.count {
                    abort_state("sweepgen: an object's age past G_TOUCHED2") // Bounds: ages go to G_TOUCHED2
                }
                setage(curr, cast[i32](sweepgen_nextage[age]))
                if getage(curr) == G_OLD1 {
                    addedold += objsize(curr) // bytes becoming old
                    if pfirstold1^ is_none {
                        pfirstold1^ = curr // first OLD1 object in the list
                    }
                }
            }
            link = &curr.next // go to next element
        }
    }
    while link^ != limit
    paddedold^ += addedold
    return link
}

/*
 * Correct a list of gray objects. Return a pointer to the last element
 * left on the list, so that we can link another list to the end of
 * this one.
 * Because this correction is done after sweeping, young objects might
 * be turned white and still be in the list. They are only removed.
 * 'TOUCHED1' objects are advanced to 'TOUCHED2' and remain on the list;
 * Non-white threads also remain on the list. 'TOUCHED2' objects and
 * anything else become regular old, are marked black, and are removed
 * from the list.
 */

/** Corrects the gray list from link p on after a generational sweep; the null link at its end. */
correctgraylist :: fn(p : GCObjectLink) -> GCObjectLink {
    link := p
    loop {
        curr := link^ or_break
        next := getgclist(curr)
        remain := false
        if iswhite(curr) {
            remain = false // Upstream: goto remove; remove all white objects
        }
        else if getage(curr) == G_TOUCHED1 {
            // touched in this cycle?
            lua_assert(isgray(curr))
            nw2black(curr) // make it black, for next barrier
            setage(curr, G_TOUCHED2)
            remain = true // Upstream: goto remain; keep it in the list and go to next element
        }
        else if curr.tt == LUA_VTHREAD {
            lua_assert(isgray(curr))
            remain = true // Upstream: goto remain; keep non-white threads on the list
        }
        else {
            // everything else is removed
            lua_assert(isold(curr)) // young objects should be white here
            if getage(curr) == G_TOUCHED2 {
                // advance from TOUCHED2...
                setage(curr, G_OLD) // ... to OLD
            }
            nw2black(curr) // make object black (to be removed)
            remain = false // Upstream: goto remove
        }
        if remain {
            link = next // remain:
        }
        else {
            link^ = next^ // remove:
        }
    }
    return link
}

/*
 * Correct all gray lists, coalescing them into 'grayagain'.
 */

/** Corrects every gray list (correctgraylist), joining them all into grayagain. */
correctgraylists :: fn(g : ptr[mut global_State]) {
    list := correctgraylist(&g.grayagain)
    list^ = g.weak
    g.weak = null
    list = correctgraylist(list)
    list^ = g.allweak
    g.allweak = null
    list = correctgraylist(list)
    list^ = g.ephemeron
    g.ephemeron = null
    _ = correctgraylist(list)
}

/*
 * Mark black 'OLD1' objects when starting a new young collection.
 * Gray objects are already in some gray list, and so will be visited in
 * the atomic step.
 */

/** Makes the G_OLD1 objects from from up to to (null: the list's end) G_OLD, marking the black ones again. */
markold :: fn(g : ptr[mut global_State], from : ptr[mut GCObject]?, to : ptr[mut GCObject]?) {
    next := from
    loop {
        p := bit_cast[ptr[mut GCObject]](next)
        if getage(p) == G_OLD1 {
            lua_assert(!iswhite(p))
            setage(p, G_OLD) // now they are old
            if isblack(p) {
                reallymarkobject(g, p)
            }
        }
        next = p.next
    }
    while next != to
}

/*
 * Finish a young-generation collection.
 */

/**
 * Ends a young collection: corrects the gray lists, shrinks the string table, and runs the pending finalizers (not in
 * an emergency, nor without the stack for them).
 *
 * @return Raises what a finalizer's run raises (GCTM).
 */
finishgencycle :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    correctgraylists(g)
    checkSizes(L, g)?
    g.gcstate = GCSpropagate // skip restart
    if g.tobefnz is_some && g.gcemergency == 0 && luaD_checkminstack(L)? != 0 {
        callallpendingfinalizers(L)?
    }
    return .Ok
}

/*
 * Shifts from a minor collection to major collections. It starts in
 * the "sweep all" state to clear all objects, which are mostly black
 * in generational mode.
 */

/** Leaves minor collections for kind (KGC_INC or KGC_GENMAJOR), sweeping everything as an incremental cycle. */
minor2inc :: fn(L : ptr[mut lua_State], g : ptr[mut global_State], kind : lu_byte) {
    g.GCmajorminor = g.GCmarked // number of live bytes
    g.gckind = kind
    g.reallyold = null
    g.old1 = null
    g.survival = null
    g.finobjrold = null
    g.finobjold1 = null
    g.finobjsur = null
    entersweep(L) // continue as an incremental cycle
    // set a debt equal to the step size
    luaE_setdebt(g, applygcparam(g, LUA_GCPSTEPSIZE, 100))
}

/*
 * Decide whether to shift to major mode. It shifts if the accumulated
 * number of added old bytes (counted in 'GCmarked') is larger than
 * 'minormajor'% of the number of lived bytes after the last major
 * collection. (This number is kept in 'GCmajorminor'.)
 */

/** Whether minor collections should give way to major ones; never when the minormajor parameter is 0. */
checkminormajor :: fn(g : ptr[mut global_State]) -> bool {
    limit := applygcparam(g, LUA_GCPMINORMAJOR, g.GCmajorminor)
    if limit == 0 {
        return false // special case: 'minormajor' 0 stops major collections
    }
    return g.GCmarked >= limit
}

/*
 * Does a young collection. First, mark 'OLD1' objects. Then does the
 * atomic step. Then, check whether to continue in minor mode. If so,
 * sweep all lists and advance pointers. Finally, finish the collection.
 */

/**
 * Does a young (minor) collection, then either stays in minor mode, or shifts to major collections.
 *
 * @return Raises what a finalizer's run raises.
 */
youngcollection :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    addedold1 : l_mem = 0
    marked := g.GCmarked // preserve 'g->GCmarked'
    lua_assert(g.gcstate == GCSpropagate)
    if g.firstold1 is_some {
        // are there regular OLD1 objects?
        markold(g, g.firstold1, g.reallyold) // mark them
        g.firstold1 = null // no more OLD1 objects (for now)
    }
    markold(g, g.finobj, g.finobjrold)
    markold(g, g.tobefnz, null)

    atomic(L)? // will lose 'g->marked'

    // sweep nursery and get a pointer to its last live element
    g.gcstate = GCSswpallgc
    psurvival := sweepgen(L, g, &g.allgc, g.survival, &g.firstold1, &addedold1)
    // sweep 'survival'
    _ = sweepgen(L, g, psurvival, g.old1, &g.firstold1, &addedold1)
    g.reallyold = g.old1
    g.old1 = psurvival^ // 'survival' survivals are old now
    g.survival = g.allgc // all news are survivals

    // repeat for 'finobj' lists
    dummy : ptr[mut GCObject]? = null // no 'firstold1' optimization for 'finobj' lists
    psurvival = sweepgen(L, g, &g.finobj, g.finobjsur, &dummy, &addedold1)
    // sweep 'survival'
    _ = sweepgen(L, g, psurvival, g.finobjold1, &dummy, &addedold1)
    g.finobjrold = g.finobjold1
    g.finobjold1 = psurvival^ // 'survival' survivals are old now
    g.finobjsur = g.finobj // all news are survivals

    _ = sweepgen(L, g, &g.tobefnz, null, &dummy, &addedold1)

    // keep total number of added old1 bytes
    g.GCmarked = marked + addedold1

    // decide whether to shift to major mode
    if checkminormajor(g) {
        minor2inc(L, g, KGC_GENMAJOR) // go to major mode
        g.GCmarked = 0 // avoid pause in first major cycle (see 'setpause')
    }
    else {
        finishgencycle(L, g)? // still in minor mode; finish it
    }
    return .Ok
}

/*
 * Clears all gray lists, sweeps objects, and prepare sublists to enter
 * generational mode. The sweeps remove dead objects and turn all
 * surviving objects to old. Threads go back to 'grayagain'; everything
 * else is turned black (not in any gray list).
 */

/**
 * Enters minor collections after an atomic phase: frees the dead, makes everything alive old.
 *
 * @return Raises what a finalizer's run raises.
 */
atomic2gen :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    cleargraylists(g)
    // sweep all elements making them old
    g.gcstate = GCSswpallgc
    sweep2old(L, &g.allgc)
    // everything alive now is old
    g.reallyold = g.allgc
    g.old1 = g.allgc
    g.survival = g.allgc
    g.firstold1 = null // there are no OLD1 objects anywhere

    // repeat for 'finobj' lists
    sweep2old(L, &g.finobj)
    g.finobjrold = g.finobj
    g.finobjold1 = g.finobj
    g.finobjsur = g.finobj

    sweep2old(L, &g.tobefnz)

    g.gckind = KGC_GENMINOR
    g.GCmajorminor = g.GCmarked // "base" for number of bytes
    g.GCmarked = 0 // to count the number of added old1 bytes
    finishgencycle(L, g)?
    return .Ok
}

/*
 * Set debt for the next minor collection, which will happen when
 * total number of bytes grows 'genminormul'% in relation to
 * the base, GCmajorminor, which is the number of bytes being used
 * after the last major collection.
 */

/** Sets the debt for the next minor collection: the minormul parameter's share of GCmajorminor. */
setminordebt :: fn(g : ptr[mut global_State]) {
    luaE_setdebt(g, applygcparam(g, LUA_GCPMINORMUL, g.GCmajorminor))
}

/*
 * Enter generational mode. Must go until the end of an atomic cycle
 * to ensure that all objects are correctly marked and weak tables
 * are cleared. Then, turn all objects into old and finishes the
 * collection.
 */

/**
 * Enters generational mode through a whole cycle up to its atomic phase.
 *
 * @return Raises what a finalizer's run raises.
 */
entergen :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    luaC_runtilstate(L, GCSpause, 1)? // prepare to start a new cycle
    luaC_runtilstate(L, GCSpropagate, 1)? // start new cycle
    atomic(L)? // propagates all and then do the atomic stuff
    atomic2gen(L, g)?
    setminordebt(g) // set debt assuming next cycle will be minor
    return .Ok
}

/*
 * Change collector mode to 'newmode'.
 */

/**
 * Changes the collector's mode to newmode (KGC_INC or KGC_GENMINOR), finishing what the old mode needs first; nothing
 * when it's the mode already (major collections count as incremental).
 *
 * @return Raises what a finalizer's run raises.
 */
luaC_changemode :: fn(L : ptr[mut lua_State], newmode : i32) -> Result[void, Thrown] {
    g := G(L)
    if g.gckind == KGC_GENMAJOR {
        // doing major collections?
        g.gckind = KGC_INC // already incremental but in name
    }
    if newmode != cast[i32](g.gckind) {
        // does it need to change?
        if newmode == KGC_INC {
            // entering incremental mode?
            minor2inc(L, g, KGC_INC) // entering incremental mode
        }
        else {
            lua_assert(newmode == KGC_GENMINOR)
            entergen(L, g)?
        }
    }
    return .Ok
}

/*
 * Does a full collection in generational mode.
 */

/** A full collection in generational mode. Raises what a finalizer's run raises. */
fullgen :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    minor2inc(L, g, KGC_INC)
    entergen(L, g)?
    return .Ok
}

/*
 * After an atomic incremental step from a major collection,
 * check whether collector could return to minor collections.
 * It checks whether the number of bytes 'tobecollected'
 * is greater than 'majorminor'% of the number of bytes added
 * since the last collection ('addedbytes').
 */

/**
 * After a major collection's atomic phase, returns to minor collections when it will collect enough.
 *
 * @return Whether it returned to minor collections; raises what a finalizer's run raises.
 */
checkmajorminor :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[bool, Thrown] {
    if g.gckind == KGC_GENMAJOR {
        // generational mode?
        numbytes := gettotalbytes(g)
        addedbytes := numbytes - g.GCmajorminor
        // Upstream: 5.5.1 bug 1 (commit 0b29f40843), a negative addedbytes counts as no limit
        limit := if addedbytes < 0 { cast[l_mem](0) } else { applygcparam(g, LUA_GCPMAJORMINOR, addedbytes) }
        tobecollected := numbytes - g.GCmarked
        if tobecollected > limit {
            atomic2gen(L, g)? // return to generational mode
            setminordebt(g)
            return .Ok(true) // exit incremental collection
        }
    }
    g.GCmajorminor = g.GCmarked // prepare for next collection
    return .Ok(false) // stay doing incremental collections
}

/* }====================================================== */

/*
 * {======================================================
 * GC control
 * =======================================================
 */

/*
 * Enter first sweep phase.
 * The call to 'sweeptolive' makes the pointer point to an object
 * inside the list (instead of to the header), so that the real sweep do
 * not need to skip objects created between "now" and the start of the
 * real sweep.
 */

/** Enters the sweep of allgc, sweeping up to its first live object. */
entersweep :: fn(L : ptr[mut lua_State]) {
    g := G(L)
    g.gcstate = GCSswpallgc
    lua_assert(g.sweepgc is_none)
    g.sweepgc = sweeptolive(L, &g.allgc)
}

/*
 * Delete all objects in list 'p' until (but not including) object
 * 'limit'.
 */

/** Frees every object of list p, linked through next, up to limit (not freed), or to the list's end for null. */
deletelist :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject]?, limit : ptr[mut GCObject]?) {
    current := p
    loop {
        o := bit_cast[ptr[mut GCObject]](current)
        next := o.next
        freeobj(L, o)
        current = next
    }
    while current != limit
}

/*
 * Call all finalizers of the objects in the given Lua state, and
 * then free all objects, except for the main thread.
 */

/**
 * Runs every pending finalizer of L's state, every object with a __gc being finalized now, then frees all its objects
 * but the main thread: those in allgc and the fixed ones. After it no finalizer runs (gcstp is GCSTPCLS).
 *
 * @return Raises only what a finalizer's run would (a raise to the outermost protected call).
 */
luaC_freeallobjects :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    g.gcstp = GCSTPCLS // no extra finalizers after here
    luaC_changemode(L, KGC_INC)?
    separatetobefnz(g, true) // separate all objects with finalizers
    lua_assert(g.finobj is_none)
    callallpendingfinalizers(L)?
    deletelist(L, g.allgc, obj2gco(mainthread(g)))
    lua_assert(g.finobj is_none) // no new finalizers
    deletelist(L, g.fixedgc, null) // collect fixed objects
    lua_assert(g.strt.nuse == 0)
    return .Ok
}

/**
 * The atomic phase: marks what's left gray, the running thread, the registry and the metatables, converges the
 * ephemerons, separates the objects to finalize and marks them (resurrection), clears the weak tables and the API's
 * string cache, and flips the current white.
 *
 * @return Raises only what traversethread raises, which can't fail.
 */
atomic :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    grayagain := g.grayagain // save original list
    g.grayagain = null
    lua_assert(g.ephemeron is_none && g.weak is_none)
    lua_assert(!iswhite(obj2gco(mainthread(g))))
    g.gcstate = GCSatomic
    markobject(g, L) // mark running thread
    // registry and global metatables may be changed by API
    markvalue(g, &g.l_registry)
    markmt(g) // mark global metatables
    propagateall(g)? // empties 'gray' list
    // remark occasional upvalues of (maybe) dead threads
    remarkupvals(g)
    propagateall(g)? // propagate changes
    g.gray = grayagain
    propagateall(g)? // traverse 'grayagain' list
    convergeephemerons(g)?
    /*
     * at this point, all strongly accessible objects are marked.
     * Clear values from weak tables, before checking finalizers
     */
    clearbyvalues(g, g.weak, null)
    clearbyvalues(g, g.allweak, null)
    origweak := g.weak
    origall := g.allweak
    separatetobefnz(g, false) // separate objects to be finalized
    markbeingfnz(g) // mark objects that will be finalized
    propagateall(g)? // remark, to propagate 'resurrection'
    convergeephemerons(g)?
    /*
     * at this point, all resurrected objects are marked.
     * remove dead objects from weak tables
     */
    clearbykeys(g, g.ephemeron) // clear keys from all ephemeron
    clearbykeys(g, g.allweak) // clear keys from all 'allweak'
    // clear values from resurrected weak tables
    clearbyvalues(g, g.weak, origweak)
    clearbyvalues(g, g.allweak, origall)
    luaS_clearcache(g)
    g.currentwhite = cast[lu_byte](otherwhite(g)) // flip current white
    lua_assert(g.gray is_none)
    return .Ok
}

/*
 * Do a sweep step. The normal case (not fast) sweeps at most GCSWEEPMAX
 * elements. The fast case sweeps the whole list.
 */

/** Sweeps GCSWEEPMAX objects (fast: all) of the list being swept, or, at its end, enters nextstate and nextlist. */
sweepstep :: fn(
    L : ptr[mut lua_State],
    g : ptr[mut global_State],
    nextstate : lu_byte,
    nextlist #escaping : GCObjectLink?,
    fast : bool
) {
    if g.sweepgc is_some {
        g.sweepgc = sweeplist(L, bit_cast[GCObjectLink](g.sweepgc), if fast { MAX_LMEM } else { GCSWEEPMAX })
    }
    else {
        // enter next state
        g.gcstate = nextstate
        g.sweepgc = nextlist
    }
}

/*
 * Performs one incremental "step" in an incremental garbage collection.
 * For indivisible work, a step goes to the next state. When marking
 * (propagating), a step traverses one object. When sweeping, a step
 * sweeps GCSWEEPMAX objects, to avoid a big overhead for sweeping
 * objects one by one. (Sweeping is inexpensive, no matter the
 * object.) When 'fast' is true, 'singlestep' tries to finish a state
 * "as fast as possible". In particular, it skips the propagation
 * phase and leaves all objects to be traversed by the atomic phase:
 * That avoids traversing twice some objects, such as threads and
 * weak tables.
 */

step2pause :: -3 // finished collection; entered pause state
atomicstep :: -2 // atomic step
step2minor :: -1 // moved to minor collections

/**
 * One incremental step: the next state for indivisible work, one object traversed while propagating, GCSWEEPMAX
 * swept while sweeping, one finalizer run.
 *
 * @param fast Whether to finish states as fast as possible (no propagation; whole lists swept).
 * @return The work done, or step2pause, atomicstep or step2minor. Raises what a finalizer's run raises.
 */
singlestep :: fn(L : ptr[mut lua_State], fast : bool) -> Result[l_mem, Thrown] {
    g := G(L)
    stepresult : l_mem = 0
    lua_assert(g.gcstopem == 0) // collector is not reentrant
    g.gcstopem = 1 // no emergency collections while collecting
    // Upstream: a switch on g->gcstate's GCS constants; an if-chain here
    state := cast[i32](g.gcstate)
    if state == GCSpause {
        restartcollection(g)
        g.gcstate = GCSpropagate
        stepresult = 1
    }
    else if state == GCSpropagate {
        if fast || g.gray is_none {
            g.gcstate = GCSenteratomic // finish propagate phase
            stepresult = 1
        }
        else {
            stepresult = propagatemark(g)? // traverse one gray object
        }
    }
    else if state == GCSenteratomic {
        atomic(L)?
        if checkmajorminor(L, g)? {
            stepresult = step2minor
        }
        else {
            entersweep(L)
            stepresult = atomicstep
        }
    }
    else if state == GCSswpallgc {
        // sweep "regular" objects
        sweepstep(L, g, GCSswpfinobj, &g.finobj, fast)
        stepresult = GCSWEEPMAX
    }
    else if state == GCSswpfinobj {
        // sweep objects with finalizers
        sweepstep(L, g, GCSswptobefnz, &g.tobefnz, fast)
        stepresult = GCSWEEPMAX
    }
    else if state == GCSswptobefnz {
        // sweep objects to be finalized
        sweepstep(L, g, GCSswpend, null, fast)
        stepresult = GCSWEEPMAX
    }
    else if state == GCSswpend {
        // finish sweeps
        checkSizes(L, g)?
        g.gcstate = GCScallfin
        stepresult = GCSWEEPMAX
    }
    else if state == GCScallfin {
        // call finalizers
        if g.tobefnz is_some && g.gcemergency == 0 && luaD_checkminstack(L)? != 0 {
            g.gcstopem = 0 // ok collections during finalizers
            GCTM(L)? // call one finalizer
            stepresult = CWUFIN
        }
        else {
            /*
             * no more finalizers or emergency mode or not enough stack
             * to run finalizers
             */
            g.gcstate = GCSpause // finish collection
            stepresult = step2pause
        }
    }
    else {
        lua_assert(false)
        return .Ok(0)
    }
    g.gcstopem = 0
    return .Ok(stepresult)
}

/*
 * Advances the garbage collector until it reaches the given state.
 * (The option 'fast' is only for testing; in normal code, 'fast'
 * here is always true.)
 */

/**
 * Runs single steps until the collector, in incremental mode, reaches state (a GCS constant).
 *
 * @param fast Nonzero to finish each state as fast as possible; 0 (tests only) steps as luaC_step would.
 * @return Raises what a finalizer's run raises.
 */
luaC_runtilstate :: fn(L : ptr[mut lua_State], state : i32, fast : i32) -> Result[void, Thrown] {
    g := G(L)
    lua_assert(g.gckind == KGC_INC)
    loop {
        _ = singlestep(L, fast != 0)?
    }
    while state != cast[i32](g.gcstate)
    return .Ok
}

/*
 * Performs a basic incremental step. The step size is
 * converted from bytes to "units of work"; then the function loops
 * running single steps until adding that many units of work or
 * finishing a cycle (pause state). Finally, it sets the debt that
 * controls when next step will be performed.
 */

/** An incremental step of the stepsize parameter's work, then the debt for the next. Raises what GCTM raises. */
incstep :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    stepsize := applygcparam(g, LUA_GCPSTEPSIZE, 100)
    work2do := applygcparam(g, LUA_GCPSTEPMUL, stepsize / cast[l_mem](size_of(rawptr)))
    fast := work2do == 0 // special case: do a full collection
    loop #at_least_once {
        // repeat until enough work
        stres := singlestep(L, fast)? // perform one single step
        if stres == step2minor {
            // returned to minor collections?
            return .Ok // nothing else to be done here
        }
        else if stres == step2pause || (stres == atomicstep && !fast) {
            break // end of cycle or atomic
        }
        else {
            work2do -= stres
        }
    }
    while fast || work2do > 0
    if g.gcstate == GCSpause {
        setpause(g) // pause until next cycle
    }
    else {
        luaE_setdebt(g, stepsize)
    }
    return .Ok
}

/**
 * Upstream's luai_tracegc, for internal debugging: under the test build (LUA_TESTS) ltests' luai_tracegctest, which
 * calls the function the registry's "tracegc" holds; nothing otherwise.
 *
 * @param first 1 before a step, 0 after it.
 * @return Raises what the traced function raises.
 */
luai_tracegc :: fn(L : ptr[mut lua_State], first : i32) -> Result[void, Thrown] {
    if LUA_TESTS {
        return luai_tracegctest(L, first)
    }
    return .Ok
}

/*
 * Performs a basic GC step if collector is running. (If collector was
 * stopped by the user, set a reasonable debt to avoid it being called
 * at every single check.)
 */

/**
 * A step of the collector, in its mode, if it's running; stopped by the user, sets a debt of 20000 bytes. Never in an
 * emergency collection.
 *
 * @return Raises nothing (a finalizer's error is a warning) but, in the test build, what luai_tracegc's traced
 *     function raises.
 */
luaC_step :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    lua_assert(g.gcemergency == 0)
    if !gcrunning(g) {
        // not running?
        if (g.gcstp & GCSTPUSR) != 0 {
            // stopped by the user?
            luaE_setdebt(g, 20000)
        }
    }
    else {
        luai_tracegc(L, 1)? // for internal debugging
        if g.gckind == KGC_INC || g.gckind == KGC_GENMAJOR {
            incstep(L, g)?
        }
        else if g.gckind == KGC_GENMINOR {
            youngcollection(L, g)?
            setminordebt(g)
        }
        luai_tracegc(L, 0)? // for internal debugging
    }
    return .Ok
}

/*
 * Perform a full collection in incremental mode.
 * Before running the collection, check 'keepinvariant'; if it is true,
 * there may be some objects marked as black, so the collector has
 * to sweep all objects to turn them back to white (as white has not
 * changed, nothing will be collected).
 */

/** A full collection in incremental mode, then the pause. Raises what a finalizer's run raises. */
fullinc :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    if keepinvariant(g) {
        // black objects?
        entersweep(L) // sweep everything to turn them back to white
    }
    // finish any pending sweep phase to start a new cycle
    luaC_runtilstate(L, GCSpause, 1)?
    luaC_runtilstate(L, GCScallfin, 1)? // run up to finalizers
    luaC_runtilstate(L, GCSpause, 1)? // finish collection
    setpause(g)
    return .Ok
}

/*
 * Performs a full GC cycle; if 'isemergency', set a flag to avoid
 * some operations which could change the interpreter state in some
 * unexpected ways (running finalizers and shrinking some structures).
 */

/**
 * Runs a full collection in the collector's mode; an emergency one (isemergency 1) runs no finalizers and shrinks
 * nothing, so it raises nothing. With a budget, it's charged first a step for each LUAI_BUDGETBYTES bytes the
 * collector counts (luai_budgetbytes, which never raises: the next instruction or library check raises once the budget
 * is spent): a full collection's time grows with the memory it goes over, 0.7 ns a byte measured (-O2, lua_assert
 * off, x86-64: 76 MB of small tables in 53 ms), and an allocation that fails under the memory cap runs one each time.
 *
 * @return Raises what a finalizer's run raises.
 */
luaC_fullgc :: fn(L : ptr[mut lua_State], isemergency : i32) -> Result[void, Thrown] {
    g := G(L)
    if g.budget > 0 {
        luai_budgetbytes(g, cast[usize](gettotalbytes(g))) // Upstream: plan 9.5, an addition
    }
    lua_assert(g.gcemergency == 0)
    g.gcemergency = cast[lu_byte](isemergency) // set flag
    if g.gckind == KGC_GENMINOR {
        fullgen(L, g)?
    }
    else if g.gckind == KGC_INC {
        fullinc(L, g)?
    }
    else if g.gckind == KGC_GENMAJOR {
        g.gckind = KGC_INC
        fullinc(L, g)?
        g.gckind = KGC_GENMAJOR
    }
    g.gcemergency = 0
    return .Ok
}

/* }====================================================== */
