package lua

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * lstring.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * String table (keeps all strings handled by Lua)
 *
 * A string's bytes are its contents view (README, Types). For a short string and a regular long string they follow
 * the header, from offset_of(TString, falloc), with the '\0' upstream keeps after them, outside the view; an external
 * string's are the memory it was given. Upstream keeps a short string's bytes at contents' own address, so its
 * sizestrshr counts from offsetof(TString, contents); the port's contents is a view that every string has, so a short
 * string's bytes follow it, and sizestrshr counts from offset_of(TString, falloc), as a regular long string's size does
 * upstream too.
 */

/** Whether all of lstring.c is ported. */
LSTRING_PORTED :: true

/** luaS_newextlstr's arguments and result, for f_newext under luaD_rawrunprotected. */
NewExt :: struct {
    kind : ls_byte,
    s    : string,
    len  : usize,
    ts   : ptr[mut TString]?, // output
}

/*
 * ** Maximum length for short strings, that is, strings that are
 * ** internalized. (Cannot be smaller than reserved words or tags for
 * ** metamethods, as these strings must be internalized;
 * ** #("function") = 8, #("__newindex") = 10.)
 */
LUAI_MAXSHORTLEN :: 40

/*
 * ** Memory-allocation error message must be preallocated (it cannot
 * ** be created after memory is exhausted)
 */
MEMERRMSG :: "not enough memory"

/*
 * ** Initial size for the string table (must be power of 2).
 * ** The Lua core alone registers ~50 strings (reserved words +
 * ** metaevent keys + a few others). Libraries would typically add
 * ** a few dozens more.
 */
// ltests.h makes it 2, to give some bugs a chance
MINSTRTABSIZE : i32 : #run (if LUA_TESTS { 2 } else { 128 })

/*
 * ** Maximum size for string table.
 */

/** The most buckets the string table may have: INT_MAX, or fewer if a size_t can't count that many pointers. */
MAXSTRTB :: fn() -> i32 {
    return luaM_limitN(0x7FFF_FFFF, Optional[ptr[mut TString]])
}

/*
 * ** Size of a short TString: Size of the header plus space for the string
 * ** itself (including final '\0').
 */

/**
 * The size in bytes of a short string of l bytes: its header, then the bytes and the '\0' after them.
 * Upstream: from offsetof(TString, contents), where upstream keeps the bytes; here they follow the contents view.
 */
sizestrshr :: fn(l : usize) -> usize {
    return offset_of(TString, falloc) + (l + 1) * size_of(u8)
}

/** The string of literal s: luaS_newlstr of all its bytes (luaS_newliteral). Raises a memory error. */
luaS_newliteral :: fn(L : ptr[mut lua_State], s : string) -> Result[ptr[mut TString], Thrown] {
    return luaS_newlstr(L, s, s.count)
}

/*
 * ** test whether a string is a reserved word
 */

/** Whether s is a reserved word: a short string luaX_init marked, extra being its token's number from 1. */
isreserved :: fn(s : ptr[TString]) -> bool {
    return strisshr(s) && s.extra > 0
}

/*
 * ** equality for short strings, which are always internalized
 */

/** Whether short strings a and b are equal: the same object, as short strings are interned. a must be short. */
eqshrstr :: fn(a : ptr[TString], b : ptr[TString]) -> bool {
    lua_assert(a.tt == LUA_VSHRSTR)
    return a == b
}

/**
 * ts's bytes as a string, without the '\0' after them: the port's own, for code that wants a string where upstream
 * reads getstr's char * as text. Lasts as long as ts does.
 */
getstring :: fn(ts : ptr[TString]) -> string {
    bytes := getstr(ts)
    if bytes.count == 0 {
        return ""
    }
    return string_of(cast[ptr[u8]](bytes.data), bytes.count)
}

/** Where a short or regular long string's bytes start: right after its header's contents view. */
inline_bytes :: fn(ts : ptr[mut TString]) -> ptr[mut u8] {
    return cast[ptr[mut u8]](cast[rawptr](ts) + offset_of(TString, falloc))
}

