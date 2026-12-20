package lua

/*
 * ltable.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua tables (hash)
 */

/** Whether all of ltable.c is ported. */
LTABLE_PORTED :: false

Limbox_aux :: struct {
    dummy : ptr[mut Node]?,
    follows_pNode : Node,
}

Limbox :: struct #union {
    lastfree : ptr[mut Node]?,
    padding : u8[8],
}

Counters :: struct {
    total   : u32,
    na      : u32,
    deleted : i32,
    nums    : u32[32],
}

// ltable.h's constants
HOK        :: 0
HNOTFOUND  :: 1
HNOTATABLE :: 2
HFIRSTNODE :: 3

/*
 * ltable.h's macros, to port as functions or constants (README, Names):
 *
 * #define gnode(t,i) (&(t)->node[i])
 * #define gval(n) (&(n)->i_val)
 * #define gnext(n) ((n)->u.next)
 * #define invalidateTMcache(t) ((t)->flags &= cast_byte(~maskflags))
 * #define BITDUMMY (1 << 6)
 * #define NOTBITDUMMY cast_byte(~BITDUMMY)
 * #define isdummy(t) ((t)->flags & BITDUMMY)
 * #define setnodummy(t) ((t)->flags &= NOTBITDUMMY)
 * #define setdummy(t) ((t)->flags |= BITDUMMY)
 * #define allocsizenode(t) (isdummy(t) ? 0 : sizenode(t))
 * #define nodefromval(v) cast(Node *, (v))
 * #define luaH_fastgeti(t,k,res,tag) \
 *   { Table *h = t; lua_Unsigned u = l_castS2U(k) - 1u; \
 *     if ((u < h->asize)) { \
 *       tag = *getArrTag(h, u); \
 *       if (!tagisempty(tag)) { farr2val(h, u, tag, res); }} \
 *     else { tag = luaH_getint(h, (k), res); }}
 * #define luaH_fastseti(t,k,val,hres) \
 *   { Table *h = t; lua_Unsigned u = l_castS2U(k) - 1u; \
 *     if ((u < h->asize)) { \
 *       lu_byte *tag = getArrTag(h, u); \
 *       if (checknoTM(h->metatable, TM_NEWINDEX) || !tagisempty(*tag)) \
 *         { fval2arr(h, u, tag, val); hres = HOK; } \
 *       else hres = ~cast_int(u); } \
 *     else { hres = luaH_psetint(h, k, val); }}
 * #define getArrTag(t,k) (cast(lu_byte*, (t)->array) + sizeof(unsigned) + (k))
 * #define getArrVal(t,k) ((t)->array - 1 - (k))
 * #define lenhint(t) cast(unsigned*, (t)->array)
 * #define arr2obj(h,k,val) \
 *   ((val)->tt_ = *getArrTag(h,(k)), (val)->value_ = *getArrVal(h,(k)))
 * #define obj2arr(h,k,val) \
 *   (*getArrTag(h,(k)) = (val)->tt_, *getArrVal(h,(k)) = (val)->value_)
 * #define farr2val(h,k,tag,res) \
 *   ((res)->tt_ = tag, (res)->value_ = *getArrVal(h,(k)))
 * #define fval2arr(h,k,tag,val) \
 *   (*tag = (val)->tt_, *getArrVal(h,(k)) = (val)->value_)
 */

/*
 * Upstream's dummynode_, to port as a constant (README, Writing the Code):
 *
 * static const Node dummynode_ = {
 *   {{NULL}, LUA_VEMPTY,  / * value's value and type * /
 *    LUA_TDEADKEY, 0, {NULL}}  / * key type, next, and key value * /
 * };
 */

/*
 * Upstream's absentkey, to port as a constant (README, Writing the Code):
 *
 * static const TValue absentkey = {ABSTKEYCONSTANT};
 */

/*
 ** Hash for integers. To allow a good hash, use the remainder operator
 ** ('%'). If integer fits as a non-negative int, compute an int
 ** remainder, which is faster. Otherwise, use an unsigned-integer
 ** remainder, which uses all bits and ensures a non-negative result.
 */
