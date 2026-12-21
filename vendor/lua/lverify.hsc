package lua

/*
 * A bytecode verifier for binary chunks: no upstream file. Upstream's lundump.c has a hook for one, luai_verifycode,
 * empty by default; this is the port's, which lundump runs on every function it loads (lundump.hsc's header says what
 * that guarantees).
 *
 * The VM takes much on trust from the bytecode: that each opcode is one, each operand is in its own format and range,
 * that a constant GETFIELD reads is a short string, that OP_EXTRAARG follows the instruction that reads it, that a
 * function's flags say how its arguments were laid out... Upstream's code generator (lcode.c, luaK_finish) keeps each
 * of these; the VM checks some of them only by lua_assert, which `--setting=lua_assert=off` drops, and C's release
 * build none of them. luaU_verify checks every one of them the bytecode alone decides, before the VM sees the code,
 * so that what passes is code the VM runs with no check of its own but the `// Bounds:` ones every build keeps. What
 * the bytecode doesn't decide, a register's type at run time (debug.setlocal and hooks change any register), the VM
 * checks where it reads one (lvm.hsc and ltm.hsc, each such check marked `// Upstream`).
 *
 * The rules are luaK_finish's output, as tight as it is (so a chunk luac makes always passes, and a hand-made one
 * passes only when it reads as one luac could have made, as far as memory is concerned):
 * - each opcode is below NUM_OPCODES;
 * - each register an instruction names, and each one it reaches past it (LOADNIL's A + B, CALL's A + B - 1 and its
 *   results' A + C - 2, CONCAT's A + B - 1, SELF's A + 1, the for loops' A + 2, A + 3 and A + 5, TFORCALL's results,
 *   SETLIST's A + vB, VARARG's results), is below maxstacksize; numparams too, and the vararg parameter after them;
 * - each constant index is below sizek, each upvalue index below sizeupvalues, CLOSURE's Bx below sizep, and each
 *   nested function's upvalue descriptions name a register below maxstacksize (instack) or an upvalue of this function;
 * - the constant GETTABUP, GETFIELD, SELF, SETTABUP and SETFIELD index with is a short string; the one ADDK to IDIVK
 *   reads a number, BANDK to BXORK an integer; ERRNNIL's (Bx - 1, when Bx isn't 0) a constant;
 * - each jump (JMP, the for loops' Bx, a test's skip, LFALSESKIP's) lands inside the code, not on an OP_EXTRAARG nor
 *   on an instruction that uses the top the one before it set (luaP_isIT): only the one before may set it;
 * - each instruction that uses the top (luaP_isIT) follows one that sets it (luaP_isOT), and the reverse, as
 *   luaK_finish asserts; one with B 0 (vB 0 for SETLIST) starts at or below the values the one before left
 *   (CALL, TAILCALL and SETLIST below them, RETURN at or below), so the count it takes from the top isn't negative;
 * - a test (EQ to TESTSET) is followed by a JMP; an arithmetic opcode by its MMBIN (MMBIN after ADD to SHR, MMBINI
 *   after ADDI, SHLI and SHRI, MMBINK after ADDK to BXORK), and an MMBIN only after one, its event from TM_ADD to
 *   TM_SHR; TFORPREP jumps to a TFORCALL of its A, and TFORCALL is followed by the TFORLOOP of its A;
 * - OP_EXTRAARG only right after LOADKX, NEWTABLE or a SETLIST with k, which always skip it; LOADKX and NEWTABLE are
 *   always followed by one; NEWTABLE's vB is at most 32, and its extra argument isn't 0 when k is set; CONCAT joins
 *   at least 2 values;
 * - the flags are PF_VAHID, PF_VATAB or neither (PF_FIXED is the loader's); a vararg function (either flag) starts
 *   with OP_VARARGPREP, and OP_VARARGPREP is nowhere else; VARARG and GETVARG only in a vararg function, GETVARG only
 *   with PF_VAHID (luaK_finish makes it a GETTABLE with PF_VATAB), VARARG's k set exactly with PF_VATAB;
 * - RETURN's and TAILCALL's C is numparams + 1 with PF_VAHID and 0 otherwise; with PF_VAHID, and in a function that
 *   needs closing (a TBC, a TFORPREP, or a nested function capturing one of its registers), every return is a RETURN
 *   or TAILCALL, and with closing, their k is set;
 * - the code is not empty and ends with a return (RETURN, RETURN0 or RETURN1), so no instruction runs off its end;
 * - line information is absent or one entry per instruction, and absolute line information's pcs are inside the code
 *   and increasing; an instruction's entry is ABSLINEINFO exactly at an absolute entry's pc (goodlineinfo), so
 *   luaG_getfuncline's walk from a base line never meets one. (How far apart absolute entries are isn't checked:
 *   ldebug's getbaseline starts from the first entry when its estimate isn't at or before pc.)
 *
 * Each check is constant time but for the nested functions' upvalue descriptions and the line information (one pass
 * over each), so the verifier is linear in the chunk's size.
 *
 * Not checked, as nothing reaches memory through them: what the code computes (a register read before it's written
 * holds a value left from an earlier frame, which the collector keeps valid), locals' startpc and endpc, the lines
 * line information gives, upvalues' kinds and names, which of a nested function's upvalues a CLOSURE's proto was made
 * for (each is made from its own descriptions), and whether a jump's target is the start of a statement. Nor the
 * order of to-be-closed variables along the flow (a TBC at or below one still open, a call or tail call over one):
 * the VM checks those where it marks a variable or makes a call (lfunc.hsc's luaF_newtbcupval, ldo.hsc's precallC,
 * lvm.hsc's OP_TAILCALL; a Lua function's frame over one just writes over it).
 */