/** Points ts's contents at the l bytes after its header, and writes the '\0' after them, outside the view. */
set_inline_contents :: fn(ts #escaping : ptr[mut TString], l : usize) {
    first := inline_bytes(ts)
    cast[ptr[mut u8]](cast[rawptr](first) + l)^ = 0 // ending 0
    ts.contents = view_of(first, l)
}

/*
 ** generic equality for strings
 */

/** Whether strings a and b, short or long, have the same bytes: 1 if so, 0 if not. */
luaS_eqstr :: fn(a : ptr[mut TString], b : ptr[mut TString]) -> i32 {
    if a == b {
        return 1 // Upstream: luaS_eqlngstr's (a == b), kept so a string isn't compared with itself byte by byte
    }
    // Upstream: getlstr and memcmp; Hemera strings compare by length and bytes
    s1 := getstring(a)
    s2 := getstring(b)
    // equal length and ... equal contents
    return if s1.count == s2.count && s1 == s2 { 1 } else { 0 }
}

/**
 * The hash of str's first l bytes, from seed: upstream's, walking the bytes from the last to the first.
 *
 * @param str The bytes; l must be at most its count.
 * @param l How many of them to hash.
 * @param seed The state's seed, or a long string's own hash seed.
 */
luaS_hash :: fn(str : u8[], l : usize, seed : u32) -> u32 {
    h := seed ~ cast[u32](l)
    // Bounds: l is at most str's count, as every caller passes
    runtime.assert(l <= str.count, "luaS_hash: l past the bytes")
    for i in 0..<l #reverse {
        h ~= (h << 5) + (h >> 2) + cast[u32](str[i])
    }
    return h
}

/** Long string ts's hash, worked out the first time it's asked for (extra then becomes 1). ts must be long. */
luaS_hashlongstr :: fn(ts : ptr[mut TString]) -> u32 {
    lua_assert(ts.tt == LUA_VLNGSTR)
    if ts.extra == 0 {
        // no hash?
        len := ts.u.lnglen
        ts.hash = luaS_hash(getstr(ts), len, ts.hash)
        ts.extra = 1 // now it has its hash
    }
    return ts.hash
}

/**
 * Upstream's tablerehash: clears buckets osize to nsize, and moves each string of buckets 0 to osize to its bucket for
 * nsize buckets. vect must have at least osize and nsize buckets.
 */
tablerehash :: fn(vect : mut Optional[ptr[mut TString]][], osize : i32, nsize : i32) {
    // Bounds: the table's view always has at least as many buckets as both sizes
    runtime.assert(osize >= 0 && nsize >= 0, "tablerehash: a negative size")
    runtime.assert(cast[usize](osize) <= vect.count && cast[usize](nsize) <= vect.count, "tablerehash: sizes")
    for i in osize..<nsize {
        // clear new elements
        vect[i] = null
    }
    for i in 0..<osize {
        // rehash old part of the array
        p := vect[i]
        vect[i] = null
        loop {
            // for each string in the list
            ts := p or_break
            hnext := ts.u.hnext // save next
            h := lmod(ts.hash, nsize) // new position
            // Bounds: lmod gives an index below nsize, which is at most vect's count
            runtime.assert(h >= 0 && cast[usize](h) < vect.count, "tablerehash: a bucket past the table")
            ts.u.hnext = vect[h] // chain it into array
            vect[h] = ts
            p = hnext
        }
    }
}

/*
 ** Resize the string table. If allocation fails, keep the current size.
 ** (This can degrade performance, but any non-zero size should work
 ** correctly.)
 */

/**
 * Resizes the string table to nsize buckets, a power of two, rehashing its strings. If there isn't the memory, the
 * table keeps its size, which works, only slower.
 *
 * @return Raises only what an emergency collection raises.
 */
