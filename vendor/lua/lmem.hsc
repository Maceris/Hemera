package lua

import runtime from "base:runtime"

/*
 * lmem.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Interface to Memory Manager
 *
 * Upstream calls the state's lua_Alloc; the port calls its runtime.Allocator (global_State.allocator), and checks
 * global_State.memlimit first (README, Memory). Upstream's typed macros (luaM_newvector, luaM_growvector,
 * luaM_freearray...) are generic functions over views here: a view carries its count, so it's both upstream's pointer
 * and the size beside it, and the functions that change a vector's size take the size field too, to keep both equal.
 */

/** Whether all of lmem.c is ported. */
LMEM_PORTED :: true

/** The alignment of every block the state allocates: enough for a TValue, a lua_Number and a pointer. */
LUAI_ALIGN :: 16

/** The fewest elements a vector grows to (MINSIZEARRAY). */
MINSIZEARRAY :: 4

/*
 * ** About the realloc function:
 * ** void *frealloc (void *ud, void *ptr, size_t osize, size_t nsize);
 * ** ('osize' is the old size, 'nsize' is the new size)
 * **
 * ** - frealloc(ud, p, x, 0) frees the block 'p' and returns NULL.
 * ** Particularly, frealloc(ud, NULL, 0, 0) does nothing,
 * ** which is equivalent to free(NULL) in ISO C.
 * **
 * ** - frealloc(ud, NULL, x, s) creates a new block of size 's'
 * ** (no matter 'x'). Returns NULL if it cannot create the new block.
 * **
 * ** - otherwise, frealloc(ud, b, x, y) reallocates the block 'b' from
 * ** size 'x' to size 'y'. Returns NULL if it cannot reallocate the
 * ** block to the new size.
 */

/**
 * The bytes the cap (g.memlimit) counts: what the collector counts (gettotalbytes) and what's held through
 * l_stateallocf (g.allocfbytes: buffer boxes and the external strings made of them): exactly the bytes the state has
 * asked g's allocator for and not yet given back.
 *
 * Upstream: none; the cap is an addition.
 */
capbytes :: fn(g : ptr[global_State]) -> l_mem {
    return gettotalbytes(g) + g.allocfbytes
}

/**
 * Upstream's callfrealloc: frees block (nsize 0), allocates one (block null), or resizes it, through g's allocator.
 * Fails, without calling the allocator, when the new size would take capbytes(g) past g.memlimit.
 *
 * @param g The state.
 * @param block The block to free or resize, or null for a new one.
 * @param osize block's size in bytes; with block null, upstream's tag (the LUA_T* type the block is for), which
 *     isn't a size: the debug allocator counts blocks by it, any other allocator is given 0.
 * @param nsize The size wanted in bytes; 0 frees block.
 * @return The new block, or null: when freeing, and when there wasn't the memory.
 */
callfrealloc :: fn(
    g : ptr[mut global_State],
    block : rawptr,
    osize : usize,
    nsize : usize,
    zeroed : bool = true
) -> rawptr {
    old_size := if block == null { 0 } else { osize }
    if nsize > old_size && g.memlimit > 0 && capbytes(g) + cast[l_mem](nsize - old_size) > g.memlimit {
        return null // Upstream: an addition, the memory limit
    }
    newblock : rawptr = null
    if isdebugalloc(g.allocator) {
        // the debug allocator (ltests.hsc), in any build, takes upstream's osize, a new block's type included
        newblock = debug_realloc(g.allocator.data, block, osize, nsize)
    }
    else {
        // Upstream: C's realloc never zeroes; Hemera's allocators do, unless a new block's old size says not to
        given :: if block == null && !zeroed { runtime.UNZEROED } else { old_size }
        memory, error :: g.allocator.function(g.allocator.data, nsize, LUAI_ALIGN, block, given)
        if error is_some || nsize == 0 {
            return null
        }
        newblock = cast[rawptr](memory.data)
    }
    if newblock != null && nsize > old_size && g.budget > 0 {
        luai_budgetbytes(g, nsize - old_size) // Upstream: plan 9.5, an addition: allocating is work the budget pays
    }
    return newblock
}

/** Whether an emergency collection may run: the state is complete and isn't stopping emergencies (cantryagain). */
cantryagain :: fn(g : ptr[global_State]) -> bool {
    return completestate(g) && g.gcstopem == 0
}

