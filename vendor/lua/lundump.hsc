package lua

/*
 * lundump.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * load precompiled Lua chunks
 *
 * Loading bytecode is unsafe in any Lua VM: a crafted chunk can make the VM misbehave, which is why a sandbox loads
 * text only (mode "t"). The loader itself reads every count and index through a view's bounds, and a malformed chunk
 * raises upstream's "bad binary format" error. What it accepts, as upstream's does, and the VM reaches later, is
 * memory safe only while LUAI_ASSERT is on (the default build and the test build; not one built with
 * `--setting=lua_assert=off`): the VM takes an operand's type from the bytecode, and its tag accessors (tsvalue,
 * hvalue, clLvalue, gcvalue...) check the tag only by lua_assert. With LUAI_ASSERT off, a chunk whose operand has
 * another type than its instruction expects (below) reads and writes through a bit-cast of the value, as upstream's
 * release build does: a binary chunk from an untrusted source then breaks memory safety. This is to be revised (a
 * load-time verifier, or tag checks in the VM, are the options; l5_review.md, chunks 1).
 *
 * What upstream doesn't check, and the port leaves to the VM (plan 2.3's option (c) would add a verifier here,
 * luai_verifycode's hook). Each item says what stops it; "ends the program" is a `// Bounds:` check (abort_state or
 * stack_overrun) in every build, "asserts" is a lua_assert, on only with LUAI_ASSERT:
 * - registers against maxstacksize (an instruction's A, B, C, CALL's A+B, LOADNIL's A+B, FORLOOP's A+3, TFORCALL's
 *   A+5): each register access is a compare against the stack's count (plan 2.3 (b)), so a register past the stack
 *   ends the program, and one past maxstacksize but inside the stack reads another frame's slot, as in C;
 * - constant, upvalue and nested-function indexes in the code (K[B], UpValue[B], CLOSURE's Bx): views, checked;
 * - jumps out of the code, and code without a final RETURN: the fetch's check on pc ends the program;
 * - opcodes 85 to 127, past OP_EXTRAARG: GET_OPCODE asserts; without LUAI_ASSERT luaV_execute's switch runs no case
 *   for one (C's jump table jumps through an entry past its end);
 * - operand types, which only the bytecode decides: a constant that isn't a short string where GETFIELD, SETFIELD,
 *   SELF, GETTABUP or SETTABUP need one (tsvalue asserts), SETLIST's register not a table, nor OP_VARARG's vararg
 *   table register (k set) (hvalue asserts), a frame's function slot that a misplaced OP_VARARGPREP (below) left
 *   holding something else (ci_func's clLvalue asserts): without LUAI_ASSERT, a bit-cast of whatever the slot holds,
 *   so a wild read or write (see above);
 * - operands in another instruction's format (an A, B, C, k, Bx, sJ or vB/vC read as a field it doesn't have, an
 *   MMBIN's event past TM_N): values only; what they index goes through the views above, and an event past TM_N ends
 *   the program (gtmname's check);
 * - OP_VARARGPREP anywhere but first, or in a function that isn't vararg: luaT_adjustvarargs runs on a frame it already
 *   moved, or one with neither flag (it asserts one), its arguments counted from wherever L.top is, so the hidden
 *   arguments' count can be negative or wrong and the frame's top can pass the room luaD_checkstack made;
 *   each slot it then reaches is a stack index, checked (ends the program past the stack), and getinfo's activelines
 *   asserts the first instruction is OP_VARARGPREP;
 * - OP_EXTRAARG executed (not after an instruction that takes it): asserts; without LUAI_ASSERT, a no-op, as
 *   upstream's;
 * - numparams above maxstacksize: luaD_precall writes a nil for each missing parameter past the frame luaD_checkstack
 *   made room for; s2v's bounds check ends the program once that passes the stack's end (a heap overflow in C);
 * - flag bits: PF_VAHID and PF_VATAB choose luaT_adjustvarargs' path (a vararg table or hidden arguments; it asserts
 *   exactly one is set) and how rethook and getvarargs find the arguments, so a wrong pair is the case above of
 *   arguments in the wrong place; PF_FIXED is masked off (the loader sets it only for mode "B");
 * - an upvalue description's idx (in the enclosing function's registers or upvalues): checked where luaF_initupvals
 *   and OP_CLOSURE read it;
 * - lineinfo shorter than the code, or abslineinfo out of order: ldebug's lookups go through the views;
 * - locals' startpc/endpc: values only, no memory is reached through them;
 * - a long string's '\0' after its bytes: in a fixed buffer it isn't checked, as upstream; the port's strings are
 *   views with a count, so nothing reads up to a '\0'.
 * One addition: nested functions count as C calls (luaE_incCstack, as the parser's levels), so a chunk nested deeper
 * than LUAI_MAXCCALLS raises "C stack overflow" instead of overflowing the native stack, which upstream's recursion
 * would.
 */