luaS_resize :: fn(L : ptr[mut lua_State], nsize : i32) -> Result[void, Thrown] {
    tb := &G(L).strt
    osize := tb.size
    if nsize < osize {
        // shrinking table?
        tablerehash(tb.hash, osize, nsize) // depopulate shrinking part
    }
    // Upstream: luaM_reallocvector, which gives NULL here; the port's raises, so luaM_realloc_ itself
    element := size_of(Optional[ptr[mut TString]])
    /*
     * Upstream: lets an emergency collection run inside a failed shrink's reallocation, while the strings are
     * rehashed for nsize but tb.size is still osize, so freeing a dead string (luaS_remove) looks in the wrong bucket
     * and dereferences NULL. Shrinks come only from lgc's checkSizes, which skips emergency collections but not a
     * failed shrink's own: at the end of an incremental cycle's sweep, and on the generational path from
     * finishgencycle, after a young collection (luaC_step) and after atomic2gen (entergen, and fullgen through it).
     * Shrinks never fail with real allocators; a test's can (lstring_tests' keeps_the_table_when_resizing_fails, which
     * crashed so, and guards_a_failed_shrink_on_the_generational_path). The port stops emergency collections during
     * a shrink: it then just fails, and the table keeps its size, as upstream's code means.
     */
    g := G(L)
    oldgcstopem := g.gcstopem
    if nsize < osize {
        g.gcstopem = 1 // Upstream: no emergency collection stopped here (see above)
    }
    result := luaM_realloc_(L, view_block(tb.hash), cast[usize](osize) * element, cast[usize](nsize) * element)
    g.gcstopem = oldgcstopem
    block := result?
    if block == null {
        // reallocation failed?
        if nsize < osize {
            // was it shrinking table?
            tablerehash(tb.hash, nsize, osize) // restore to original size
        }
        // leave table as it was
    }
    else {
        // allocation succeeded
        newvect := lua_view[Optional[ptr[mut TString]]](block, cast[usize](nsize))
        tb.hash = newvect
        tb.size = nsize
        if nsize > osize {
            tablerehash(newvect, osize, nsize) // rehash for new size
        }
    }
    return .Ok
}

/*
 ** Clear API string cache. (Entries cannot be empty, so fill them with
 ** a non-collectable string.)
 */

/** Replaces each string in the API string cache that will be collected (a white one) with memerrmsg, which is fixed. */
luaS_clearcache :: fn(g : ptr[mut global_State]) {
    for i in 0..<g.strcache.count {
        // Hemera: STRCACHE_N, which the bounds prover can't see through #run
        for j in 0..<g.strcache[i].count {
            // Hemera: STRCACHE_M, as above
            entry := bit_cast[ptr[mut TString]](g.strcache[i][j])
            if iswhite(obj2gco(entry)) {
                // will entry be collected?
                g.strcache[i][j] = g.memerrmsg // replace it with something fixed
            }
        }
    }
}

/*
 ** Initialize the string table and the string cache
 */

/**
 * Makes the string table, MINSTRTABSIZE empty buckets, and memerrmsg, fixed, which fills the API string cache.
 *
 * @return Raises a memory error.
 */
luaS_init :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    tb := &G(L).strt
    tb.hash = luaM_newvector(L, cast[usize](MINSTRTABSIZE), Optional[ptr[mut TString]])?
    tablerehash(tb.hash, 0, MINSTRTABSIZE) // clear array
    tb.size = MINSTRTABSIZE
    // pre-create memory-error message
    memerrmsg := luaS_newliteral(L, MEMERRMSG)?
    g.memerrmsg = memerrmsg
    luaC_fix(L, obj2gco(memerrmsg)) // it should never be collected
    for i in 0..<g.strcache.count {
        /*
         * Hemera: STRCACHE_N, which the bounds prover can't see through #run
         * fill cache with valid strings
         */
        for j in 0..<g.strcache[i].count {
            // Hemera: STRCACHE_M, as above
            g.strcache[i][j] = memerrmsg
        }
    }
    return .Ok
}

/**
 * The size in bytes of a long string's block, as upstream: a regular one (LSTRREG) holds its len bytes and a '\0' after
 * the header, up to falloc; a fixed external one (LSTRFIX) is the header up to falloc; one whose memory is freed with
 * it (LSTRMEM) the whole header.
 *
 * @param len The string's length in bytes; only a regular string's size depends on it.
 * @param kind LSTRREG, LSTRFIX or LSTRMEM.
 */