hashint :: fn(t : ptr[Table], i : lua_Integer) -> ptr[mut Node] {
    not_ported("ltable.c's hashint isn't ported")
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
l_hashfloat :: fn(n : lua_Number) -> u32 {
    not_ported("ltable.c's l_hashfloat isn't ported")
}

/*
 ** returns the 'main' position of an element in a table (that is,
 ** the index of its hash value).
 */
mainpositionTV :: fn(t : ptr[Table], key : ptr[TValue]) -> ptr[mut Node] {
    not_ported("ltable.c's mainpositionTV isn't ported")
}

mainpositionfromnode :: fn(t : ptr[Table], nd : ptr[mut Node]) -> ptr[mut Node] {
    not_ported("ltable.c's mainpositionfromnode isn't ported")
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
equalkey :: fn(k1 : ptr[TValue], n2 : ptr[Node], deadok : i32) -> i32 {
    not_ported("ltable.c's equalkey isn't ported")
}

/*
 ** "Generic" get version. (Not that generic: not valid for integers,
 ** which may be in array part, nor for floats with integral values.)
 ** See explanation about 'deadok' in function 'equalkey'.
 */
getgeneric :: fn(t : ptr[mut Table], key : ptr[TValue], deadok : i32) -> ptr[TValue] {
    not_ported("ltable.c's getgeneric isn't ported")
}

/*
 ** Return the index 'k' (converted to an unsigned) if it is inside
 ** the range [1, limit].
 */
checkrange :: fn(k : lua_Integer, limit : u32) -> u32 {
    not_ported("ltable.c's checkrange isn't ported")
}

/*
 ** Check whether a key is in the array part of a table and return its
 ** index there, or zero.
 */
keyinarray :: fn(t : ptr[mut Table], key : ptr[TValue]) -> u32 {
    not_ported("ltable.c's keyinarray isn't ported")
}

/*
 ** returns the index of a 'key' for table traversals. First goes all
 ** elements in the array part, then elements in the hash part. The
 ** beginning of a traversal is signaled by 0.
 */
findindex :: fn(L : ptr[mut lua_State], t : ptr[mut Table], key : ptr[mut TValue], asize : u32) -> Result[u32, Thrown] {
    not_ported("ltable.c's findindex isn't ported")
}

luaH_next :: fn(L : ptr[mut lua_State], t : ptr[mut Table], key : StkId) -> Result[i32, Thrown] {
    not_ported("ltable.c's luaH_next isn't ported")
}

/* 'node' size in bytes */
sizehash :: fn(t : ptr[mut Table]) -> usize {
    not_ported("ltable.c's sizehash isn't ported")
}

freehash :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) {
    not_ported("ltable.c's freehash isn't ported")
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
computesizes :: fn(ct : ptr[mut Counters]) -> u32 {
    not_ported("ltable.c's computesizes isn't ported")
}

countint :: fn(key : lua_Integer, ct : ptr[mut Counters]) {
    not_ported("ltable.c's countint isn't ported")
}

arraykeyisempty :: fn(t : ptr[Table], key : u32) -> i32 {
    not_ported("ltable.c's arraykeyisempty isn't ported")
}

/*
 ** Count keys in array part of table 't'.
 */
numusearray :: fn(t : ptr[Table], ct : ptr[mut Counters]) {
    not_ported("ltable.c's numusearray isn't ported")
}

/*
 ** Count keys in hash part of table 't'. As this only happens during
 ** a rehash, all nodes have been used. A node can have a nil value only
 ** if it was deleted after being created.
 */
numusehash :: fn(t : ptr[Table], ct : ptr[mut Counters]) {
    not_ported("ltable.c's numusehash isn't ported")
}

/*
 ** Convert an "abstract size" (number of slots in an array) to
 ** "concrete size" (number of bytes in the array).
 */
concretesize :: fn(size : u32) -> usize {
    not_ported("ltable.c's concretesize isn't ported")
}

/*
 ** Resize the array part of a table. If new size is equal to the old,
 ** do nothing. Else, if new size is zero, free the old array. (It must
 ** be present, as the sizes are different.) Otherwise, allocate a new
 ** array, move the common elements to new proper position, and then
 ** frees the old array.
 ** We could reallocate the array, but we still would need to move the
 ** elements to their new position, so the copy implicit in realloc is a
 ** waste. Moreover, most allocators will move the array anyway when the
 ** new size is double the old one (the most common case).
 */
resizearray :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    oldasize : u32,
    newasize : u32
) -> Result[ptr[mut Value], Thrown] {
    not_ported("ltable.c's resizearray isn't ported")
}

/*
 ** Creates an array for the hash part of a table with the given
 ** size, or reuses the dummy node if size is zero.
 ** The computation for size overflow is in two steps: the first
 ** comparison ensures that the shift in the second one does not
 ** overflow.
 */
setnodevector :: fn(L : ptr[mut lua_State], t : ptr[mut Table], size : u32) -> Result[void, Thrown] {
    not_ported("ltable.c's setnodevector isn't ported")
}

/*
 ** (Re)insert all elements from the hash part of 'ot' into table 't'.
 */
reinserthash :: fn(L : ptr[mut lua_State], ot : ptr[mut Table], t : ptr[mut Table]) {
    not_ported("ltable.c's reinserthash isn't ported")
}

/*
 ** Exchange the hash part of 't1' and 't2'. (In 'flags', only the dummy
 ** bit must be exchanged:  The metamethod bits do not change during a
 ** resize, so the "real" table can keep their values.)
 */
exchangehashpart :: fn(t1 : ptr[mut Table], t2 : ptr[mut Table]) {
    not_ported("ltable.c's exchangehashpart isn't ported")
}

/*
 ** Re-insert into the new hash part of a table the elements from the
 ** vanishing slice of the array part.
 */
reinsertOldSlice :: fn(t : ptr[mut Table], oldasize : u32, newasize : u32) {
    not_ported("ltable.c's reinsertOldSlice isn't ported")
}

/*
 ** Clear new slice of the array.
 */
clearNewSlice :: fn(t : ptr[mut Table], oldasize : u32, newasize : u32) {
    not_ported("ltable.c's clearNewSlice isn't ported")
}

/*
 ** Resize table 't' for the new given sizes. Both allocations (for
 ** the hash part and for the array part) can fail, which creates some
 ** subtleties. If the first allocation, for the hash part, fails, an
 ** error is raised and that is it. Otherwise, it copies the elements from
 ** the shrinking part of the array (if it is shrinking) into the new
 ** hash. Then it reallocates the array part.  If that fails, the table
 ** is in its original state; the function frees the new hash part and then
 ** raises the allocation error. Otherwise, it sets the new hash part
 ** into the table, initializes the new part of the array (if any) with
 ** nils and reinserts the elements of the old hash back into the new
 ** parts of the table.
 ** Note that if the new size for the array part ('newasize') is equal to
 ** the old one ('oldasize'), this function will do nothing with that
 ** part.
 */
luaH_resize :: fn(L : ptr[mut lua_State], t : ptr[mut Table], newasize : u32, nhsize : u32) -> Result[void, Thrown] {
    not_ported("ltable.c's luaH_resize isn't ported")
}

luaH_resizearray :: fn(L : ptr[mut lua_State], t : ptr[mut Table], nasize : u32) -> Result[void, Thrown] {
    not_ported("ltable.c's luaH_resizearray isn't ported")
}

/*
 ** Rehash a table. First, count its keys. If there are array indices
 ** outside the array part, compute the new best size for that part.
 ** Then, resize the table.
 */
rehash :: fn(L : ptr[mut lua_State], t : ptr[mut Table], ek : ptr[TValue]) -> Result[void, Thrown] {
    not_ported("ltable.c's rehash isn't ported")
}

luaH_new :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut Table], Thrown] {
    not_ported("ltable.c's luaH_new isn't ported")
}