import intrinsics from "base:intrinsics"

/** Whether all of lundump.c is ported. */
LUNDUMP_PORTED :: true

/** A load in progress: the stream, the chunk's name for messages, and the strings loaded so far. */
LoadState :: struct #scoped {
    L      : ptr[mut lua_State],
    Z      : ptr[mut ZIO],
    name   : string,
    h      : ptr[mut Table], // list for string reuse
    offset : usize, // current position relative to beginning of dump
    nstr   : lua_Unsigned, // number of strings in the list
    fixed  : lu_byte, // dump is fixed in memory
}

// lundump.h's constants

/** An int and a lua_Integer whose bytes the header carries, to catch a different size or byte order. */
LUAC_INT :: -0x5678

/** An Instruction the header carries, to catch a different size or byte order. */
LUAC_INST :: 0x12345678

/** The format of the header and what follows: 0 is the official one. */
LUAC_FORMAT :: 0

/** data to catch conversion errors: bytes a text-mode transfer would change ("\x19\x93\r\n\x1a\n"). */
LUAC_DATA :: u8.[0x19, 0x93, 0x0D, 0x0A, 0x1A, 0x0A]

/** A lua_Number the header carries, to catch a different float format. */
LUAC_NUM : lua_Number : -370.5

/*
 ** Encode major-minor version in one byte, one nibble for each
 */
/** The version byte: major in the high nibble, minor in the low one (0x55 for 5.5). */
LUAC_VERSION :: LUA_VERSION_MAJOR_N * 16 + LUA_VERSION_MINOR_N

/*
 * luai_verifycode(L,f): upstream's hook for a bytecode verifier, empty by default; nothing here (see the top).
 */

/**
 * Raises "<name>: bad binary format (<why>)", LUA_ERRSYNTAX.
 *
 * @return The raise, or a memory error making the message.
 */
error :: fn(S : ptr[mut LoadState], why : string) -> Thrown {
    match luaO_pushfstring(S.L, "%s: bad binary format (%s)", S.name, why) {
        case Ok(pushed) => {}
        case Error(thrown) => return thrown
    }
    return luaD_throw(S.L, LUA_ERRSYNTAX)
}

/*
 ** All high-level loads go through loadVector; you can change it to
 ** adapt to the endianness of the input
 */

/**
 * Loads n elements into v's first n, as their bytes in memory (loadVector).
 *
 * Upstream: a macro over a pointer; v is a view here, and n must be at most its count (every caller's n is the count
 * it just allocated, so a bigger one is a bug of the port, which ends the program).
 *
 * @return Raises "truncated chunk" when the stream ends first, or what the reader raises.
 */
loadVector :: fn[T](S : ptr[mut LoadState], v : mut T[], n : usize) -> Result[void, Thrown] {
    // Bounds: n elements of v are written
    if n > v.count {
        abort_state("loadVector: n past the view")
    }
    bytes := lua_view[u8](cast[rawptr](v.data), n * size_of(T))
    return loadBlock(S, bytes, n * size_of(T))
}

/**
 * Loads the stream's next size bytes into b's first size.
 *
 * @return Raises "truncated chunk" when the stream ends first, or what the reader raises.
 */
loadBlock :: fn(S : ptr[mut LoadState], b : mut u8[], size : usize) -> Result[void, Thrown] {
    if luaZ_read(S.Z, b, size)? != 0 {
        return .Error(error(S, "truncated chunk"))
    }
    S.offset += size
    return .Ok
}

/** Skips the padding up to the next multiple of align bytes from the chunk's start; align is 1 to 8. */
loadAlign :: fn(S : ptr[mut LoadState], align : u32) -> Result[void, Thrown] {
    padding := align - cast[u32](S.offset % cast[usize](align))
    if padding < align {
        // (padding == align) means no padding
        paddingContent : u8[8] // Upstream: a lua_Integer
        loadBlock(S, paddingContent[..], cast[usize](padding))?
        lua_assert(S.offset % cast[usize](align) == 0)
    }
    return .Ok
}