/** The first allocation attempt (firsttry): callfrealloc, as upstream without EMERGENCYGCTESTS. */
firsttry :: fn(
    g : ptr[mut global_State],
    block : rawptr,
    osize : usize,
    nsize : usize,
    zeroed : bool = true
) -> rawptr {
    return callfrealloc(g, block, osize, nsize, zeroed)
}

/** Raises a memory error (luaM_error). */
luaM_error :: fn(L : ptr[mut lua_State]) -> Thrown {
    return luaD_throw(L, LUA_ERRMEM)
}

/** Whether n elements of e bytes each would overflow a size_t (luaM_testsize). */
luaM_testsize :: fn(n : usize, e : usize) -> bool {
    return n + 1 > MAX_SIZET / e
}

/** Raises "block too big" if n elements of e bytes each would overflow a size_t (luaM_checksize). */
luaM_checksize :: fn(L : ptr[mut lua_State], n : usize, e : usize) -> Result[void, Thrown] {
    if luaM_testsize(n, e) {
        return .Error(luaM_toobig(L))
    }
    return .Ok
}

/** The smaller of n and how many T a size_t can count (luaM_limitN). */
luaM_limitN :: fn[T](n : i32, T : type) -> i32 {
    if cast[usize](n) <= MAX_SIZET / size_of(T) {
        return n
    }
    return cast[i32](MAX_SIZET / size_of(T))
}

/*
 * ** {==================================================================
 * ** Functions to allocate/deallocate arrays for the Parser
 * ** ===================================================================
 */

/*
 * ** For internal use by the parser, the macro 'luaM_growvector' calls
 * ** this function to grow a vector when it needs more space. The
 * ** vector 'block' has current size '*size', and the caller wants to add
 * ** one more element in position 'nelems'.
 */

/**
 * Grows block, of *psize elements of size_elems bytes, so that element nelems fits: doubles it, to at least
 * MINSIZEARRAY and at most limit elements.
 *
 * @param L The state.
 * @param block The vector, or null when *psize is 0.
 * @param nelems How many elements are in use; element nelems is the one to fit.
 * @param psize The vector's size in elements, updated once it has grown.
 * @param size_elems An element's size in bytes.
 * @param limit The most elements the vector may have.
 * @param what What the elements are, for the "too many" error.
 * @return The vector, which may have moved; raises "too many <what>" past limit, or a memory error.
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
    size := psize^
    if nelems + 1 <= size {
        // does one extra element still fit?
        return .Ok(block) // nothing to be done
    }
    if size >= limit / 2 {
        // cannot double it?
        if size >= limit {
            // cannot grow even a little?
            return .Error(luaG_runerror(L, "too many %s (limit is %d)", what, limit))
        }
        size = limit // still have at least one free place
    }
    else {
        size *= 2
        if size < MINSIZEARRAY {
            size = MINSIZEARRAY // minimum size
        }
    }
    lua_assert(nelems + 1 <= size && size <= limit)
    // 'limit' ensures that multiplication will not overflow
    newblock := luaM_saferealloc_(
        L,
        block,
        cast[usize](psize^) * cast[usize](size_elems),
        cast[usize](size) * cast[usize](size_elems)
    )?
    psize^ = size // update only when everything else is OK
    return .Ok(newblock)
}

/*
 * ** In prototypes, the size of the array is also its number of
 * ** elements (to save memory). So, if it cannot shrink an array
 * ** to its number of elements, the only option is to raise an
 * ** error.
 */

/**
 * Shrinks block from *size elements of size_elem bytes to final_n.
 *
 * @return The vector, which may have moved; *size is final_n. Raises a memory error if the allocator fails.
 */
luaM_shrinkvector_ :: fn(
    L : ptr[mut lua_State],
    block : rawptr,
    size : ptr[mut i32],
    final_n : i32,
    size_elem : u32
) -> Result[rawptr, Thrown] {
    oldsize := cast[usize](size^) * cast[usize](size_elem)
    newsize := cast[usize](final_n) * cast[usize](size_elem)
    lua_assert(newsize <= oldsize)
    newblock := luaM_saferealloc_(L, block, oldsize, newsize)?
    size^ = final_n
    return .Ok(newblock)
}

/* }================================================================== */

/** Raises "memory allocation error: block too big". */
luaM_toobig :: fn(L : ptr[mut lua_State]) -> Thrown {
    return luaG_runerror(L, "memory allocation error: block too big")
}

/*
 * ** Free memory
 */

/** Frees block, of osize bytes; null with osize 0 does nothing. */
luaM_free_ :: fn(L : ptr[mut lua_State], block : rawptr, osize : usize) {
    g := G(L)
    lua_assert((osize == 0) == (block == null))
    callfrealloc(g, block, osize, 0)
    g.GCdebt += cast[l_mem](osize)
}