/** Instruction i's opcode, unchecked: its low 7 bits, 0 to 127 (GET_OPCODE asserts it's below NUM_OPCODES). */
rawopcode :: fn(i : Instruction) -> u32 {
    return (i >> POS_OP) & MASK1(SIZE_OP, 0)
}

/** Whether instruction i's opcode is op; i may hold any opcode bits. */
isop :: fn(i : Instruction, op : OpCode) -> bool {
    return rawopcode(i) == cast[u32](op)
}

/** Whether instruction i is a return: OP_RETURN, OP_RETURN0 or OP_RETURN1. */
isreturn :: fn(i : Instruction) -> bool {
    return isop(i, .OP_RETURN) || isop(i, .OP_RETURN0) || isop(i, .OP_RETURN1)
}

/**
 * Whether a jump may land at pc in code: an instruction there, with an opcode, neither an OP_EXTRAARG nor one that
 * uses the top the instruction before it set (luaP_isIT; only that one may set it).
 *
 * @param pc Any value; one outside the code isn't a target.
 */
goodtarget :: fn(code : Instruction[], pc : i64) -> bool {
    if pc < 0 || pc >= cast[i64](code.count) {
        return false
    }
    i := code[cast[usize](pc)]
    if rawopcode(i) >= cast[u32](NUM_OPCODES) {
        return false
    }
    return !isop(i, .OP_EXTRAARG) && !luaP_isIT(i)
}

/**
 * Whether f's line information reads as lcode's savelineinfo writes it, as far as luaG_getfuncline's walk is
 * concerned: an instruction's relative entry is ABSLINEINFO exactly where an absolute entry has its pc. (luac writes
 * it so whatever its MAXIWTHABS; how far apart the absolute entries are, ldebug's getbaseline copes with.)
 *
 * @param f A function whose lineinfo holds one entry for each of its instructions (not empty) and whose absolute
 *     entries' pcs are increasing and inside the code, as luaU_verify checks first.
 */
goodlineinfo :: fn(f : ptr[Proto]) -> bool {
    abs : AbsLineInfo[] = f.abslineinfo
    a : usize = 0
    for pc in 0..<f.lineinfo.count {
        atentry := a < abs.count && cast[i64](abs[a].pc) == cast[i64](pc)
        if (f.lineinfo[pc] == ABSLINEINFO) != atentry {
            return false
        }
        if atentry {
            a += 1
        }
    }
    return true
}

