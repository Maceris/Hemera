package lua

/*
 * lmem.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Interface to Memory Manager
 */

/** Whether all of lmem.c is ported. */
LMEM_PORTED :: false

/*
 * lmem.h's macros, to port as functions or constants (README, Names):
 *
 * #define luaM_error(L) luaD_throw(L, LUA_ERRMEM)
 * #define luaM_testsize(n,e) \
 * 	(sizeof(n) >= sizeof(size_t) && cast_sizet((n)) + 1 > MAX_SIZET/(e))
 * #define luaM_checksize(L,n,e) \
 * 	(luaM_testsize(n,e) ? luaM_toobig(L) : cast_void(0))
 * #define luaM_limitN(n,t) \
 *   ((cast_sizet(n) <= MAX_SIZET/sizeof(t)) ? (n) :  \
 *      cast_int((MAX_SIZET/sizeof(t))))
 * #define luaM_reallocvchar(L,b,on,n) \
 *   cast_charp(luaM_saferealloc_(L, (b), (on)*sizeof(char), (n)*sizeof(char)))
 * #define luaM_freemem(L, b, s) luaM_free_(L, (b), (s))
 * #define luaM_free(L, b) luaM_free_(L, (b), sizeof(*(b)))
 * #define luaM_freearray(L, b, n) luaM_free_(L, (b), (n)*sizeof(*(b)))
 * #define luaM_new(L,t) cast(t*, luaM_malloc_(L, sizeof(t), 0))
 * #define luaM_newvector(L,n,t) \
 * 	cast(t*, luaM_malloc_(L, cast_sizet(n)*sizeof(t), 0))
 * #define luaM_newvectorchecked(L,n,t) \
 *   (luaM_checksize(L,n,sizeof(t)), luaM_newvector(L,n,t))
 * #define luaM_newobject(L,tag,s) luaM_malloc_(L, (s), tag)
 * #define luaM_newblock(L, size) luaM_newvector(L, size, char)
 * #define luaM_growvector(L,v,nelems,size,t,limit,e) \
 * 	((v)=cast(t *, luaM_growaux_(L,v,nelems,&(size),sizeof(t), \
 *                          luaM_limitN(limit,t),e)))
 * #define luaM_reallocvector(L, v,oldn,n,t) \
 *    (cast(t *, luaM_realloc_(L, v, cast_sizet(oldn) * sizeof(t), \
 *                                   cast_sizet(n) * sizeof(t))))
 * #define luaM_shrinkvector(L,v,size,fs,t) \
 *    ((v)=cast(t *, luaM_shrinkvector_(L, v, &(size), fs, sizeof(t))))
 */

luaM_growaux_ :: fn(
    L : ptr[mut lua_State],
    block : rawptr,
    nelems : i32,
    psize : ptr[mut i32],
    size_elems : u32,
    limit : i32,
    what : string
) -> Result[rawptr, Thrown] {
    not_ported("lmem.c's luaM_growaux_ isn't ported")
}

/*
 ** In prototypes, the size of the array is also its number of
 ** elements (to save memory). So, if it cannot shrink an array
 ** to its number of elements, the only option is to raise an
 ** error.
 */
luaM_shrinkvector_ :: fn(
    L : ptr[mut lua_State],
    block : rawptr,
    size : ptr[mut i32],
    final_n : i32,
    size_elem : u32
) -> Result[rawptr, Thrown] {
    not_ported("lmem.c's luaM_shrinkvector_ isn't ported")
}

luaM_toobig :: fn(L : ptr[mut lua_State]) -> Thrown {
    not_ported("lmem.c's luaM_toobig isn't ported")
}

/*
 ** Free memory
 */
luaM_free_ :: fn(L : ptr[mut lua_State], block : rawptr, osize : usize) {
    not_ported("lmem.c's luaM_free_ isn't ported")
}

/*
 ** In case of allocation fail, this function will do an emergency
 ** collection to free some memory and then try the allocation again.
 */
tryagain :: fn(L : ptr[mut lua_State], block : rawptr, osize : usize, nsize : usize) -> Result[rawptr, Thrown] {
    not_ported("lmem.c's tryagain isn't ported")
}

/*
 ** Generic allocation routine.
 */
luaM_realloc_ :: fn(L : ptr[mut lua_State], block : rawptr, osize : usize, nsize : usize) -> Result[rawptr, Thrown] {
    not_ported("lmem.c's luaM_realloc_ isn't ported")
}

luaM_saferealloc_ :: fn(
    L : ptr[mut lua_State],
    block : rawptr,
    osize : usize,
    nsize : usize
) -> Result[rawptr, Thrown] {
    not_ported("lmem.c's luaM_saferealloc_ isn't ported")
}

luaM_malloc_ :: fn(L : ptr[mut lua_State], size : usize, tag : i32) -> Result[rawptr, Thrown] {
    not_ported("lmem.c's luaM_malloc_ isn't ported")
}