/**
 * The stream's next size bytes, consumed, as a view of the reader's block (for a fixed buffer, which the host keeps
 * while the loaded function lives).
 *
 * @return Raises "truncated fixed buffer" when the bytes aren't all in the reader's block (or the stream ended).
 */
getaddr_ :: fn(S : ptr[mut LoadState], size : usize) -> Result[u8[], Thrown] {
    block := luaZ_getaddr(S.Z, size)?
    S.offset += size
    bytes := block or_else {
        return .Error(error(S, "truncated fixed buffer"))
    }
    return .Ok(bytes)
}

/**
 * The stream's next n Ts, consumed, as a view of the reader's block (getaddr).
 *
 * Upstream: a cast of the block's address, which C reads misaligned (or faults) when the host's buffer isn't aligned
 * for T; here a block not aligned for T raises "misaligned fixed buffer". The offsets are aligned from the chunk's
 * start (loadAlign), so a buffer aligned to 8 bytes, as a Lua string's bytes are, always loads.
 *
 * @return Raises "truncated fixed buffer" or "misaligned fixed buffer".
 */
getaddr :: fn[T](S : ptr[mut LoadState], n : i32, T : type) -> Result[(mut T[]), Thrown] {
    count := cast[usize](cast[u32](n))
    block := getaddr_(S, count * size_of(T))?
    if count > 0 && cast[uintptr](block.data) % cast[uintptr](align_of(T)) != 0 {
        // Upstream: no check (see above)
        return .Error(error(S, "misaligned fixed buffer"))
    }
    return .Ok(lua_view[T](cast[rawptr](block.data), count))
}

/** Loads a value of type T as its bytes in memory (loadVar). */
loadVar :: fn[T](S : ptr[mut LoadState], T : type) -> Result[T, Thrown] {
    x : T[1]
    loadVector(S, x[..], 1)?
    return .Ok(x[0])
}

/**
 * The stream's next byte.
 *
 * @return The byte; raises "truncated chunk" at the stream's end, or what the reader raises.
 */
loadByte :: fn(S : ptr[mut LoadState]) -> Result[lu_byte, Thrown] {
    b := zgetc(S.Z)?
    if b == EOZ {
        return .Error(error(S, "truncated chunk"))
    }
    S.offset += 1
    return .Ok(cast[lu_byte](b))
}

/**
 * A varint as dumpVarint writes it (7 bits a byte, the most significant first, the high bit set but on the last).
 *
 * @param limit The largest value allowed, of the form 2^k - 1 (INT_MAX, MAX_SIZE, LUA_MAXUNSIGNED): the check before
 *     each shift then lets through exactly the values up to it.
 * @return Raises "integer overflow", "truncated chunk", or what the reader raises.
 */
loadVarint :: fn(S : ptr[mut LoadState], limit : lua_Unsigned) -> Result[lua_Unsigned, Thrown] {
    x : lua_Unsigned = 0
    b : lu_byte = 0
    lim := limit >> 7
    loop #at_least_once {
        b = loadByte(S)?
        if x > lim {
            return .Error(error(S, "integer overflow"))
        }
        x = (x << 7) | cast[lua_Unsigned](b & 0x7f)
    }
    while (b & 0x80) != 0
    return .Ok(x)
}

/** A size (a varint up to MAX_SIZE). */
loadSize :: fn(S : ptr[mut LoadState]) -> Result[usize, Thrown] {
    return .Ok(cast[usize](loadVarint(S, cast[lua_Unsigned](MAX_SIZE))?))
}

/** A count, line or pc: a varint up to INT_MAX, so never negative. */
loadInt :: fn(S : ptr[mut LoadState]) -> Result[i32, Thrown] {
    return .Ok(cast[i32](loadVarint(S, cast[lua_Unsigned](INT_MAX))?))
}

/** A float, its 8 bytes in memory. */
loadNumber :: fn(S : ptr[mut LoadState]) -> Result[lua_Number, Thrown] {
    return loadVar(S, lua_Number)
}