luaS_sizelngstr :: fn(len : usize, kind : i32) -> usize {
    match kind {
        case LSTRREG => {
            /*
             * regular long string
             * don't need 'falloc'/'ud', but need space for content
             */
            return offset_of(TString, falloc) + (len + 1) * size_of(u8)
        }
        case LSTRFIX => {
            /*
             * fixed external long string
             * don't need 'falloc'/'ud'
             */
            return offset_of(TString, falloc)
        }
        case _ => {
            // external long string with deallocation
            lua_assert(kind == LSTRMEM)
            return size_of(TString)
        }
    }
}

/*
 ** creates a new string object
 */

/**
 * A new string object of totalsize bytes and tag (LUA_VSHRSTR or LUA_VLNGSTR), with hash h and extra 0; the caller
 * sets its length and contents.
 *
 * @return The string; raises a memory error.
 */
createstrobj :: fn(
    L : ptr[mut lua_State],
    totalsize : usize,
    tag : lu_byte,
    h : u32
) -> Result[ptr[mut TString], Thrown] {
    o := luaC_newobj(L, tag, totalsize)?
    ts := gco2ts(o)
    ts.hash = h
    ts.extra = 0
    return .Ok(ts)
}

/**
 * A new regular long string of l bytes, its bytes zeroed for the caller to fill, its hash not yet worked out (the
 * state's seed until luaS_hashlongstr).
 *
 * @return The string; raises a memory error.
 */
luaS_createlngstrobj :: fn(L : ptr[mut lua_State], l : usize) -> Result[ptr[mut TString], Thrown] {
    totalsize := luaS_sizelngstr(l, LSTRREG)
    ts := createstrobj(L, totalsize, LUA_VLNGSTR, G(L).seed)?
    ts.u.lnglen = l
    ts.shrlen = LSTRREG // signals that it is a regular long string
    set_inline_contents(ts, l)
    return .Ok(ts)
}

/** Takes short string ts out of the string table, which must hold it. */
luaS_remove :: fn(L : ptr[mut lua_State], ts : ptr[mut TString]) {
    tb := &G(L).strt
    h := lmod(ts.hash, tb.size)
    // Bounds: lmod gives an index below the table's size, which is its view's count
    runtime.assert(h >= 0 && cast[usize](h) < tb.hash.count, "luaS_remove: a bucket past the table")
    p := &tb.hash[h]
    loop {
        // find previous element
        current := p^ or_else abort_state("luaS_remove: the string isn't in the table")
        if current == ts {
            break
        }
        p = &current.u.hnext
    }
    p^ = ts.u.hnext // remove element from its list
    tb.nuse -= 1
}

/**
 * Makes room for one more short string: doubles the table, unless it's at MAXSTRTB. With INT_MAX strings already,
 * runs a full collection first, and raises a memory error if that frees none.
 */
growstrtab :: fn(L : ptr[mut lua_State], tb : ptr[mut stringtable]) -> Result[void, Thrown] {
    if tb.nuse == 0x7FFF_FFFF {
        // too many strings?
        luaC_fullgc(L, 1)? // try to free some...
        if tb.nuse == 0x7FFF_FFFF {
            // still too many?
            return .Error(luaM_error(L)) // cannot even create a message...
        }
    }
    if tb.size <= MAXSTRTB() / 2 {
        // can grow string table?
        luaS_resize(L, tb.size * 2)?
    }
    return .Ok
}

/** The string table's bucket for hash h, a pointer into its view. */
strtab_bucket :: fn(tb : ptr[mut stringtable], h : u32) -> ptr[mut Optional[ptr[mut TString]]] {
    index := lmod(h, tb.size)
    // Bounds: lmod gives an index below the table's size, which is its view's count
    runtime.assert(index >= 0 && cast[usize](index) < tb.hash.count, "a string table bucket past the table")
    return &tb.hash[index]
}

/*
 ** Checks whether short string exists and reuses it or creates a new one.
 */

/**
 * The interned short string of str's first l bytes: the one in the string table, resurrected if it was dead, or a new
 * one added to it.
 *
 * @param str The bytes; l must be at most its count, and at most LUAI_MAXSHORTLEN.
 * @return The string; raises a memory error.
 */