luaH_size :: fn(t : ptr[mut Table]) -> lu_mem {
    not_ported("ltable.c's luaH_size isn't ported")
}

/*
 ** Frees a table.
 */
luaH_free :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) -> Result[void, Thrown] {
    not_ported("ltable.c's luaH_free isn't ported")
}

getfreepos :: fn(t : ptr[mut Table]) -> ptr[mut Node] {
    not_ported("ltable.c's getfreepos isn't ported")
}

/*
 ** Inserts a new key into a hash table; first, check whether key's main
 ** position is free. If not, check whether colliding node is in its main
 ** position or not: if it is not, move colliding node to an empty place
 ** and put new key in its main position; otherwise (colliding node is in
 ** its main position), new key goes to an empty position. Return 0 if
 ** could not insert key (could not find a free space).
 */
insertkey :: fn(t : ptr[mut Table], key : ptr[TValue], value : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's insertkey isn't ported")
}

/*
 ** Insert a key in a table where there is space for that key, the
 ** key is valid, and the value is not nil.
 */
newcheckedkey :: fn(t : ptr[mut Table], key : ptr[TValue], value : ptr[mut TValue]) {
    not_ported("ltable.c's newcheckedkey isn't ported")
}

luaH_newkey :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : ptr[TValue],
    value : ptr[mut TValue]
) -> Result[void, Thrown] {
    not_ported("ltable.c's luaH_newkey isn't ported")
}

getintfromhash :: fn(t : ptr[mut Table], key : lua_Integer) -> ptr[TValue] {
    not_ported("ltable.c's getintfromhash isn't ported")
}

hashkeyisempty :: fn(t : ptr[mut Table], key : lua_Unsigned) -> i32 {
    not_ported("ltable.c's hashkeyisempty isn't ported")
}

finishnodeget :: fn(val : ptr[TValue], res : ptr[mut TValue]) -> lu_byte {
    not_ported("ltable.c's finishnodeget isn't ported")
}