/** An integer as dumpInteger codes it: a varint of 2x for x >= 0, of -2x - 1 for x < 0. */
loadInteger :: fn(S : ptr[mut LoadState]) -> Result[lua_Integer, Thrown] {
    cx := loadVarint(S, LUA_MAXUNSIGNED)?
    // decode unsigned to signed
    if (cx & 1) != 0 {
        return .Ok(l_castU2S(~(cx >> 1)))
    }
    else {
        return .Ok(l_castU2S(cx >> 1))
    }
}

/*
 ** Load a nullable string into slot 'sl' from prototype 'p'. The
 ** assignment to the slot and the barrier must be performed before any
 ** possible GC activity, to anchor the string. (Both 'loadVector' and
 ** 'luaH_setint' can call the GC.)
 */
/**
 * Loads a string as dumpString writes it into slot sl of prototype p: one loaded before (by its index), null (index
 * 0, sl left as it is, null), or a new one, which is saved with the next index. A short one is interned; a long one
 * is a fixed external string over the buffer's bytes when the buffer is fixed, a copy otherwise.
 *
 * @param sl A field of p (its source, a local's or an upvalue's name), null before the call.
 * @return Raises "invalid string index" for an index not loaded before, "truncated chunk", "truncated fixed buffer",
 *     "integer overflow", or a memory error.
 */
loadString :: fn(
    S : ptr[mut LoadState],
    p : ptr[mut Proto],
    sl : ptr[mut Optional[ptr[mut TString]]]
) -> Result[void, Thrown] {
    L := S.L
    ts : ptr[mut TString]
    sv : TValue
    size := loadSize(S)?
    if size == 0 {
        // previously saved string?
        idx := loadVarint(S, LUA_MAXUNSIGNED)? // get its index
        stv : TValue
        if idx == 0 {
            // no string?
            lua_assert(sl^ is_none) // must be prefilled
            return .Ok
        }
        if novariant(cast[i32](luaH_getint(S.h, l_castU2S(idx), &stv))) != LUA_TSTRING {
            return .Error(error(S, "invalid string index"))
        }
        ts = tsvalue(&stv) // get its value
        sl^ = ts
        luaC_objbarrier(L, obj2gco(p), obj2gco(ts))
        return .Ok // do not save it again
    }
    size -= 1
    if size <= LUAI_MAXSHORTLEN {
        // short string?
        buff : u8[LUAI_MAXSHORTLEN + 1] // extra space for '\0'
        loadVector(S, buff[..], size + 1)? // load string into buffer
        ts = luaS_newlstr(L, string_of_bytes(buff[..]), size)? // create string
        sl^ = ts
        luaC_objbarrier(L, obj2gco(p), obj2gco(ts))
    }
    else if S.fixed != 0 {
        // for a fixed buffer, use a fixed string
        s := getaddr_(S, size + 1)? // get content address
        ts = luaS_newextlstr(L, string_of_bytes(s), size, null, null)?
        sl^ = ts
        luaC_objbarrier(L, obj2gco(p), obj2gco(ts))
    }
    else {
        // create internal copy
        ts = luaS_createlngstrobj(L, size)? // create string
        sl^ = ts
        luaC_objbarrier(L, obj2gco(p), obj2gco(ts))
        loadVector(S, ts.contents, size)? // load directly in final place
        /*
         * Upstream: the same loadVector takes the '\0' too, over the string's own; it's outside the contents view
         * here, so it's read on its own and dropped, and the string keeps the '\0' luaS_createlngstrobj wrote
         */
        ending : u8[1]
        loadVector(S, ending[..], 1)?
    }
    // add string to list of saved strings
    S.nstr += 1
    setsvalue(L, &sv, ts)
    luaH_setint(L, S.h, l_castU2S(S.nstr), &sv)?
    luaC_objbarrierback(L, obj2gco(S.h), obj2gco(ts))
    return .Ok
}

/**
 * Loads f's code: its count, the padding to an Instruction's alignment, and the instructions, in the fixed buffer or
 * a copy.
 */
loadCode :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    n := loadInt(S)?
    loadAlign(S, cast[u32](size_of(Instruction)))?
    if S.fixed != 0 {
        f.code = getaddr(S, n, Instruction)?
        f.sizecode = n
    }
    else {
        f.code = luaM_newvectorchecked(S.L, cast[usize](cast[u32](n)), Instruction)?
        f.sizecode = n
        loadVector(S, f.code, f.code.count)?
    }
    return .Ok
}