internshrstr :: fn(L : ptr[mut lua_State], str : string, l : usize) -> Result[ptr[mut TString], Thrown] {
    g := G(L)
    tb := &g.strt
    // Bounds: l is at most str's count, as every caller passes (upstream's memcmp reads l bytes)
    runtime.assert(l <= str.count, "internshrstr: l past the bytes")
    text := str[0..<l]
    h := luaS_hash(string_bytes(text), l, g.seed)
    list := strtab_bucket(tb, h)
    p := list^
    loop {
        ts := p or_break
        if l == cast[usize](ts.shrlen) && text == getstring(ts) {
            // found!
            if isdead(g, obj2gco(ts)) {
                // dead (but not collected yet)?
                changewhite(obj2gco(ts)) // resurrect it
            }
            return .Ok(ts)
        }
        p = ts.u.hnext
    }
    // else must create a new string
    if tb.nuse >= tb.size {
        // need to grow string table?
        growstrtab(L, tb)?
        list = strtab_bucket(tb, h) // rehash with new size
    }
    ts := createstrobj(L, sizestrshr(l), LUA_VSHRSTR, h)?
    ts.shrlen = cast[ls_byte](l)
    set_inline_contents(ts, l) // with its ending 0
    if l > 0 {
        intrinsics.mem_copy_non_overlapping(
            cast[mut rawptr](ts.contents.data),
            cast[rawptr](text.data),
            l * size_of(u8)
        )
    }
    ts.u.hnext = list^
    list^ = ts
    tb.nuse += 1
    return .Ok(ts)
}

/*
 ** new string (with explicit length)
 */

/**
 * The string of str's first l bytes: interned when short (at most LUAI_MAXSHORTLEN), a new regular long string when
 * not.
 *
 * @param str The bytes; l must be at most its count.
 * @return The string; raises "block too big" when l is near MAX_SIZE, or a memory error.
 */
luaS_newlstr :: fn(L : ptr[mut lua_State], str : string, l : usize) -> Result[ptr[mut TString], Thrown] {
    if l <= LUAI_MAXSHORTLEN {
        // short string?
        return internshrstr(L, str, l)
    }
    else {
        if l * size_of(u8) >= MAX_SIZE - size_of(TString) {
            return .Error(luaM_toobig(L))
        }
        // Bounds: l is at most str's count, as every caller passes (upstream's memcpy reads l bytes)
        runtime.assert(l <= str.count, "luaS_newlstr: l past the bytes")
        ts := luaS_createlngstrobj(L, l)?
        intrinsics.mem_copy_non_overlapping(cast[mut rawptr](ts.contents.data), cast[rawptr](str.data), l * size_of(u8))
        return .Ok(ts)
    }
}

/*
 ** Create or reuse a zero-terminated string, first checking in the
 ** cache (using the string address as a key). The cache can contain
 ** only zero-terminated strings, so it is safe to use 'strcmp' to
 ** check hits.
 */

/**
 * The string of all of str, through the API string cache, keyed by str's address: a hit gives the cached string, a
 * miss luaS_newlstr's, which goes first in its cache row.
 *
 * @return The string; raises a memory error.
 */
luaS_new :: fn(L : ptr[mut lua_State], str : string) -> Result[ptr[mut TString], Thrown] {
    // Hemera: % STRCACHE_N, which the bounds prover can't see through #run; the row count is the same
    i := cast[usize](point2uint(str.data)) % G(L).strcache.count // hash
    p := &G(L).strcache[i]
    for j in 0..<p.count {
        /*
         * Hemera: STRCACHE_M, as above
         * Upstream: strcmp; Hemera strings compare by their bytes and length
         */
        cached := bit_cast[ptr[mut TString]](p[j])
        if str == getstring(cached) {
            // hit?
            return .Ok(cached) // that is it
        }
    }
    // normal route
    for j in 1..<p.count #reverse {
        // Hemera: STRCACHE_M, as above
        p[j] = p[j - 1] // move out last element
    }
    /*
     * new element is first in the list
     * Upstream: strlen(str), up to the first '\0'; a string's count here, which counts any '\0' in it
     */
    ts := luaS_newlstr(L, str, str.count)?
    p[0] = ts
    return .Ok(ts)
}

