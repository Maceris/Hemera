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
 * lgc.h's macros, to port as functions or constants (README, Names):
 *
 * #define issweepphase(g) \
 * 	(GCSswpallgc <= (g)->gcstate && (g)->gcstate <= GCSswpend)
 * #define keepinvariant(g) ((g)->gcstate <= GCSatomic)
 * #define resetbits(x,m) ((x) &= cast_byte(~(m)))
 * #define setbits(x,m) ((x) |= (m))
 * #define testbits(x,m) ((x) & (m))
 * #define bitmask(b) (1<<(b))
 * #define bit2mask(b1,b2) (bitmask(b1) | bitmask(b2))
 * #define l_setbit(x,b) setbits(x, bitmask(b))
 * #define resetbit(x,b) resetbits(x, bitmask(b))
 * #define testbit(x,b) testbits(x, bitmask(b))
 * #define WHITEBITS bit2mask(WHITE0BIT, WHITE1BIT)
 * #define iswhite(x) testbits((x)->marked, WHITEBITS)
 * #define isblack(x) testbit((x)->marked, BLACKBIT)
 * #define isgray(x) / * neither white nor black * /  \
 * 	(!testbits((x)->marked, WHITEBITS | bitmask(BLACKBIT)))
 * #define tofinalize(x) testbit((x)->marked, FINALIZEDBIT)
 * #define otherwhite(g) ((g)->currentwhite ^ WHITEBITS)
 * #define isdeadm(ow,m) ((m) & (ow))
 * #define isdead(g,v) isdeadm(otherwhite(g), (v)->marked)
 * #define changewhite(x) ((x)->marked ^= WHITEBITS)
 * #define nw2black(x) \
 * 	check_exp(!iswhite(x), l_setbit((x)->marked, BLACKBIT))
 * #define luaC_white(g) cast_byte((g)->currentwhite & WHITEBITS)
 * #define getage(o) ((o)->marked & AGEBITS)
 * #define setage(o,a) ((o)->marked = cast_byte(((o)->marked & (~AGEBITS)) | a))
 * #define isold(o) (getage(o) > G_SURVIVAL)
 * #define LUAI_GCSTEPSIZE (200 * sizeof(Table))
 * #define setgcparam(g,p,v) (g->gcparams[LUA_GCP##p] = luaO_codeparam(v))
 * #define applygcparam(g,p,x) luaO_applyparam(g->gcparams[LUA_GCP##p], x)
 * #define gcrunning(g) ((g)->gcstp == 0)
 * #define condchangemem(L,pre,pos,emg) ((void)0)  (defined more than once, under #if)
 * #define luaC_condGC(L,pre,pos) \
 * 	{ if (G(L)->GCdebt <= 0) { pre; luaC_step(L); pos;}; \
 * 	  condchangemem(L,pre,pos,0); }
 * #define luaC_checkGC(L) luaC_condGC(L,(void)0,(void)0)
 * #define luaC_objbarrier(L,p,o) (  \
 * 	(isblack(p) && iswhite(o)) ? \
 * 	luaC_barrier_(L,obj2gco(p),obj2gco(o)) : cast_void(0))
 * #define luaC_barrier(L,p,v) (  \
 * 	iscollectable(v) ? luaC_objbarrier(L,p,gcvalue(v)) : cast_void(0))
 * #define luaC_objbarrierback(L,p,o) (  \
 * 	(isblack(p) && iswhite(o)) ? luaC_barrierback_(L,p) : cast_void(0))
 * #define luaC_barrierback(L,p,v) (  \
 * 	iscollectable(v) ? luaC_objbarrierback(L, p, gcvalue(v)) : cast_void(0))
 */

objsize :: fn(o : ptr[mut GCObject]) -> l_mem {
    not_ported("lgc.c's objsize isn't ported")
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

luaC_fix :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject]) {
    not_ported("lgc.c's luaC_fix isn't ported")
}

/*
 ** create a new collectable object (with given type, size, and offset)
 ** and link it to 'allgc' list.
 */
luaC_newobjdt :: fn(
    L : ptr[mut lua_State],
    tt : lu_byte,
    sz : usize,
    offset : usize
) -> Result[ptr[mut GCObject], Thrown] {
    not_ported("lgc.c's luaC_newobjdt isn't ported")
}

/*
 ** create a new collectable object with no offset.
 */
luaC_newobj :: fn(L : ptr[mut lua_State], tt : lu_byte, sz : usize) -> Result[ptr[mut GCObject], Thrown] {
    not_ported("lgc.c's luaC_newobj isn't ported")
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

freeupval :: fn(L : ptr[mut lua_State], uv : ptr[mut UpVal]) {
    not_ported("lgc.c's freeupval isn't ported")
}

freeobj :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject]) -> Result[void, Thrown] {
    not_ported("lgc.c's freeobj isn't ported")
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
luaC_checkfinalizer :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject], mt : ptr[mut Table]) -> Result[void, Thrown] {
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
luaC_changemode :: fn(L : ptr[mut lua_State], newmode : i32) -> Result[void, Thrown] {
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
deletelist :: fn(L : ptr[mut lua_State], p : ptr[mut GCObject], limit : ptr[mut GCObject]) -> Result[void, Thrown] {
    not_ported("lgc.c's deletelist isn't ported")
}

/*
 ** Call all finalizers of the objects in the given Lua state, and
 ** then free all objects, except for the main thread.
 */
luaC_freeallobjects :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lgc.c's luaC_freeallobjects isn't ported")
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
luaC_fullgc :: fn(L : ptr[mut lua_State], isemergency : i32) -> Result[void, Thrown] {
    not_ported("lgc.c's luaC_fullgc isn't ported")
}