/**
 * Loads f's constants: their count, then each one's tag and value; strings through loadString.
 *
 * @return Raises "invalid constant" for a tag that isn't a constant's, "bad format for constant string" for a null
 *     string, or what loading raises.
 */
loadConstants :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    n := loadInt(S)?
    f.k = luaM_newvectorchecked(S.L, cast[usize](cast[u32](n)), TValue)?
    f.sizek = n
    for i in 0..<f.k.count {
        setnilvalue(&f.k[i])
    }
    for i in 0..<f.k.count {
        // Upstream: TValue *o = &f->k[i], set in each case; the value is made in o here, and stored once it's whole
        o : TValue
        t := loadByte(S)?
        // Upstream: a switch on the variant tags; an if-chain here (named constants can't be cases)
        if t == LUA_VNIL {
            setnilvalue(&o)
        }
        else if t == LUA_VFALSE {
            setbfvalue(&o)
        }
        else if t == LUA_VTRUE {
            setbtvalue(&o)
        }
        else if t == LUA_VNUMFLT {
            setfltvalue(&o, loadNumber(S)?)
        }
        else if t == LUA_VNUMINT {
            setivalue(&o, loadInteger(S)?)
        }
        else if t == LUA_VSHRSTR || t == LUA_VLNGSTR {
            lua_assert(f.source is_none)
            loadString(S, f, &f.source)? // use 'source' to anchor string
            ts := f.source or_else {
                return .Error(error(S, "bad format for constant string"))
            }
            setsvalue2n(S.L, &o, ts) // save it in the right place
        }
        else {
            return .Error(error(S, "invalid constant"))
        }
        // Bounds: loading can't change k, so i is still below its count
        if i >= f.k.count {
            abort_state("loadConstants: k changed under a load")
        }
        f.k[i] = o
        f.source = null // Upstream: in the string case only; null in the others already
    }
    return .Ok
}

/** Loads f's nested functions: their count, then each one whole (null till it's made, for the collector). */
loadProtos :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    n := loadInt(S)?
    f.p = luaM_newvectorchecked(S.L, cast[usize](cast[u32](n)), Optional[ptr[mut Proto]])?
    f.sizep = n
    for i in 0..<f.p.count {
        f.p[i] = null
    }
    for i in 0..<f.p.count {
        nested := luaF_newproto(S.L)?
        // Bounds: luaF_newproto can't change p, so i is still below its count
        if i >= f.p.count {
            abort_state("loadProtos: p changed under a new proto")
        }
        f.p[i] = nested
        luaC_objbarrier(S.L, obj2gco(f), obj2gco(nested))
        loadFunction(S, nested)?
    }
    return .Ok
}

/*
 ** Load the upvalues for a function. The names must be filled first,
 ** because the filling of the other fields can raise read errors and
 ** the creation of the error message can call an emergency collection;
 ** in that case all prototypes must be consistent for the GC.
 */
/** Loads f's upvalue descriptions: their count, then each one's instack, idx and kind bytes; names come later. */
loadUpvalues :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    n := loadInt(S)?
    f.upvalues = luaM_newvectorchecked(S.L, cast[usize](cast[u32](n)), Upvaldesc)?
    f.sizeupvalues = n
    for i in 0..<f.upvalues.count {
        // make array valid for GC
        f.upvalues[i].name = null
    }
    for i in 0..<f.upvalues.count {
        // following calls can raise errors
        instack := loadByte(S)?
        idx := loadByte(S)?
        kind := loadByte(S)?
        // Bounds: loadByte can't change upvalues, so i is still below its count
        if i >= f.upvalues.count {
            abort_state("loadUpvalues: upvalues changed under a load")
        }
        f.upvalues[i].instack = instack
        f.upvalues[i].idx = idx
        f.upvalues[i].kind = kind
    }
    return .Ok
}

/**
 * Loads f's debug information: line information and absolute line information (in the fixed buffer or copies),
 * locals with their names and ranges, and upvalue names (all f's upvalues, or none when the count is 0).
 */
