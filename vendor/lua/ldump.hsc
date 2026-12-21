package lua

/*
 * ldump.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * save precompiled Lua chunks
 *
 * The dump follows the target's sizes and byte order, as upstream's does: an Instruction, an int and a lua_Integer
 * are written as their bytes in memory, so on 64-bit Windows and Linux (little-endian, 4-byte int, 8-byte integer and
 * float) a dump is byte for byte what the C build's luac writes for the same chunk.
 */

/** Whether all of ldump.c is ported. */
LDUMP_PORTED :: true

/** A dump in progress: where its bytes go and what it has written. */
DumpState :: struct #scoped {
    L      : ptr[mut lua_State],
    writer : lua_Writer,
    data   : rawptr,
    offset : usize, // current position relative to beginning of dump
    strip  : i32,
    status : i32,
    h      : ptr[mut Table], // table to track saved strings
    nstr   : lua_Unsigned, // counter for counting saved strings
}

/*
 ** All high-level dumps go through dumpVector; you can change it to
 ** change the endianness of the result
 */

/**
 * Dumps v's first n elements as their bytes in memory (dumpVector).
 *
 * Upstream: a macro over a pointer; v is a view here, and n must be at most its count (a dumped Proto's size fields
 * are its views' counts, so a bigger n is a bug of the port, which ends the program).
 */
dumpVector :: fn[T](D : ptr[mut DumpState], v : T[], n : usize) -> Result[void, Thrown] {
    // Bounds: n elements of v are read
    if n > v.count {
        abort_state("dumpVector: n past the view")
    }
    if n == 0 {
        /*
         * Upstream: dumpBlock with size 0, so the writer gets a block of 0 bytes: a stripped dump's line information
         * (lineinfo's address), and a loaded function with no code (NULL, which the writer takes for the dump's end).
         * Here the writer isn't called: its only block of 0 bytes is the last, null one, which ends the dump.
         */
        return .Ok
    }
    return dumpBlock(D, cast[rawptr](v.data), n * size_of(T))
}

/** Dumps s's bytes, without a '\0' after them (dumpLiteral). */
dumpLiteral :: fn(D : ptr[mut DumpState], s : u8[]) -> Result[void, Thrown] {
    return dumpVector(D, s, s.count)
}

/*
 ** Dump the block of memory pointed by 'b' with given 'size'.
 ** 'b' should not be NULL, except for the last call signaling the end
 ** of the dump.
 */
/**
 * Gives the writer size bytes at b, unless an earlier call failed (its status isn't 0); the writer's result becomes
 * the dump's status.
 *
 * @param b The bytes, size of them; null with size 0 only for the last call, which tells the writer the dump is done.
 * @return Raises what the writer raises.
 */
dumpBlock :: fn(D : ptr[mut DumpState], b : rawptr, size : usize) -> Result[void, Thrown] {
    if D.status == 0 {
        // do not write anything after an error
        lua_unlock(D.L)
        writer := D.writer
        D.status = writer(D.L, b, size, D.data)?
        lua_lock(D.L)
        D.offset += size
    }
    return .Ok
}

/*
 ** Dump enough zeros to ensure that current position is a multiple of
 ** 'align'.
 */
/** Dumps zeros up to the next multiple of align bytes from the dump's start; align is 1 to 8. */
dumpAlign :: fn(D : ptr[mut DumpState], align : u32) -> Result[void, Thrown] {
    padding := align - cast[u32](D.offset % cast[usize](align))
    if padding < align {
        // padding == align means no padding
        paddingContent : lua_Integer = 0
        lua_assert(cast[usize](align) <= size_of(lua_Integer))
        dumpBlock(D, cast[rawptr](&paddingContent), cast[usize](padding))?
    }
    lua_assert(D.offset % cast[usize](align) == 0)
    return .Ok
}

/** Dumps x's bytes in memory (dumpVar). */
dumpVar :: fn[T](D : ptr[mut DumpState], x : T) -> Result[void, Thrown] {
    copy := x
    return dumpBlock(D, cast[rawptr](&copy), size_of(T))
}

/** Dumps y's low byte. */
dumpByte :: fn(D : ptr[mut DumpState], y : i32) -> Result[void, Thrown] {
    x := cast[lu_byte](y & 0xFF)
    return dumpVar(D, x)
}