/**
 * Checks function f, as loaded, against the rules above; its nested functions must have been checked already (the
 * loader checks each as it finishes loading it, innermost first).
 *
 * @param at Set to the index (from 0) of the instruction that fails, or -1 when f passes or what fails isn't one
 *     instruction.
 * @return null when f passes; else why not, a short phrase for lundump's "bad binary format (...)".
 */
luaU_verify :: fn(f : ptr[Proto], at : ptr[mut i32]) -> string? {
    at^ = -1
    code : Instruction[] = f.code
    n := cast[i64](code.count)
    ms := cast[i32](f.maxstacksize)
    np := cast[i32](f.numparams)
    nk := cast[i64](f.k.count)
    nup := cast[i64](f.upvalues.count)
    flags := f.flag & ~cast[lu_byte](PF_FIXED)
    if (flags & ~cast[lu_byte](PF_VAHID | PF_VATAB)) != 0 || flags == cast[lu_byte](PF_VAHID | PF_VATAB) {
        return "invalid function flags"
    }
    vararg := flags != 0
    hidden := (flags & cast[lu_byte](PF_VAHID)) != 0
    vatab := (flags & cast[lu_byte](PF_VATAB)) != 0
    if np + (if vararg { 1 } else { 0 }) > ms {
        return "too many parameters"
    }
    if n == 0 {
        return "function without code"
    }
    if !isreturn(code[cast[usize](n - 1)]) {
        return "function without a final return"
    }
    if vararg != isop(code[0], .OP_VARARGPREP) {
        return "misplaced VARARGPREP"
    }
    if f.lineinfo.count != 0 && cast[i64](f.lineinfo.count) != n {
        return "bad line information"
    }
    lastabs : i64 = -1
    for a in 0..<f.abslineinfo.count {
        apc := cast[i64](f.abslineinfo[a].pc)
        if apc <= lastabs || apc >= n {
            return "bad line information"
        }
        lastabs = apc
    }
    if f.lineinfo.count != 0 && !goodlineinfo(f) {
        return "bad line information"
    }
    // nested functions' upvalues, and whether a register of f is captured (f needs closing)
    needclose := false
    for j in 0..<f.p.count {
        nested := f.p[j] or_else {
            return "missing nested function"
        }
        for u in 0..<nested.upvalues.count {
            uv := nested.upvalues[u]
            if uv.instack != 0 {
                if cast[i32](uv.idx) >= ms {
                    return "upvalue register out of range"
                }
                needclose = true
            }
            else if cast[i64](uv.idx) >= nup {
                return "upvalue index out of range"
            }
        }
    }
    unclosed := false // a return that doesn't close (RETURN0, RETURN1, or k clear)
    for pc in 0..<code.count {
        at^ = cast[i32](pc)
        i := code[pc]
        here := cast[i64](pc)
        if rawopcode(i) >= cast[u32](NUM_OPCODES) {
            return "invalid opcode"
        }
        op := GET_OPCODE(i)
        // the top: an instruction that uses it follows exactly one that sets it (luaK_finish's assertion)
        if pc == 0 {
            if luaP_isIT(i) && op != .OP_VARARGPREP {
                return "bad use of the top"
            }
        }
        else if luaP_isOT(code[pc - 1]) != luaP_isIT(i) {
            return "bad use of the top"
        }
        // the operands; a is A, in every format that has it (all but iAx and isJ)
        a := GETARG_A(i)
        switch op {
            case .OP_MOVE, .OP_GETTABLE, .OP_GETI, .OP_UNM, .OP_BNOT, .OP_NOT, .OP_LEN, .OP_TESTSET, .OP_EQ, .OP_LT,
                .OP_LE, .OP_ADD, .OP_SUB, .OP_MUL, .OP_MOD, .OP_POW, .OP_DIV, .OP_IDIV, .OP_BAND, .OP_BOR, .OP_BXOR,
                .OP_SHL, .OP_SHR, .OP_ADDI, .OP_SHLI, .OP_SHRI, .OP_MMBIN: {
                if a >= ms || GETARG_B(i) >= ms {
                    return "register out of range"
                }
                if (op == .OP_GETTABLE || (OpCode.OP_ADD <= op && op <= OpCode.OP_SHR)) && GETARG_C(i) >= ms {
                    return "register out of range"
                }
            }
            case .OP_LOADI, .OP_LOADF, .OP_LOADFALSE, .OP_LOADTRUE, .OP_TBC, .OP_TEST, .OP_EQI, .OP_LTI, .OP_LEI,
                .OP_GTI, .OP_GEI, .OP_RETURN1, .OP_MMBINI: {
                if a >= ms {
                    return "register out of range"
                }
            }
            case .OP_CLOSURE: {
                if a >= ms {
                    return "register out of range"
                }
                if cast[i64](GETARG_Bx(i)) >= cast[i64](f.p.count) {
                    return "function index out of range"
                }
            }
            case .OP_LFALSESKIP: {
                if a >= ms {
                    return "register out of range"
                }
                if !goodtarget(code, here + 2) {
                    return "bad jump"
                }
            }
            case .OP_LOADK: {
                if a >= ms {
                    return "register out of range"
                }
                if cast[i64](GETARG_Bx(i)) >= nk {
                    return "constant index out of range"
                }
            }
            case .OP_LOADKX: {
                if a >= ms {
                    return "register out of range"
                }
                if here + 1 >= n || !isop(code[pc + 1], .OP_EXTRAARG) {
                    return "missing EXTRAARG"
                }
                if cast[i64](GETARG_Ax(code[pc + 1])) >= nk {
                    return "constant index out of range"
                }
            }
            case .OP_LOADNIL: {
                if a + GETARG_B(i) >= ms {
                    return "register out of range"
                }
            }
            case .OP_GETUPVAL, .OP_SETUPVAL: {
                if a >= ms {
                    return "register out of range"
                }
                if cast[i64](GETARG_B(i)) >= nup {
                    return "upvalue index out of range"
                }
            }
            case .OP_GETTABUP: {
                if a >= ms {
                    return "register out of range"
                }
                if cast[i64](GETARG_B(i)) >= nup {
                    return "upvalue index out of range"
                }
                if !kshortstring(f, GETARG_C(i)) {
                    return "constant not a short string"
                }
            }
            case .OP_GETFIELD, .OP_SELF: {
                if a >= ms || GETARG_B(i) >= ms || (op == .OP_SELF && a + 1 >= ms) {
                    return "register out of range"
                }
                if !kshortstring(f, GETARG_C(i)) {
                    return "constant not a short string"
                }
            }
            case .OP_SETTABUP, .OP_SETTABLE, .OP_SETI, .OP_SETFIELD: {
                if op == .OP_SETTABUP {
                    if cast[i64](a) >= nup {
                        return "upvalue index out of range"
                    }
                }
                else if a >= ms {
                    return "register out of range"
                }
                if op == .OP_SETTABLE && GETARG_B(i) >= ms {
                    return "register out of range"
                }
                if (op == .OP_SETTABUP || op == .OP_SETFIELD) && !kshortstring(f, GETARG_B(i)) {
                    return "constant not a short string"
                }
                // RK(C)
                if GETARG_k(i) != 0 {
                    if cast[i64](GETARG_C(i)) >= nk {
                        return "constant index out of range"
                    }
                }
                else if GETARG_C(i) >= ms {
                    return "register out of range"
                }
            }
            case .OP_NEWTABLE: {
                if a >= ms {
                    return "register out of range"
                }
                if GETARG_vB(i) > 32 {
                    return "table size out of range"
                }
                if here + 1 >= n || !isop(code[pc + 1], .OP_EXTRAARG) {
                    return "missing EXTRAARG"
                }
                if GETARG_k(i) != 0 && GETARG_Ax(code[pc + 1]) == 0 {
                    return "table size out of range"
                }
            }
            case .OP_ADDK, .OP_SUBK, .OP_MULK, .OP_MODK, .OP_POWK, .OP_DIVK, .OP_IDIVK, .OP_BANDK, .OP_BORK,
                .OP_BXORK: {
                if a >= ms || GETARG_B(i) >= ms {
                    return "register out of range"
                }
                c := GETARG_C(i)
                if cast[i64](c) >= nk {
                    return "constant index out of range"
                }
                kc := &f.k[cast[usize](c)]
                if (op >= OpCode.OP_BANDK && !ttisinteger(kc)) || !ttisnumber(kc) {
                    return "constant of the wrong type"
                }
            }
            case .OP_MMBINK: {
                if a >= ms {
                    return "register out of range"
                }
                if cast[i64](GETARG_B(i)) >= nk {
                    return "constant index out of range"
                }
            }
            case .OP_CONCAT: {
                b := GETARG_B(i)
                if b < 2 || a + b > ms {
                    return "register out of range"
                }
            }
            case .OP_CLOSE: {
                if a >= ms {
                    return "register out of range"
                }
            }
            case .OP_JMP: {
                if !goodtarget(code, here + 1 + cast[i64](GETARG_sJ(i))) {
                    return "bad jump"
                }
            }
            case .OP_EQK: {
                if a >= ms {
                    return "register out of range"
                }
                if cast[i64](GETARG_B(i)) >= nk {
                    return "constant index out of range"
                }
            }
            case .OP_CALL, .OP_TAILCALL, .OP_RETURN: {
                b := GETARG_B(i)
                c := GETARG_C(i)
                if op == .OP_CALL {
                    if a >= ms || a + b > ms || (c > 0 && a + c - 1 > ms) {
                        return "register out of range"
                    }
                }
                else {
                    // TAILCALL's A is the function, RETURN's the first result
                    if (op == .OP_TAILCALL && a >= ms) || a > ms || (b > 0 && a + b - 1 > ms) {
                        return "register out of range"
                    }
                    if c != (if hidden { np + 1 } else { 0 }) {
                        return "bad vararg return"
                    }
                    if GETARG_k(i) == 0 {
                        unclosed = true
                    }
                }
            }
            case .OP_RETURN0: {
                if a > ms {
                    return "register out of range"
                }
                if hidden {
                    return "bad vararg return"
                }
                unclosed = true
            }
            case .OP_FORLOOP, .OP_FORPREP, .OP_TFORPREP, .OP_TFORLOOP: {
                if a + (if op == .OP_FORLOOP || op == .OP_FORPREP { 2 } else { 3 }) >= ms {
                    return "register out of range"
                }
                bx := cast[i64](GETARG_Bx(i))
                target := if op == .OP_FORLOOP || op == .OP_TFORLOOP {
                    here + 1 - bx
                }
                else if op == .OP_FORPREP {
                    here + 2 + bx
                }
                else {
                    here + 1 + bx
                }
                if !goodtarget(code, target) {
                    return "bad jump"
                }
                if op == .OP_TFORPREP {
                    // it runs on into the TFORCALL and the TFORLOOP there
                    t := cast[usize](target) // inside the code, as goodtarget found
                    if t >= code.count || !isop(code[t], .OP_TFORCALL) || GETARG_A(code[t]) != a {
                        return "bad generic for"
                    }
                    needclose = true
                }
            }
            case .OP_TFORCALL: {
                if a + 5 >= ms || a + 3 + GETARG_C(i) > ms {
                    return "register out of range"
                }
                if here + 1 >= n || !isop(code[pc + 1], .OP_TFORLOOP) || GETARG_A(code[pc + 1]) != a {
                    return "bad generic for"
                }
            }
            case .OP_SETLIST: {
                if a + GETARG_vB(i) >= ms {
                    return "register out of range"
                }
                if GETARG_k(i) != 0 && (here + 1 >= n || !isop(code[pc + 1], .OP_EXTRAARG)) {
                    return "missing EXTRAARG"
                }
            }
            case .OP_VARARG: {
                c := GETARG_C(i)
                if a >= ms || GETARG_B(i) >= ms || (c > 0 && a + c - 1 > ms) {
                    return "register out of range"
                }
                if !vararg || (GETARG_k(i) != 0) != vatab {
                    return "bad vararg access"
                }
            }
            case .OP_GETVARG: {
                if a >= ms || GETARG_B(i) >= ms || GETARG_C(i) >= ms {
                    return "register out of range"
                }
                if !hidden {
                    return "bad vararg access"
                }
            }
            case .OP_ERRNNIL: {
                if a >= ms {
                    return "register out of range"
                }
                if cast[i64](GETARG_Bx(i)) > nk {
                    return "constant index out of range"
                }
            }
            case .OP_VARARGPREP: {
                if pc != 0 {
                    return "misplaced VARARGPREP"
                }
            }
            case .OP_EXTRAARG: {
                prev : Instruction = if pc > 0 { code[pc - 1] } else { 0 }
                if pc == 0
                    || !(isop(prev, .OP_LOADKX)
                        || isop(prev, .OP_NEWTABLE)
                        || (isop(prev, .OP_SETLIST) && GETARG_k(prev) != 0)) {
                    return "misplaced EXTRAARG"
                }
            }
        }
        if op == .OP_TBC {
            needclose = true
        }
        if op == .OP_RETURN1 {
            if hidden {
                return "bad vararg return"
            }
            unclosed = true
        }
        // what follows: a test's jump, an arithmetic opcode's MMBIN
        if testTMode(op) && (here + 1 >= n || !isop(code[pc + 1], .OP_JMP)) {
            return "test without a jump"
        }
        mm : OpCode = .OP_MOVE // the MMBIN op must be followed by (OP_MOVE: none)
        if OpCode.OP_ADD <= op && op <= OpCode.OP_SHR {
            mm = .OP_MMBIN
        }
        else if op == .OP_ADDI || op == .OP_SHLI || op == .OP_SHRI {
            mm = .OP_MMBINI
        }
        else if OpCode.OP_ADDK <= op && op <= OpCode.OP_BXORK {
            mm = .OP_MMBINK
        }
        if mm != .OP_MOVE && (here + 1 >= n || !isop(code[pc + 1], mm)) {
            return "arithmetic without its MMBIN"
        }
        if testMMMode(op) {
            event := GETARG_C(i)
            if event < cast[i32](TMS.TM_ADD) || event > cast[i32](TMS.TM_SHR) {
                return "bad metamethod event"
            }
            prev : Instruction = if pc > 0 { code[pc - 1] } else { 0 }
            pop := rawopcode(prev)
            good := false
            if op == .OP_MMBIN {
                good = cast[u32](OpCode.OP_ADD) <= pop && pop <= cast[u32](OpCode.OP_SHR)
            }
            else if op == .OP_MMBINI {
                good = isop(prev, .OP_ADDI) || isop(prev, .OP_SHLI) || isop(prev, .OP_SHRI)
            }
            else {
                good = cast[u32](OpCode.OP_ADDK) <= pop && pop <= cast[u32](OpCode.OP_BXORK)
            }
            if pc == 0 || !good {
                return "MMBIN without its arithmetic"
            }
        }
        // the top a B of 0 takes: at or past the instruction's start, so its count isn't negative
        if pc > 0 && luaP_isIT(i) && op != .OP_VARARGPREP {
            preva := GETARG_A(code[pc - 1])
            if (op == .OP_RETURN && preva < a) || (op != .OP_RETURN && preva <= a) {
                return "bad use of the top"
            }
        }
    }
    at^ = -1
    if needclose && unclosed {
        return "return without closing"
    }
    return null
}

/** Whether constant idx of f is a short string; false for an index past its constants. */
kshortstring :: fn(f : ptr[Proto], idx : i32) -> bool {
    if idx < 0 || cast[usize](idx) >= f.k.count {
        return false
    }
    return ttisshrstring(&f.k[cast[usize](idx)])
}