loadDebug :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    n := loadInt(S)?
    if S.fixed != 0 {
        f.lineinfo = getaddr(S, n, ls_byte)?
        f.sizelineinfo = n
    }
    else {
        f.lineinfo = luaM_newvectorchecked(S.L, cast[usize](cast[u32](n)), ls_byte)?
        f.sizelineinfo = n
        loadVector(S, f.lineinfo, f.lineinfo.count)?
    }
    n = loadInt(S)?
    if n > 0 {
        loadAlign(S, cast[u32](size_of(i32)))?
        if S.fixed != 0 {
            f.abslineinfo = getaddr(S, n, AbsLineInfo)?
            f.sizeabslineinfo = n
        }
        else {
            f.abslineinfo = luaM_newvectorchecked(S.L, cast[usize](cast[u32](n)), AbsLineInfo)?
            f.sizeabslineinfo = n
            loadVector(S, f.abslineinfo, f.abslineinfo.count)?
        }
    }
    n = loadInt(S)?
    f.locvars = luaM_newvectorchecked(S.L, cast[usize](cast[u32](n)), LocVar)?
    f.sizelocvars = n
    for i in 0..<f.locvars.count {
        f.locvars[i].varname = null
    }
    for i in 0..<f.locvars.count {
        // Bounds: loading can't change locvars, so i is still below its count
        if i >= f.locvars.count {
            abort_state("loadDebug: locvars changed under a load")
        }
        slot := &f.locvars[i].varname
        loadString(S, f, slot)?
        startpc := loadInt(S)?
        endpc := loadInt(S)?
        // Bounds: loading can't change locvars, so i is still below its count
        if i >= f.locvars.count {
            abort_state("loadDebug: locvars changed under a load")
        }
        f.locvars[i].startpc = startpc
        f.locvars[i].endpc = endpc
    }
    n = loadInt(S)?
    if n != 0 {
        // does it have debug information?
        n = f.sizeupvalues // must be this many
    }
    for i in 0..<cast[usize](cast[u32](n)) {
        // Bounds: sizeupvalues is upvalues' count
        if i >= f.upvalues.count {
            abort_state("loadDebug: sizeupvalues past upvalues")
        }
        loadString(S, f, &f.upvalues[i].name)?
    }
    return .Ok
}

/**
 * Loads function f and its nested functions: its fields, code, constants, upvalues, protos, source and debug.
 *
 * Upstream: recurses for nested functions with no limit; here each level counts as a C call (luaE_incCstack, as the
 * parser's levels do), so a chunk nested past LUAI_MAXCCALLS raises "C stack overflow" rather than overflowing the
 * native stack. No chunk the parser makes nests that deep.
 */
loadFunction :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    luaE_incCstack(S.L)? // Upstream: an addition (see above)
    f.linedefined = loadInt(S)?
    f.lastlinedefined = loadInt(S)?
    f.numparams = loadByte(S)?
    // get only the meaningful flags
    f.flag = loadByte(S)? & ~cast[lu_byte](PF_FIXED)
    if S.fixed != 0 {
        f.flag |= PF_FIXED // signal that code is fixed
    }
    f.maxstacksize = loadByte(S)?
    loadCode(S, f)?
    loadConstants(S, f)?
    loadUpvalues(S, f)?
    loadProtos(S, f)?
    loadString(S, f, &f.source)?
    loadDebug(S, f)?
    S.L.nCcalls -= 1 // Upstream: an addition, luaE_incCstack's other half
    return .Ok
}

/**
 * Checks the stream's next bytes are s's.
 *
 * @param s At most 12 bytes.
 * @return Raises msg as a "bad binary format" error when they aren't, "truncated chunk" when the stream ends first.
 */
checkliteral :: fn(S : ptr[mut LoadState], s : u8[], msg : string) -> Result[void, Thrown] {
    buff : u8[12] // larger than both
    len := s.count // Upstream: strlen(s)
    loadVector(S, buff[..], len)?
    // Bounds: len is at most buff's count, as loadVector checked
    if len > buff.count {
        abort_state("checkliteral: a literal past the buffer")
    }
    for i in 0..<len {
        if s[i] != buff[i] {
            return .Error(error(S, msg))
        }
    }
    return .Ok
}

/**
 * Raises "<tname> <what> mismatch" as a "bad binary format" error.
 *
 * @return The raise, or a memory error making the message.
 */
numerror :: fn(S : ptr[mut LoadState], what : string, tname : string) -> Thrown {
    msg := ""
    match luaO_pushfstring(S.L, "%s %s mismatch", tname, what) {
        case Ok(pushed) => msg = pushed
        case Error(thrown) => return thrown
    }
    return error(S, msg)
}