/*
 * ** In case of allocation fail, this function will do an emergency
 * ** collection to free some memory and then try the allocation again.
 */

/** Runs an emergency collection, where one may run, and tries the allocation again; null if it still fails. */
tryagain :: fn(
    L : ptr[mut lua_State],
    block : rawptr,
    osize : usize,
    nsize : usize,
    zeroed : bool = true
) -> Result[rawptr, Thrown] {
    g := G(L)
    if cantryagain(g) {
        luaC_fullgc(L, 1)? // try to free some memory...
        return .Ok(callfrealloc(g, block, osize, nsize, zeroed)) // try again
    }
    return .Ok(null) // cannot run an emergency collection
}

/*
 * ** Generic allocation routine.
 */

/**
 * Resizes block from osize to nsize bytes, allocating it when it's null and freeing it when nsize is 0.
 *
 * @param zeroed Whether a new block has to be zeroed (luaM_malloc_); a resized one's new bytes are anything either way.
 * @return The block, which may have moved, or null: when nsize is 0, and when there wasn't the memory even after an
 *     emergency collection (block is then unchanged). Raises only what the emergency collection raises.
 */
luaM_realloc_ :: fn(
    L : ptr[mut lua_State],
    block : rawptr,
    osize : usize,
    nsize : usize,
    zeroed : bool = true
) -> Result[rawptr, Thrown] {
    g := G(L)
    lua_assert((osize == 0) == (block == null))
    newblock := firsttry(g, block, osize, nsize, zeroed)
    if newblock == null && nsize > 0 {
        newblock = tryagain(L, block, osize, nsize, zeroed)?
        if newblock == null {
            // still no memory?
            return .Ok(null) // do not update 'GCdebt'
        }
    }
    lua_assert((nsize == 0) == (newblock == null))
    g.GCdebt -= cast[l_mem](nsize) - cast[l_mem](osize)
    return .Ok(newblock)
}

/** luaM_realloc_, raising a memory error where that gives null for a block that isn't empty. */
luaM_saferealloc_ :: fn(
    L : ptr[mut lua_State],
    block : rawptr,
    osize : usize,
    nsize : usize
) -> Result[rawptr, Thrown] {
    newblock := luaM_realloc_(L, block, osize, nsize)?
    if newblock == null && nsize > 0 {
        // allocation failed?
        return .Error(luaM_error(L))
    }
    return .Ok(newblock)
}

/**
 * A new block of size bytes; null for size 0.
 *
 * @param tag The type of object it's for (LUA_T...), which upstream passes its lua_Alloc: the debug allocator counts
 *     blocks by it (T.totalmem(typename)); any other allocator doesn't see it.
 * @param zeroed Whether the block has to be zeroed. False, for a caller that sets everything it reads, as C's code
 *     always has to, saves writing the block twice (runtime.UNZEROED).
 * @return The block; raises a memory error when there's no memory even after an emergency collection.
 */
luaM_malloc_ :: fn(L : ptr[mut lua_State], size : usize, tag : i32, zeroed : bool = true) -> Result[rawptr, Thrown] {
    if size == 0 {
        return .Ok(null) // that's all
    }
    g := G(L)
    newblock := firsttry(g, null, cast[usize](tag), size, zeroed)
    if newblock == null {
        newblock = tryagain(L, null, cast[usize](tag), size, zeroed)?
        if newblock == null {
            return .Error(luaM_error(L))
        }
    }
    g.GCdebt -= cast[l_mem](size)
    return .Ok(newblock)
}

/*
 * lmem.h's typed macros, as generic functions over views. The size an element count gives is count * size_of(T),
 * as upstream's sizeof(t).
 */

/** A view of n Ts over block, or an empty view when n is 0 (block is then null). */
lua_view :: fn[T](block : rawptr, n : usize) -> mut T[] {
    if n == 0 || block == null {
        empty : mut T[]
        return empty
    }
    return view_of(cast[ptr[mut T]](block), n)
}

/** Where v's elements start, or null for an empty view. */
view_block :: fn[T](v : T[]) -> rawptr {
    if v.count == 0 {
        return null
    }
    return cast[rawptr](v.data)
}

/** A new T, zeroed (luaM_new). */
luaM_new :: fn[T](L : ptr[mut lua_State], T : type) -> Result[ptr[mut T], Thrown] {
    block := luaM_malloc_(L, size_of(T), 0)?
    return .Ok(cast[ptr[mut T]](block))
}