luaH_getint :: fn(t : ptr[mut Table], key : lua_Integer, res : ptr[mut TValue]) -> lu_byte {
    not_ported("ltable.c's luaH_getint isn't ported")
}

/*
 ** search function for short strings
 */
luaH_Hgetshortstr :: fn(t : ptr[mut Table], key : ptr[mut TString]) -> ptr[TValue] {
    not_ported("ltable.c's luaH_Hgetshortstr isn't ported")
}

luaH_getshortstr :: fn(t : ptr[mut Table], key : ptr[mut TString], res : ptr[mut TValue]) -> lu_byte {
    not_ported("ltable.c's luaH_getshortstr isn't ported")
}

Hgetlongstr :: fn(t : ptr[mut Table], key : ptr[mut TString]) -> ptr[TValue] {
    not_ported("ltable.c's Hgetlongstr isn't ported")
}

Hgetstr :: fn(t : ptr[mut Table], key : ptr[mut TString]) -> ptr[TValue] {
    not_ported("ltable.c's Hgetstr isn't ported")
}

luaH_getstr :: fn(t : ptr[mut Table], key : ptr[mut TString], res : ptr[mut TValue]) -> lu_byte {
    not_ported("ltable.c's luaH_getstr isn't ported")
}

/*
 ** main search function
 */
luaH_get :: fn(t : ptr[mut Table], key : ptr[TValue], res : ptr[mut TValue]) -> lu_byte {
    not_ported("ltable.c's luaH_get isn't ported")
}

/*
 ** When a 'pset' cannot be completed, this function returns an encoding
 ** of its result, to be used by 'luaH_finishset'.
 */
retpsetcode :: fn(t : ptr[mut Table], slot : ptr[TValue]) -> i32 {
    not_ported("ltable.c's retpsetcode isn't ported")
}

finishnodeset :: fn(t : ptr[mut Table], slot : ptr[TValue], val : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's finishnodeset isn't ported")
}

rawfinishnodeset :: fn(slot : ptr[TValue], val : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's rawfinishnodeset isn't ported")
}

luaH_psetint :: fn(t : ptr[mut Table], key : lua_Integer, val : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's luaH_psetint isn't ported")
}

psetint :: fn(t : ptr[mut Table], key : lua_Integer, val : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's psetint isn't ported")
}

luaH_psetshortstr :: fn(t : ptr[mut Table], key : ptr[mut TString], val : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's luaH_psetshortstr isn't ported")
}

luaH_psetstr :: fn(t : ptr[mut Table], key : ptr[mut TString], val : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's luaH_psetstr isn't ported")
}

luaH_pset :: fn(t : ptr[mut Table], key : ptr[TValue], val : ptr[mut TValue]) -> i32 {
    not_ported("ltable.c's luaH_pset isn't ported")
}

/*
 ** Finish a raw "set table" operation, where 'hres' encodes where the
 ** value should have been (the result of a previous 'pset' operation).
 ** Beware: when using this function the caller probably need to check a
 ** GC barrier and invalidate the TM cache.
 */
luaH_finishset :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : ptr[TValue],
    value : ptr[mut TValue],
    hres : i32
) -> Result[void, Thrown] {
    not_ported("ltable.c's luaH_finishset isn't ported")
}

/*
 ** beware: when using this function you probably need to check a GC
 ** barrier and invalidate the TM cache.
 */
luaH_set :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : ptr[TValue],
    value : ptr[mut TValue]
) -> Result[void, Thrown] {
    not_ported("ltable.c's luaH_set isn't ported")
}

/*
 ** Ditto for a GC barrier. (No need to invalidate the TM cache, as
 ** integers cannot be keys to metamethods.)
 */
luaH_setint :: fn(
    L : ptr[mut lua_State],
    t : ptr[mut Table],
    key : lua_Integer,
    value : ptr[mut TValue]
) -> Result[void, Thrown] {
    not_ported("ltable.c's luaH_setint isn't ported")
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
hash_search :: fn(L : ptr[mut lua_State], t : ptr[mut Table], asize : u32) -> lua_Unsigned {
    not_ported("ltable.c's hash_search isn't ported")
}

binsearch :: fn(array : ptr[mut Table], i : u32, j : u32) -> u32 {
    not_ported("ltable.c's binsearch isn't ported")
}

/* return a border, saving it as a hint for next call */
newhint :: fn(t : ptr[mut Table], hint : u32) -> lua_Unsigned {
    not_ported("ltable.c's newhint isn't ported")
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
luaH_getn :: fn(L : ptr[mut lua_State], t : ptr[mut Table]) -> lua_Unsigned {
    not_ported("ltable.c's luaH_getn isn't ported")
}