/*
 ** size for 'dumpVarint' buffer: each byte can store up to 7 bits.
 ** (The "+6" rounds up the division.)
 */
DIBS :: (64 + 6) / 7 // Upstream: l_numbits(lua_Unsigned) is 64

/*
 ** Dumps an unsigned integer using the MSB Varint encoding
 */
/** Dumps x in 1 to 10 bytes, 7 bits each, the most significant first, each but the last with its high bit set. */
dumpVarint :: fn(D : ptr[mut DumpState], x : lua_Unsigned) -> Result[void, Thrown] {
    buff : lu_byte[DIBS]
    // Upstream: n counts the bytes filled, from the end; first, the index of the first one, is DIBS - n here
    first : usize = DIBS - 1
    rest := x
    buff[first] = cast[lu_byte](rest & 0x7f) // fill least-significant byte
    loop {
        rest >>= 7
        if rest == 0 {
            break
        }
        /*
         * fill other bytes in reverse order
         * Bounds: 64 bits take at most DIBS bytes of 7
         */
        if first == 0 {
            abort_state("dumpVarint: past the buffer")
        }
        first -= 1
        buff[first] = cast[lu_byte]((rest & 0x7f) | 0x80)
    }
    return dumpVector(D, buff[first..], DIBS - first)
}

/** Dumps size sz as a varint. */
dumpSize :: fn(D : ptr[mut DumpState], sz : usize) -> Result[void, Thrown] {
    return dumpVarint(D, cast[lua_Unsigned](sz))
}

/** Dumps x, which is at least 0, as a varint. */
dumpInt :: fn(D : ptr[mut DumpState], x : i32) -> Result[void, Thrown] {
    lua_assert(x >= 0)
    return dumpVarint(D, cast[lua_Unsigned](cast[u32](x)))
}

/** Dumps x's 8 bytes in memory. */
dumpNumber :: fn(D : ptr[mut DumpState], x : lua_Number) -> Result[void, Thrown] {
    return dumpVar(D, x)
}

/*
 ** Signed integers are coded to keep small values small. (Coding -1 as
 ** 0xfff...fff would use too many bytes to save a quite common value.)
 ** A non-negative x is coded as 2x; a negative x is coded as -2x - 1.
 ** (0 => 0; -1 => 1; 1 => 2; -2 => 3; 2 => 4; ...)
 */
/** Dumps x as a varint of 2x when x >= 0, of -2x - 1 when it's negative. */
dumpInteger :: fn(D : ptr[mut DumpState], x : lua_Integer) -> Result[void, Thrown] {
    cx : lua_Unsigned = if x >= 0 { 2 * l_castS2U(x) } else { (2 * ~l_castS2U(x)) + 1 }
    return dumpVarint(D, cx)
}

/*
 ** Dump a String. First dump its "size":
 ** size==0 is followed by an index and means "reuse saved string with
 ** that index"; index==0 means NULL.
 ** size>=1 is followed by the string contents with real size==size-1 and
 ** means that string, which will be saved with the next available index.
 ** The real size does not include the ending '\0' (which is not dumped),
 ** so adding 1 to it cannot overflow a size_t.
 */
/**
 * Dumps ts, null or not: a string dumped before as 0 and its index (from 1; 0 for null), a new one as its size plus 1,
 * its bytes and a '\0', saved in D.h with the next index.
 *
 * Upstream: "which is not dumped" above is upstream's comment; the dump does carry the '\0' (size + 1 bytes).
 *
 * @return Raises what the writer raises, or a memory error saving the string's index.
 */