/**
 * A new full userdata of s bytes, zeroed, with nuvalue user values, each nil, and no metatable.
 *
 * @return The userdata; raises "block too big" when s is near MAX_SIZE, or a memory error.
 */
luaS_newudata :: fn(L : ptr[mut lua_State], s : usize, nuvalue : u16) -> Result[ptr[mut Udata], Thrown] {
    if s > MAX_SIZE - udatamemoffset(cast[i32](nuvalue)) {
        return .Error(luaM_toobig(L))
    }
    o := luaC_newobj(L, LUA_VUSERDATA, sizeudata(cast[i32](nuvalue), s))?
    u := gco2u(o)
    u.len = s
    u.nuvalue = nuvalue
    u.metatable = null
    uv := udata_uv(u)
    for i in 0..<uv.count {
        setnilvalue(&uv[i].uv)
    }
    return .Ok(u)
}

/** Makes ne's header-only long string, for luaS_newextlstr, under luaD_rawrunprotected: ud is the NewExt. */
// Upstream: a Pfunc; its type is that function type's
f_newext :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    ne := cast[ptr[mut NewExt]](ud)
    size := luaS_sizelngstr(0, cast[i32](ne.kind))
    ne.ts = createstrobj(L, size, LUA_VLNGSTR, G(L).seed)?
    return .Ok
}

/**
 * An external long string over s's len bytes, which aren't copied. With falloc null, a fixed string (LSTRFIX): s must
 * outlive the state. With falloc, the string owns s (LSTRMEM): it's freed with falloc(ud, s, len + 1, 0) when the
 * string is, or at once if the string can't be made.
 *
 * @param s The bytes, with a '\0' after them; len must be at most its count.
 * @return The string; raises a memory error.
 */
luaS_newextlstr :: fn(
    L : ptr[mut lua_State],
    s #escaping : string,
    len : usize,
    falloc : lua_Alloc?,
    ud #escaping : rawptr
) -> Result[ptr[mut TString], Thrown] {
    // Bounds: the string's contents are a view of s's first len bytes
    runtime.assert(len <= s.count, "luaS_newextlstr: len past the string's bytes")
    ne := NewExt.{s = s, len = len}
    free := falloc or_else {
        ne.kind = LSTRFIX
        f_newext(L, cast[rawptr](&ne))? // just create header
        return .Ok(finish_newext(&ne, s, len))
    }
    ne.kind = LSTRMEM
    if luaD_rawrunprotected(L, f_newext, cast[rawptr](&ne)) != LUA_OK {
        // mem. error?
        free(ud, s.data, len + 1, 0) // free external string
        return .Error(luaM_error(L)) // re-raise memory error
    }
    ts := bit_cast[ptr[mut TString]](ne.ts)
    ts.falloc = free
    ts.ud = ud
    return .Ok(finish_newext(&ne, s, len))
}

/** luaS_newextlstr's ending, shared by both kinds: sets the new string's kind, length and contents, s's bytes. */
finish_newext :: fn(ne : ptr[mut NewExt], s #escaping : string, len : usize) -> ptr[mut TString] {
    ts := bit_cast[ptr[mut TString]](ne.ts)
    ts.shrlen = ne.kind
    ts.u.lnglen = len
    // Upstream: contents = s itself; a view of s's len bytes here
    ts.contents = view_of(cast[ptr[mut u8]](s.data), len)
    return ts
}

/*
 ** Normalize an external string: If it is short, internalize it.
 */

/** ts, when it's long; the interned short string of its bytes, when it isn't. ts must be a long string (any kind). */
luaS_normstr :: fn(L : ptr[mut lua_State], ts : ptr[mut TString]) -> Result[ptr[mut TString], Thrown] {
    len := ts.u.lnglen
    if len > LUAI_MAXSHORTLEN {
        return .Ok(ts) // long string; keep the original
    }
    else {
        str := getstring(ts)
        return internshrstr(L, str, len)
    }
}