/** Checks the stream's next byte is size, the size of tname's type here; raises "<tname> size mismatch" if not. */
checknumsize :: fn(S : ptr[mut LoadState], size : i32, tname : string) -> Result[void, Thrown] {
    if size != cast[i32](loadByte(S)?) {
        return .Error(numerror(S, "size", tname))
    }
    return .Ok
}

/** Raises "<tname> format mismatch" unless eq. */
checknumformat :: fn(S : ptr[mut LoadState], eq : bool, tname : string) -> Result[void, Thrown] {
    if !eq {
        return .Error(numerror(S, "format", tname))
    }
    return .Ok
}

/** Checks the stream's next bytes are a T's size and then value's bytes (checknum). */
checknum :: fn[T](S : ptr[mut LoadState], value : T, tname : string) -> Result[void, Thrown] {
    checknumsize(S, cast[i32](size_of(T)), tname)?
    i := loadVar(S, T)?
    return checknumformat(S, i == value, tname)
}

/**
 * Checks the header after its first byte: the signature, version, format, LUAC_DATA, and the int, Instruction,
 * lua_Integer and lua_Number sizes and values, raising upstream's message for the first that differs.
 */
checkHeader :: fn(S : ptr[mut LoadState]) -> Result[void, Thrown] {
    // skip 1st char (already read and checked)
    signature := string_bytes(LUA_SIGNATURE)
    // Bounds: LUA_SIGNATURE is "\x1bLua"
    if signature.count < 1 {
        abort_state("checkHeader: an empty signature")
    }
    checkliteral(S, signature[1..], "not a binary chunk")?
    if loadByte(S)? != LUAC_VERSION {
        return .Error(error(S, "version mismatch"))
    }
    if loadByte(S)? != LUAC_FORMAT {
        return .Error(error(S, "format mismatch"))
    }
    checkliteral(S, LUAC_DATA[..], "corrupted chunk")?
    checknum(S, cast[i32](LUAC_INT), "int")?
    checknum(S, cast[Instruction](LUAC_INST), "instruction")?
    checknum(S, cast[lua_Integer](LUAC_INT), "Lua integer")?
    checknum(S, LUAC_NUM, "Lua number")?
    return .Ok
}

/*
 ** Load precompiled chunk.
 */
/**
 * Loads the binary chunk Z holds (its first byte, LUA_SIGNATURE's, already read) as a closure, anchored in anchor
 * (f_parser's table, which also keeps the chunk's strings by index while it loads).
 *
 * @param name The chunk's name for messages, shortened as upstream's: without its '@' or '=', or "binary string" for
 *     a name that's the chunk itself.
 * @param fixed Not 0 when the chunk's bytes are in memory the host keeps, unchanged, while the function lives (mode
 *     "B"): its code, line information and long strings then point into that memory instead of being copied.
 * @return The closure, its upvalues not yet made; raises a LUA_ERRSYNTAX error "<name>: bad binary format (<why>)" for
 *     a malformed chunk, "C stack overflow" for one nested too deep, or a memory error.
 */
luaU_undump :: fn(
    L : ptr[mut lua_State],
    Z : ptr[mut ZIO],
    anchor : ptr[mut Table],
    name : string,
    fixed : i32
) -> Result[ptr[mut LClosure], Thrown] {
    shown := name
    if name.count > 0 && (name[0] == '@' || name[0] == '=') {
        shown = name[1..]
    }
    else if name.count > 0 && name[0] == LUA_SIGNATURE[0] {
        shown = "binary string"
    }
    S := LoadState.{
        L = L,
        Z = Z,
        name = shown,
        h = anchor,
        offset = 1, // fist byte was already read
        nstr = 0,
        fixed = cast[lu_byte](fixed),
    }
    checkHeader(&S)?
    S.h = anchor
    S.nstr = 0
    nupvalues := loadByte(&S)?
    cl := luaF_newLclosure(L, cast[i32](nupvalues))?
    luaD_anchorobj(L, anchor, obj2gco(cl))?
    p := luaF_newproto(L)?
    cl.p = p
    luaC_objbarrier(L, obj2gco(cl), obj2gco(p))
    loadFunction(&S, p)?
    if cast[i32](cl.nupvalues) != p.sizeupvalues {
        return .Error(error(&S, "corrupted chunk"))
    }
    // luai_verifycode(L, cl->p): empty, as upstream's default (see the top)
    return .Ok(cl)
}