dumpString :: fn(D : ptr[mut DumpState], ts #escaping : ptr[mut TString]?) -> Result[void, Thrown] {
    s := ts or_else {
        dumpVarint(D, 0)? // will "reuse" NULL
        dumpVarint(D, 0)? // special index for NULL
        return .Ok
    }
    idx : TValue
    tag := luaH_getstr(D.h, s, &idx)
    if !tagisempty(tag) {
        // string already saved?
        dumpVarint(D, 0)? // reuse a saved string
        dumpVarint(D, l_castS2U(ivalue(&idx)))? // index of saved string
    }
    else {
        // must write and save the string
        key : TValue // to save the string in the hash
        value : TValue
        size : usize = 0
        bytes := getlstr(s, &size)
        dumpSize(D, size + 1)?
        dumpVector(D, bytes, size)?
        // Upstream: dumpVector of size + 1 bytes, the '\0' after the contents; outside the view here, so on its own
        zero : u8 = 0
        dumpVar(D, zero)? // include ending '\0'
        D.nstr += 1 // one more saved string
        setsvalue(D.L, &key, s) // the string is the key
        setivalue(&value, l_castU2S(D.nstr)) // its index is the value
        luaH_set(D.L, D.h, &key, &value)? // h[ts] = nstr
        // integer value does not need barrier
    }
    return .Ok
}

/** Dumps f's code: its count, padding to an Instruction's alignment, and the instructions. */
dumpCode :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    dumpInt(D, f.sizecode)?
    dumpAlign(D, cast[u32](size_of(Instruction)))?
    /*
     * Upstream: lua_assert(f->code != NULL), which a chunk loaded (copied) with no code fails, since its code is a
     * vector of 0, NULL; upstream's release build dumps it all the same. The view needs no such check (dumpVector
     * checks sizecode against its count), so there's none, and the port dumps it in every build.
     */
    return dumpVector(D, f.code, cast[usize](cast[u32](f.sizecode)))
}

/** Dumps f's constants: their count, then each one's tag and value (nothing for nil and the booleans). */
dumpConstants :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    n := f.sizek
    dumpInt(D, n)?
    for i in 0..<cast[usize](cast[u32](n)) {
        // Bounds: sizek is k's count
        if i >= f.k.count {
            abort_state("dumpConstants: sizek past k")
        }
        o := &f.k[i]
        tt := cast[lu_byte](ttypetag(o))
        dumpByte(D, cast[i32](tt))?
        // Upstream: a switch on the variant tags; an if-chain here (named constants can't be cases)
        if tt == LUA_VNUMFLT {
            dumpNumber(D, fltvalue(o))?
        }
        else if tt == LUA_VNUMINT {
            dumpInteger(D, ivalue(o))?
        }
        else if tt == LUA_VSHRSTR || tt == LUA_VLNGSTR {
            dumpString(D, tsvalue(o))?
        }
        else {
            lua_assert(tt == LUA_VNIL || tt == LUA_VFALSE || tt == LUA_VTRUE)
        }
    }
    return .Ok
}

/** Dumps f's nested functions: their count, then each one whole. */
dumpProtos :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    n := f.sizep
    dumpInt(D, n)?
    for i in 0..<cast[usize](cast[u32](n)) {
        // Bounds: sizep is p's count
        if i >= f.p.count {
            abort_state("dumpProtos: sizep past p")
        }
        nested := f.p[i] or_else abort_state("dumpProtos: a null nested function")
        dumpFunction(D, nested)?
    }
    return .Ok
}

/** Dumps f's upvalue descriptions: their count, then each one's instack, idx and kind bytes. */
dumpUpvalues :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    n := f.sizeupvalues
    dumpInt(D, n)?
    for i in 0..<cast[usize](cast[u32](n)) {
        // Bounds: sizeupvalues is upvalues' count
        if i >= f.upvalues.count {
            abort_state("dumpUpvalues: sizeupvalues past upvalues")
        }
        uv := f.upvalues[i]
        dumpByte(D, cast[i32](uv.instack))?
        dumpByte(D, cast[i32](uv.idx))?
        dumpByte(D, cast[i32](uv.kind))?
    }
    return .Ok
}

/**
 * Dumps f's debug information: line information, absolute line information, local variables and upvalue names, each
 * with its count; every count 0 when the dump strips it.
 */