/** Frees x, allocated by luaM_new (luaM_free). */
luaM_free :: fn[T](L : ptr[mut lua_State], x : ptr[mut T]) {
    luaM_free_(L, cast[rawptr](x), size_of(T))
}

/** Frees size bytes at block (luaM_freemem). */
luaM_freemem :: fn(L : ptr[mut lua_State], block : rawptr, size : usize) {
    luaM_free_(L, block, size)
}

/** A new vector of n Ts, zeroed (luaM_newvector); empty for n 0. */
luaM_newvector :: fn[T](L : ptr[mut lua_State], n : usize, T : type) -> Result[(mut T[]), Thrown] {
    block := luaM_malloc_(L, n * size_of(T), 0)?
    return .Ok(lua_view[T](block, n))
}

/** luaM_newvector, raising "block too big" first if n Ts would overflow a size_t (luaM_newvectorchecked). */
luaM_newvectorchecked :: fn[T](L : ptr[mut lua_State], n : usize, T : type) -> Result[(mut T[]), Thrown] {
    luaM_checksize(L, n, size_of(T))?
    return luaM_newvector(L, n, T)
}

/** Frees vector v (luaM_freearray): its count is the n upstream passes. */
luaM_freearray :: fn[T](L : ptr[mut lua_State], v : T[]) {
    luaM_free_(L, view_block(v), v.count * size_of(T))
}

/**
 * Resizes vector v to n elements (luaM_reallocvector), keeping the first min(v.count, n); when it grows, the new
 * elements hold whatever the allocator left there, so the caller sets them, as upstream's do. A failed allocation
 * raises a memory error, leaving v as it was; a caller that needs upstream's null (luaS_resize, luaE_extendCI,
 * addstr2buff) calls luaM_realloc_ itself.
 *
 * @return The vector, of n elements, which may have moved; empty for n 0, v then freed.
 */
// Upstream: gives NULL on failure; the port's raises
luaM_reallocvector :: fn[T](L : ptr[mut lua_State], v : mut T[], n : usize) -> Result[(mut T[]), Thrown] {
    block := luaM_saferealloc_(L, view_block(v), v.count * size_of(T), n * size_of(T))?
    return .Ok(lua_view[T](block, n))
}

/**
 * Grows *v, whose size *size always equals its count, so that element nelems fits (luaM_growvector): see
 * luaM_growaux_. Sets both.
 */
luaM_growvector :: fn[T](
    L : ptr[mut lua_State],
    v : ptr[mut (mut T[])],
    nelems : i32,
    size : ptr[mut i32],
    limit : i32,
    e : string
) -> Result[void, Thrown] {
    lua_assert(cast[usize](size^) == v.count)
    block := luaM_growaux_(L, view_block(v^), nelems, size, cast[u32](size_of(T)), luaM_limitN(limit, T), e)?
    v^ = lua_view[T](block, cast[usize](size^))
    return .Ok
}

/** Shrinks *v, whose size *size equals its count, to fs elements (luaM_shrinkvector). Sets both. */
luaM_shrinkvector :: fn[T](
    L : ptr[mut lua_State],
    v : ptr[mut (mut T[])],
    size : ptr[mut i32],
    fs : i32
) -> Result[void, Thrown] {
    lua_assert(cast[usize](size^) == v.count)
    block := luaM_shrinkvector_(L, view_block(v^), size, fs, cast[u32](size_of(T)))?
    v^ = lua_view[T](block, cast[usize](size^))
    return .Ok
}

/** A new block of size bytes (luaM_newblock); zeroed as luaM_malloc_'s. */
luaM_newblock :: fn(L : ptr[mut lua_State], size : usize, zeroed : bool = true) -> Result[rawptr, Thrown] {
    return luaM_malloc_(L, size, 0, zeroed)
}

/**
 * A new collectable object's block of s bytes, for an object of type tag (luaM_newobject); zeroed as luaM_malloc_'s.
 */
luaM_newobject :: fn(L : ptr[mut lua_State], tag : i32, s : usize, zeroed : bool = true) -> Result[rawptr, Thrown] {
    return luaM_malloc_(L, s, tag, zeroed)
}

/** Resizes a char buffer from on to n bytes (luaM_reallocvchar). */
luaM_reallocvchar :: fn(L : ptr[mut lua_State], b : mut u8[], n : usize) -> Result[(mut u8[]), Thrown] {
    return luaM_reallocvector(L, b, n)
}