dumpDebug :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    n := if D.strip != 0 { 0 } else { f.sizelineinfo }
    dumpInt(D, n)?
    if f.lineinfo.count > 0 {
        // Upstream: f->lineinfo != NULL
        dumpVector(D, f.lineinfo, cast[usize](cast[u32](n)))?
    }
    n = if D.strip != 0 { 0 } else { f.sizeabslineinfo }
    dumpInt(D, n)?
    if n > 0 {
        // 'abslineinfo' is an array of structures of int's
        dumpAlign(D, cast[u32](size_of(i32)))?
        dumpVector(D, f.abslineinfo, cast[usize](cast[u32](n)))?
    }
    n = if D.strip != 0 { 0 } else { f.sizelocvars }
    dumpInt(D, n)?
    for i in 0..<cast[usize](cast[u32](n)) {
        // Bounds: sizelocvars is locvars' count
        if i >= f.locvars.count {
            abort_state("dumpDebug: sizelocvars past locvars")
        }
        lv := f.locvars[i]
        dumpString(D, lv.varname)?
        dumpInt(D, lv.startpc)?
        dumpInt(D, lv.endpc)?
    }
    n = if D.strip != 0 { 0 } else { f.sizeupvalues }
    dumpInt(D, n)?
    for i in 0..<cast[usize](cast[u32](n)) {
        // Bounds: sizeupvalues is upvalues' count
        if i >= f.upvalues.count {
            abort_state("dumpDebug: sizeupvalues past upvalues")
        }
        dumpString(D, f.upvalues[i].name)?
    }
    return .Ok
}

/** Dumps function f and its nested functions: its fields, code, constants, upvalues, protos, source and debug. */
dumpFunction :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    dumpInt(D, f.linedefined)?
    dumpInt(D, f.lastlinedefined)?
    dumpByte(D, cast[i32](f.numparams))?
    dumpByte(D, cast[i32](f.flag))?
    dumpByte(D, cast[i32](f.maxstacksize))?
    dumpCode(D, f)?
    dumpConstants(D, f)?
    dumpUpvalues(D, f)?
    dumpProtos(D, f)?
    dumpString(D, if D.strip != 0 { null } else { f.source })?
    dumpDebug(D, f)?
    return .Ok
}

/** Dumps a number's size in bytes and then its bytes (dumpNumInfo). */
dumpNumInfo :: fn[T](D : ptr[mut DumpState], value : T) -> Result[void, Thrown] {
    dumpByte(D, cast[i32](size_of(T)))?
    return dumpVar(D, value)
}

/**
 * Dumps the header: the signature, version and format, LUAC_DATA, and the sizes and values of an int, an Instruction,
 * a lua_Integer and a lua_Number, which a loader checks against its own.
 */
dumpHeader :: fn(D : ptr[mut DumpState]) -> Result[void, Thrown] {
    dumpLiteral(D, string_bytes(LUA_SIGNATURE))?
    dumpByte(D, LUAC_VERSION)?
    dumpByte(D, LUAC_FORMAT)?
    dumpLiteral(D, LUAC_DATA[..])?
    dumpNumInfo(D, cast[i32](LUAC_INT))?
    dumpNumInfo(D, cast[Instruction](LUAC_INST))?
    dumpNumInfo(D, cast[lua_Integer](LUAC_INT))?
    dumpNumInfo(D, LUAC_NUM)?
    return .Ok
}

/*
 ** dump Lua function as precompiled chunk
 */
/**
 * Writes function f as a binary chunk through w, which is given data with each block and is called last with a null
 * block of size 0; every other block has 1 byte or more (Upstream: some have 0, see dumpVector). Pushes a table (the
 * strings saved so far) that the caller pops: lua_dump restores the top.
 *
 * @param strip Not 0 to leave out the debug information (source, lines, locals' and upvalues' names).
 * @return 0, or the first non-zero result of w, after which nothing more is written. Raises what w raises, or a
 *     memory error.
 */
luaU_dump :: fn(
    L : ptr[mut lua_State],
    f : ptr[Proto],
    w : lua_Writer,
    data : rawptr,
    strip : i32
) -> Result[i32, Thrown] {
    h := luaH_new(L)? // aux. table to keep strings already dumped
    sethvalue2s(L, L.top.p, h) // anchor it
    L.top.p += 1
    D := DumpState.{L = L, writer = w, offset = 0, data = data, strip = strip, status = 0, h = h, nstr = 0}
    dumpHeader(&D)?
    dumpByte(&D, f.sizeupvalues)?
    dumpFunction(&D, f)?
    dumpBlock(&D, null, 0)? // signal end of dump
    return .Ok(D.status)
}
