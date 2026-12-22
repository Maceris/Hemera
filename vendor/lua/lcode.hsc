package lua

import math from "std:math"

/*
 * lcode.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Code generator for Lua
 */

/** Whether all of lcode.c is ported. */
LCODE_PORTED :: true

BinOpr :: enum #backed_by(u8) {
    OPR_ADD,
    OPR_SUB,
    OPR_MUL,
    OPR_MOD,
    OPR_POW,
    OPR_DIV,
    OPR_IDIV,
    OPR_BAND,
    OPR_BOR,
    OPR_BXOR,
    OPR_SHL,
    OPR_SHR,
    OPR_CONCAT,
    OPR_EQ,
    OPR_LT,
    OPR_LE,
    OPR_NE,
    OPR_GT,
    OPR_GE,
    OPR_AND,
    OPR_OR,
    OPR_NOBINOPR,
}

UnOpr :: enum #backed_by(u8) {
    OPR_MINUS,
    OPR_BNOT,
    OPR_NOT,
    OPR_LEN,
    OPR_NOUNOPR,
}

// lcode.h's constants
NO_JUMP :: -1

/** Whether opr is an arithmetic or bitwise operator, which constant folding may fold (ADD to SHR). */
foldbinop :: fn(op : BinOpr) -> bool {
    return op <= .OPR_SHR
}

/** Emits an iABC instruction with k 0 (luaK_codeABCk); gives its position. */
luaK_codeABC :: fn(fs : ptr[mut FuncState], o : OpCode, a : i32, b : i32, c : i32) -> Result[i32, Thrown] {
    return luaK_codeABCk(fs, o, a, b, c, 0)
}

/**
 * The instruction e's info names, a position in fs's code: e must be VRELOC, VCALL, VVARARG or another kind whose info
 * is an instruction's position.
 *
 * @return A pointer into fs.f's code, good until the code grows (the next instruction coded).
 */
getinstruction :: fn(fs : ptr[mut FuncState], e : ptr[expdesc]) -> ptr[mut Instruction] {
    return codeat(fs, e.u.info)
}

/** Makes e, a VCALL or VVARARG, give all its results (luaK_setreturns with LUA_MULTRET). */
luaK_setmultret :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    return luaK_setreturns(fs, e, LUA_MULTRET)
}

/** Emits a jump to t, a position already coded (at most fs.pc). */
luaK_jumpto :: fn(fs : ptr[mut FuncState], t : i32) -> Result[void, Thrown] {
    return luaK_patchlist(fs, luaK_jump(fs)?, t)
}

/** The Proto fs codes (upstream's fs->f), which open_func sets. */
fsproto :: fn(fs : ptr[FuncState]) -> ptr[mut Proto] {
    return bit_cast[ptr[mut Proto]](fs.f)
}

/** The thread fs's parse runs on (upstream's fs->ls->L). */
fsthread :: fn(fs : ptr[FuncState]) -> ptr[mut lua_State] {
    return bit_cast[ptr[mut lua_State]](fsls(fs).L)
}

/*
 * The port's own: upstream indexes fs->f's arrays with ints it knows are in range; these say so where the bounds
 * checks can't see it (README, Writing the Code).
 */

/** Instruction pc of fs.f's code (upstream's &fs->f->code[pc]): a pointer good until the code grows. */
codeat :: fn(fs : ptr[FuncState], pc : i32) -> ptr[mut Instruction] {
    code := fsproto(fs).code
    if pc < 0 || cast[usize](pc) >= code.count {
        abort_state("an instruction past the code's end") // Bounds: positions are below fs.pc, within sizecode
    }
    return &code[cast[usize](pc)]
}

/** Constant k of fs.f (upstream's &fs->f->k[k]): a pointer good until the constants grow. */
kat :: fn(fs : ptr[FuncState], k : i32) -> ptr[mut TValue] {
    constants := fsproto(fs).k
    if k < 0 || cast[usize](k) >= constants.count {
        abort_state("a constant past the constants' end") // Bounds: indices are below sizek
    }
    return &constants[cast[usize](k)]
}

/* (note that expressions VJMP also have jumps.) */

/** Whether e has jump lists: its true and false lists differ (hasjumps). A VJMP always has. */
hasjumps :: fn(e : ptr[expdesc]) -> bool {
    return e.t != e.f
}

/* semantic error */
/**
 * Raises a syntax error at the last token used, without upstream's "near <token>": fmt with args, as
 * luaO_pushvfstring formats them.
 *
 * @return The raise: LUA_ERRSYNTAX, or LUA_ERRMEM when formatting the message runs out of memory.
 */
luaK_semerror :: fn(ls : ptr[mut LexState], fmt : string, args : any...) -> Thrown {
    L := bit_cast[ptr[mut lua_State]](ls.L)
    // Upstream: lobject.h's pushvfstring macro
    msg := ""
    match luaO_pushvfstring(L, fmt, args) {
        case Ok(pushed) => {
            msg = pushed or_else {
                return luaD_throw(L, LUA_ERRMEM)
            }
        }
        case Error(thrown) => return thrown
    }
    ls.t.token = 0 // remove "near <token>" from final message
    ls.linenumber = ls.lastline // back to line of last used token
    return luaX_syntaxerror(ls, msg)
}

/*
 ** If expression is a numeric constant, fills 'v' with its value
 ** and returns 1. Otherwise, returns 0.
 */
/**
 * Whether e is a numeral, a VKINT or VKFLT with no jumps.
 *
 * @param v Where its value goes, when it's one; null to only ask.
 * @return 1 if it is, 0 if not.
 */
tonumeral :: fn(e : ptr[expdesc], v : ptr[mut TValue]?) -> i32 {
    if hasjumps(e) {
        return 0 // not a numeral
    }
    switch e.k {
        case .VKINT:
            if v is_some {
                setivalue(bit_cast[ptr[mut TValue]](v), e.u.ival)
            }
            return 1
        case .VKFLT:
            if v is_some {
                setfltvalue(bit_cast[ptr[mut TValue]](v), e.u.nval)
            }
            return 1
        case _: return 0
    }
}

/*
 ** Get the constant value from a constant expression
 */
/** The value of e, a VCONST: its variable's compile-time constant, in the parse's actvar array. */
const2val :: fn(fs : ptr[mut FuncState], e : ptr[expdesc]) -> ptr[mut TValue] {
    lua_assert(e.k == .VCONST)
    dyd := bit_cast[ptr[mut Dyndata]](fsls(fs).dyd)
    if e.u.info < 0 || cast[usize](e.u.info) >= dyd.actvar.arr.count {
        abort_state("a VCONST past the active variables") // Bounds: a VCONST's info is its variable's index
    }
    return &dyd.actvar.arr[cast[usize](e.u.info)].k
}

/*
 ** If expression is a constant, fills 'v' with its value
 ** and returns 1. Otherwise, returns 0.
 */
/**
 * Whether e is a constant with no jumps: nil, a boolean, a numeral, a string or a <const> variable's value.
 *
 * @param v Where its value goes; untouched when it isn't one.
 * @return 1 if it is, 0 if not.
 */
luaK_exp2const :: fn(fs : ptr[mut FuncState], e : ptr[expdesc], v : ptr[mut TValue]) -> i32 {
    if hasjumps(e) {
        return 0 // not a constant
    }
    switch e.k {
        case .VFALSE:
            setbfvalue(v)
            return 1
        case .VTRUE:
            setbtvalue(v)
            return 1
        case .VNIL:
            setnilvalue(v)
            return 1
        case .VKSTR:
            setsvalue(fsthread(fs), v, bit_cast[ptr[mut TString]](e.u.strval))
            return 1
        case .VCONST:
            setobj(fsthread(fs), v, const2val(fs, e))
            return 1
        case _: return tonumeral(e, v)
    }
}

/*
 ** Return the previous instruction of the current code. If there
 ** may be a jump target between the current instruction and the
 ** previous one, return an invalid instruction (to avoid wrong
 ** optimizations).
 */
/**
 * The last instruction coded, when nothing may jump between it and the next.
 *
 * @return A pointer into fs.f's code; null when a jump target may follow it, or there's none.
 */
/*
 * Upstream: points at a static ~0 instruction for none, whose opcode (127) is no opcode, which GET_OPCODE asserts
 * against: null here
 */
previousinstruction :: fn(fs : ptr[mut FuncState]) -> ptr[mut Instruction]? {
    if fs.pc > fs.lasttarget {
        return codeat(fs, fs.pc - 1) // previous instruction
    }
    else {
        return null
    }
}

/*
 ** Create a OP_LOADNIL instruction, but try to optimize: if the previous
 ** instruction is also OP_LOADNIL and ranges are compatible, adjust
 ** range of previous instruction instead of emitting a new one. (For
 ** instance, 'local a; local b' will generate a single opcode.)
 */
/** Sets registers from to from + n - 1 to nil; n at least 1. */
luaK_nil :: fn(fs : ptr[mut FuncState], from : i32, n : i32) -> Result[void, Thrown] {
    first := from // Upstream: from itself, a parameter here
    l := first + n - 1 // last register to set nil
    if previousinstruction(fs) is_some {
        previous := bit_cast[ptr[mut Instruction]](previousinstruction(fs))
        if GET_OPCODE(previous^) == .OP_LOADNIL {
            // previous is LOADNIL?
            pfrom := GETARG_A(previous^) // get previous range
            pl := pfrom + GETARG_B(previous^)
            if (pfrom <= first && first <= pl + 1) || (first <= pfrom && pfrom <= l + 1) {
                // can connect both?
                if pfrom < first {
                    first = pfrom // from = min(from, pfrom)
                }
                if pl > l {
                    l = pl // l = max(l, pl)
                }
                SETARG_A(previous, first)
                SETARG_B(previous, l - first)
                return .Ok
            } // else go through
        }
    }
    _ = luaK_codeABC(fs, .OP_LOADNIL, first, n - 1, 0)? // else no optimization
    return .Ok
}

/*
 ** Gets the destination address of a jump instruction. Used to traverse
 ** a list of jumps.
 */
/** The position the jump at pc goes to, or NO_JUMP for the end of a jump list (a jump to itself). */
getjump :: fn(fs : ptr[mut FuncState], pc : i32) -> i32 {
    offset := GETARG_sJ(codeat(fs, pc)^)
    if offset == NO_JUMP {
        // point to itself represents end of list
        return NO_JUMP // end of list
    }
    else {
        return (pc + 1) + offset // turn offset into absolute position
    }
}

/*
 ** Fix jump instruction at position 'pc' to jump to 'dest'.
 ** (Jump addresses are relative in Lua)
 */
/**
 * Makes the OP_JMP at pc go to dest, a position (not NO_JUMP).
 *
 * @return Raises "control structure too long" when the distance doesn't fit sJ.
 */
fixjump :: fn(fs : ptr[mut FuncState], pc : i32, dest : i32) -> Result[void, Thrown] {
    jmp := codeat(fs, pc)
    offset := dest - (pc + 1)
    lua_assert(dest != NO_JUMP)
    if !(-OFFSET_sJ <= offset && offset <= MAXARG_sJ - OFFSET_sJ) {
        return .Error(luaX_syntaxerror(fsls(fs), "control structure too long"))
    }
    lua_assert(GET_OPCODE(jmp^) == .OP_JMP)
    SETARG_sJ(jmp, offset)
    return .Ok
}

/*
 ** Concatenate jump-list 'l2' into jump-list 'l1'
 */
/** Appends jump list l2 to *l1 (either may be NO_JUMP), linking l1's last jump to l2's first. */
luaK_concat :: fn(fs : ptr[mut FuncState], l1 : ptr[mut i32], l2 : i32) -> Result[void, Thrown] {
    if l2 == NO_JUMP {
        return .Ok // nothing to concatenate?
    }
    else if l1^ == NO_JUMP {
        // no original list?
        l1^ = l2 // 'l1' points to 'l2'
    }
    else {
        list := l1^
        loop {
            next := getjump(fs, list)
            if next == NO_JUMP {
                break
            }
            list = next // find last element
        }
        fixjump(fs, list, l2)? // last element links to 'l2'
    }
    return .Ok
}

/*
 ** Create a jump instruction and return its position, so its destination
 ** can be fixed later (with 'fixjump').
 */
/** Emits an OP_JMP going nowhere yet (a list of one, NO_JUMP), and gives its position. */
luaK_jump :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    return codesJ(fs, .OP_JMP, NO_JUMP, 0)
}

/*
 ** Code a 'return' instruction
 */
/**
 * Emits a return of nret values from register first: OP_RETURN0, OP_RETURN1 or OP_RETURN. nret may be LUA_MULTRET.
 *
 * @return Raises "too many returns" past MAXARG_B - 1.
 */
luaK_ret :: fn(fs : ptr[mut FuncState], first : i32, nret : i32) -> Result[void, Thrown] {
    op : OpCode
    switch nret {
        case 0: op = .OP_RETURN0
        case 1: op = .OP_RETURN1
        case _: op = .OP_RETURN
    }
    luaY_checklimit(fs, nret + 1, MAXARG_B, "returns")?
    _ = luaK_codeABC(fs, op, first, nret + 1, 0)?
    return .Ok
}

/*
 ** Code a "conditional jump", that is, a test or comparison opcode
 ** followed by a jump. Return jump position.
 */
/** Emits test op and a jump after it; gives the jump's position. */
condjump :: fn(fs : ptr[mut FuncState], op : OpCode, A : i32, B : i32, C : i32, k : i32) -> Result[i32, Thrown] {
    _ = luaK_codeABCk(fs, op, A, B, C, k)?
    return luaK_jump(fs)
}

/*
 ** returns current 'pc' and marks it as a jump target (to avoid wrong
 ** optimizations with consecutive instructions not in the same basic block).
 */
/** fs.pc, marked as a jump target (lasttarget). */
luaK_getlabel :: fn(fs : ptr[mut FuncState]) -> i32 {
    fs.lasttarget = fs.pc
    return fs.pc
}

/*
 ** Returns the position of the instruction "controlling" a given
 ** jump (that is, its condition), or the jump itself if it is
 ** unconditional.
 */
/** The test before the jump at pc, if one comes before it; else the jump. A pointer into fs.f's code. */
getjumpcontrol :: fn(fs : ptr[mut FuncState], pc : i32) -> ptr[mut Instruction] {
    pi := codeat(fs, pc)
    if pc >= 1 && testTMode(GET_OPCODE(codeat(fs, pc - 1)^)) {
        return codeat(fs, pc - 1)
    }
    else {
        return pi
    }
}

/*
 ** Patch destination register for a TESTSET instruction.
 ** If instruction in position 'node' is not a TESTSET, return 0 ("fails").
 ** Otherwise, if 'reg' is not 'NO_REG', set it as the destination
 ** register. Otherwise, change instruction to a simple 'TEST' (produces
 ** no register value)
 */
/**
 * Points the OP_TESTSET controlling the jump at node at register reg, or makes it an OP_TEST for NO_REG (or for reg
 * already holding the value).
 *
 * @return 1 if it was a TESTSET; 0, changing nothing, if not.
 */
patchtestreg :: fn(fs : ptr[mut FuncState], node : i32, reg : i32) -> i32 {
    i := getjumpcontrol(fs, node)
    if GET_OPCODE(i^) != .OP_TESTSET {
        return 0 // cannot patch other instructions
    }
    if reg != NO_REG && reg != GETARG_B(i^) {
        SETARG_A(i, reg)
    }
    else {
        /*
         * no register to put value or register already has the value;
         * change instruction to simple test
         */
        i^ = CREATE_ABCk(.OP_TEST, GETARG_B(i^), 0, 0, GETARG_k(i^))
    }
    return 1
}

/*
 ** Traverse a list of tests ensuring no one produces a value
 */
/** Makes every TESTSET of jump list list a TEST. */
removevalues :: fn(fs : ptr[mut FuncState], list : i32) {
    at := list // Upstream: list itself, a parameter here
    loop {
        if at == NO_JUMP {
            break
        }
        _ = patchtestreg(fs, at, NO_REG)
        at = getjump(fs, at)
    }
}

/*
 ** Traverse a list of tests, patching their destination address and
 ** registers: tests producing values jump to 'vtarget' (and put their
 ** values in 'reg'), other tests jump to 'dtarget'.
 */
/** Patches each jump of list: one after a TESTSET to vtarget, its value going to reg; others to dtarget. */
patchlistaux :: fn(
    fs : ptr[mut FuncState],
    list : i32,
    vtarget : i32,
    reg : i32,
    dtarget : i32
) -> Result[void, Thrown] {
    at := list // Upstream: list itself, a parameter here
    loop {
        if at == NO_JUMP {
            break
        }
        next := getjump(fs, at)
        if patchtestreg(fs, at, reg) != 0 {
            fixjump(fs, at, vtarget)?
        }
        else {
            fixjump(fs, at, dtarget)? // jump to default target
        }
        at = next
    }
    return .Ok
}

/*
 ** Path all jumps in 'list' to jump to 'target'.
 ** (The assert means that we cannot fix a jump to a forward address
 ** because we only know addresses once code is generated.)
 */
/** Makes every jump of list go to target, a position at most fs.pc, their TESTSETs becoming TESTs. */
luaK_patchlist :: fn(fs : ptr[mut FuncState], list : i32, target : i32) -> Result[void, Thrown] {
    lua_assert(target <= fs.pc)
    return patchlistaux(fs, list, target, NO_REG, target)
}

/** Makes every jump of list go to fs.pc, which becomes a jump target. */
luaK_patchtohere :: fn(fs : ptr[mut FuncState], list : i32) -> Result[void, Thrown] {
    hr := luaK_getlabel(fs) // mark "here" as a jump target
    return luaK_patchlist(fs, list, hr)
}

/* limit for difference between lines in relative line info. */
LIMLINEDIFF :: 0x80

/**
 * C's INT_MAX, the port's one copy of it (llex uses it too): here, the most elements luaM_growvector lets the code and
 * line arrays have.
 */
INT_MAX : i32 : 0x7FFF_FFFF

/*
 ** Save line info for a new instruction. If difference from last line
 ** does not fit in a byte, of after that many instructions, save a new
 ** absolute line info; (in that case, the special value 'ABSLINEINFO'
 ** in 'lineinfo' signals the existence of this absolute information.)
 ** Otherwise, store the difference from last line in 'lineinfo'.
 */
/**
 * Records line as the line of the last instruction coded (fs.pc - 1): relative to the last line saved, or absolute
 * after MAXIWTHABS relative ones or for a difference of LIMLINEDIFF or more.
 *
 * @return Raises LUA_ERRMEM, or "too many lines" / "too many opcodes" past INT_MAX.
 */
savelineinfo :: fn(fs : ptr[mut FuncState], f : ptr[mut Proto], line : i32) -> Result[void, Thrown] {
    linedif := line - fs.previousline
    pc := fs.pc - 1 // last instruction coded
    // Upstream: abs(linedif) >= LIMLINEDIFF || fs->iwthabs++ >= MAXIWTHABS, written out
    absolute := abs(linedif) >= LIMLINEDIFF
    if !absolute {
        absolute = cast[i32](fs.iwthabs) >= MAXIWTHABS
        fs.iwthabs += 1
    }
    if absolute {
        luaM_growvector(fsthread(fs), &f.abslineinfo, fs.nabslineinfo, &f.sizeabslineinfo, INT_MAX, "lines")?
        at := fs.nabslineinfo
        if at < 0 || cast[usize](at) >= f.abslineinfo.count {
            abort_state("luaM_growvector left no room for the line") // Bounds: it made room for element at
        }
        f.abslineinfo[cast[usize](at)].pc = pc
        f.abslineinfo[cast[usize](at)].line = line
        fs.nabslineinfo += 1
        linedif = ABSLINEINFO // signal that there is absolute information
        fs.iwthabs = 1 // restart counter
    }
    luaM_growvector(fsthread(fs), &f.lineinfo, pc, &f.sizelineinfo, INT_MAX, "opcodes")?
    if pc < 0 || cast[usize](pc) >= f.lineinfo.count {
        abort_state("luaM_growvector left no room for the line") // Bounds: it made room for element pc
    }
    f.lineinfo[cast[usize](pc)] = cast[ls_byte](linedif)
    fs.previousline = line // last line saved
    return .Ok
}

/*
 ** Remove line information from the last instruction.
 ** If line information for that instruction is absolute, set 'iwthabs'
 ** above its max to force the new (replacing) instruction to have
 ** absolute line info, too.
 */
/** Undoes savelineinfo for the last instruction coded (fs.pc - 1). */
removelastlineinfo :: fn(fs : ptr[mut FuncState]) {
    f := fsproto(fs)
    pc := fs.pc - 1 // last instruction coded
    if pc < 0 || cast[usize](pc) >= f.lineinfo.count {
        abort_state("no line for the last instruction") // Bounds: savelineinfo saved one for each instruction
    }
    if f.lineinfo[cast[usize](pc)] != ABSLINEINFO {
        // relative line info?
        fs.previousline -= cast[i32](f.lineinfo[cast[usize](pc)]) // correct last line saved
        fs.iwthabs -= 1 // undo previous increment
    }
    else {
        // absolute line information
        last := fs.nabslineinfo - 1
        if last < 0 || cast[usize](last) >= f.abslineinfo.count {
            abort_state("no absolute line for the last instruction") // Bounds: ABSLINEINFO marks one
        }
        lua_assert(f.abslineinfo[cast[usize](last)].pc == pc)
        fs.nabslineinfo -= 1 // remove it
        fs.iwthabs = cast[lu_byte](MAXIWTHABS + 1) // force next line info to be absolute
    }
}

/*
 ** Remove the last instruction created, correcting line information
 ** accordingly.
 */
/** Drops the last instruction coded, and its line. */
removelastinstruction :: fn(fs : ptr[mut FuncState]) {
    removelastlineinfo(fs)
    fs.pc -= 1
}

/*
 ** Emit instruction 'i', checking for array sizes and saving also its
 ** line information. Return 'i' position.
 */
/**
 * Appends i to fs.f's code, on the line of the last token read (lastline).
 *
 * @return i's position; raises LUA_ERRMEM, or "too many opcodes" past INT_MAX.
 */
luaK_code :: fn(fs : ptr[mut FuncState], i : Instruction) -> Result[i32, Thrown] {
    f := fsproto(fs)
    // put new instruction in code array
    luaM_growvector(fsthread(fs), &f.code, fs.pc, &f.sizecode, INT_MAX, "opcodes")?
    codeat(fs, fs.pc)^ = i
    fs.pc += 1
    savelineinfo(fs, f, fsls(fs).lastline)?
    return .Ok(fs.pc - 1) // index of new instruction
}

/*
 ** Format and emit an 'iABC' instruction. (Assertions check consistency
 ** of parameters versus opcode.)
 */
/** Emits iABC instruction o; each argument must fit its field. Gives its position. */
luaK_codeABCk :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, B : i32, C : i32, k : i32) -> Result[i32, Thrown] {
    lua_assert(getOpMode(o) == .iABC)
    lua_assert(A <= MAXARG_A && B <= MAXARG_B && C <= MAXARG_C && (k & ~1) == 0)
    return luaK_code(fs, CREATE_ABCk(o, A, B, C, k))
}

/** Emits ivABC instruction o; each argument must fit its field (vB 6 bits, vC 10). Gives its position. */
luaK_codevABCk :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, B : i32, C : i32, k : i32) -> Result[i32, Thrown] {
    lua_assert(getOpMode(o) == .ivABC)
    lua_assert(A <= MAXARG_A && B <= MAXARG_vB && C <= MAXARG_vC && (k & ~1) == 0)
    return luaK_code(fs, CREATE_vABCk(o, A, B, C, k))
}

/*
 ** Format and emit an 'iABx' instruction.
 */
/** Emits iABx instruction o; Bc from 0 to MAXARG_Bx. Gives its position. */
luaK_codeABx :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, Bc : i32) -> Result[i32, Thrown] {
    lua_assert(getOpMode(o) == .iABx)
    lua_assert(A <= MAXARG_A && Bc <= MAXARG_Bx)
    return luaK_code(fs, CREATE_ABx(o, A, Bc))
}

/*
 ** Format and emit an 'iAsBx' instruction.
 */
/** Emits iAsBx instruction o; Bc signed, from -OFFSET_sBx to OFFSET_sBx + 1. Gives its position. */
codeAsBx :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, Bc : i32) -> Result[i32, Thrown] {
    b := Bc + OFFSET_sBx
    lua_assert(getOpMode(o) == .iAsBx)
    lua_assert(A <= MAXARG_A && b <= MAXARG_Bx)
    return luaK_code(fs, CREATE_ABx(o, A, b))
}

/*
 ** Format and emit an 'isJ' instruction.
 */
/** Emits isJ instruction o; sj signed, in sJ's range. Gives its position. */
codesJ :: fn(fs : ptr[mut FuncState], o : OpCode, sj : i32, k : i32) -> Result[i32, Thrown] {
    j := sj + OFFSET_sJ
    lua_assert(getOpMode(o) == .isJ)
    lua_assert(j <= MAXARG_sJ && (k & ~1) == 0)
    return luaK_code(fs, CREATE_sJ(o, j, k))
}

/*
 ** Emit an "extra argument" instruction (format 'iAx')
 */
/** Emits OP_EXTRAARG with A, at most MAXARG_Ax. Gives its position. */
codeextraarg :: fn(fs : ptr[mut FuncState], A : i32) -> Result[i32, Thrown] {
    lua_assert(A <= MAXARG_Ax)
    return luaK_code(fs, CREATE_Ax(.OP_EXTRAARG, A))
}

/*
 ** Emit a "load constant" instruction, using either 'OP_LOADK'
 ** (if constant index 'k' fits in 18 bits) or an 'OP_LOADKX'
 ** instruction with "extra argument".
 */
/** Emits a load of constant k into register reg. Gives the position of the load (not of its EXTRAARG). */
luaK_codek :: fn(fs : ptr[mut FuncState], reg : i32, k : i32) -> Result[i32, Thrown] {
    if k <= MAXARG_Bx {
        return luaK_codeABx(fs, .OP_LOADK, reg, k)
    }
    else {
        p := luaK_codeABx(fs, .OP_LOADKX, reg, 0)?
        _ = codeextraarg(fs, k)?
        return .Ok(p)
    }
}

/*
 ** Check register-stack level, keeping track of its maximum size
 ** in field 'maxstacksize'
 */
/**
 * Makes fs.f's maxstacksize at least fs.freereg + n.
 *
 * @param n How many registers past fs.freereg are about to be used; 0 or more.
 * @return Raises luaY_checklimit's syntax error "too many registers (limit is 255) in <function>" when fs.freereg + n
 *     passes MAX_FSTACK; nothing changes then.
 */
luaK_checkstack :: fn(fs : ptr[mut FuncState], n : i32) -> Result[void, Thrown] {
    newstack := cast[i32](fs.freereg) + n
    if newstack > cast[i32](fsproto(fs).maxstacksize) {
        luaY_checklimit(fs, newstack, MAX_FSTACK, "registers")?
        fsproto(fs).maxstacksize = cast[lu_byte](newstack)
    }
    return .Ok
}

/*
 ** Reserve 'n' registers in register stack
 */
/** Takes the next n free registers (luaK_checkstack's raise). */
luaK_reserveregs :: fn(fs : ptr[mut FuncState], n : i32) -> Result[void, Thrown] {
    luaK_checkstack(fs, n)?
    fs.freereg = cast[lu_byte](cast[i32](fs.freereg) + n)
    return .Ok
}

/*
 ** Free register 'reg', if it is neither a constant index nor
 ** a local variable.
 * )
 */
/** Frees register reg when it's above the locals; it must then be the last one taken. */
freereg :: fn(fs : ptr[mut FuncState], reg : i32) {
    if reg >= cast[i32](luaY_nvarstack(fs)) {
        fs.freereg -= 1
        lua_assert(reg == cast[i32](fs.freereg))
    }
}

/*
 ** Free two registers in proper order
 */
/** Frees r1 and r2 (each as freereg; -1 for none), the higher first. */
freeregs :: fn(fs : ptr[mut FuncState], r1 : i32, r2 : i32) {
    if r1 > r2 {
        freereg(fs, r1)
        freereg(fs, r2)
    }
    else {
        freereg(fs, r2)
        freereg(fs, r1)
    }
}

/*
 ** Free register used by expression 'e' (if any)
 */
/** Frees e's register, when it's a VNONRELOC. */
freeexp :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) {
    if e.k == .VNONRELOC {
        freereg(fs, e.u.info)
    }
}

/*
 ** Free registers used by expressions 'e1' and 'e2' (if any) in proper
 ** order.
 */
/** Frees e1's and e2's registers, those that are VNONRELOC, the higher first. */
freeexps :: fn(fs : ptr[mut FuncState], e1 : ptr[mut expdesc], e2 : ptr[mut expdesc]) {
    r1 := if e1.k == .VNONRELOC { e1.u.info } else { -1 }
    r2 := if e2.k == .VNONRELOC { e2.u.info } else { -1 }
    freeregs(fs, r1, r2)
}

/*
 ** Add constant 'v' to prototype's list of constants (field 'k').
 */
/**
 * Appends v to f's constants, never reusing one.
 *
 * @return Its index; raises LUA_ERRMEM, or "too many constants" past MAXARG_Ax.
 */
addk :: fn(fs : ptr[mut FuncState], f : ptr[mut Proto], v : ptr[mut TValue]) -> Result[i32, Thrown] {
    L := fsthread(fs)
    oldsize := f.sizek
    k := fs.nk
    luaM_growvector(L, &f.k, k, &f.sizek, MAXARG_Ax, "constants")?
    loop {
        if !(oldsize < f.sizek) {
            break
        }
        setnilvalue(kat(fs, oldsize))
        oldsize += 1
    }
    setobj(L, kat(fs, k), v)
    fs.nk += 1
    luaC_barrier(L, obj2gco(f), v)
    return .Ok(k)
}

/*
 ** Use scanner's table to cache position of constants in constant list
 ** and try to reuse constants. Because some values should not be used
 ** as keys (nil cannot be a key, integer keys can collapse with float
 ** keys), the caller must provide a useful 'key' for indexing the cache.
 */
/**
 * The index of constant v in fs.f's constants, reused when kcache has key, else added and cached under key.
 *
 * @param key A key no other constant's value shares (nil can't be one; see nilK and luaK_numberK).
 * @return The index; raises what addk and luaH_set raise.
 */
k2proto :: fn(fs : ptr[mut FuncState], key : ptr[mut TValue], v : ptr[mut TValue]) -> Result[i32, Thrown] {
    val : TValue
    f := fsproto(fs)
    kcache := bit_cast[ptr[mut Table]](fs.kcache)
    tag := luaH_get(kcache, key, &val) // query scanner table
    if !tagisempty(tag) {
        // is there an index there?
        k := cast[i32](ivalue(&val))
        // collisions can happen only for float keys
        lua_assert(ttisfloat(key) || luaV_rawequalobj(kat(fs, k), v) != 0)
        return .Ok(k) // reuse index
    }
    else {
        // constant not found; create a new entry
        k := addk(fs, f, v)?
        /*
         * cache it for reuse; numerical value does not need GC barrier;
         * table is not a metatable, so it does not need to invalidate cache
         */
        setivalue(&val, cast[lua_Integer](k))
        luaH_set(fsthread(fs), kcache, key, &val)?
        return .Ok(k)
    }
}

/*
 ** Add a string to list of constants and return its index.
 */
/** The index of string s in fs.f's constants, added if new (k2proto's raises). */
stringK :: fn(fs : ptr[mut FuncState], s #escaping : ptr[mut TString]) -> Result[i32, Thrown] {
    o : TValue
    setsvalue(fsthread(fs), &o, s)
    return k2proto(fs, &o, &o) // use string itself as key
}

/*
 ** Add an integer to list of constants and return its index.
 */
/** The index of integer n in fs.f's constants, added if new (k2proto's raises). */
luaK_intK :: fn(fs : ptr[mut FuncState], n : lua_Integer) -> Result[i32, Thrown] {
    o : TValue
    setivalue(&o, n)
    return k2proto(fs, &o, &o) // use integer itself as key
}

/*
 ** Add a float to list of constants and return its index. Floats
 ** with integral values need a different key, to avoid collision
 ** with actual integers. To that end, we add to the number its smaller
 ** power-of-two fraction that is still significant in its scale.
 ** (For doubles, the fraction would be 2^-52).
 ** This method is not bulletproof: different numbers may generate the
 ** same key (e.g., very large numbers will overflow to 'inf') and for
 ** floats larger than 2^53 the result is still an integer. For those
 ** cases, just generate a new entry. At worst, this only wastes an entry
 ** with a duplicate.
 */
/** The index of float r in fs.f's constants, reused when the cache finds it, else added (k2proto's raises). */
luaK_numberK :: fn(fs : ptr[mut FuncState], r : lua_Number) -> Result[i32, Thrown] {
    o : TValue
    kv : TValue
    setfltvalue(&o, r) // value as a TValue
    if r == 0 {
        /*
         * handle zero as a special case
         * Upstream: the FuncState as the key; its Proto here, as unique to the function, since fs isn't #escaping
         */
        setpvalue(&kv, cast[rawptr](fsproto(fs))) // use FuncState as index
        return k2proto(fs, &kv, &o) // cannot collide
    }
    else {
        nbm :: 53 // l_floatatt(MANT_DIG), a double's
        q :: math.scale_by_power_of_two(1.0, -nbm + 1)
        k := r * (1 + q) // key
        ik : lua_Integer
        setfltvalue(&kv, k) // key as a TValue
        if luaV_flttointeger(k, &ik, .F2Ieq) == 0 {
            // not an integer value?
            n := k2proto(fs, &kv, &o)? // use key
            if luaV_rawequalobj(kat(fs, n), &o) != 0 {
                // correct value?
                return .Ok(n)
            }
        }
        /*
         * else, either key is still an integer or there was a collision;
         * anyway, do not try to reuse constant; instead, create a new one
         */
        return addk(fs, fsproto(fs), &o)
    }
}

/*
 ** Add a false to list of constants and return its index.
 */
/** The index of false in fs.f's constants, added if new (k2proto's raises). */
boolF :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    o : TValue
    setbfvalue(&o)
    return k2proto(fs, &o, &o) // use boolean itself as key
}

/*
 ** Add a true to list of constants and return its index.
 */
/** The index of true in fs.f's constants, added if new (k2proto's raises). */
boolT :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    o : TValue
    setbtvalue(&o)
    return k2proto(fs, &o, &o) // use boolean itself as key
}

/*
 ** Add nil to list of constants and return its index.
 */
/** The index of nil in fs.f's constants, added if new, cached under kcache itself (k2proto's raises). */
nilK :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    L := fsthread(fs)
    k : TValue
    // cannot use nil as key; instead use table itself
    sethvalue(L, &k, bit_cast[ptr[mut Table]](fs.kcache))
    return k2proto(fs, &k, &G(L).nilvalue)
}

/*
 ** Check whether 'i' can be stored in an 'sC' operand. Equivalent to
 ** (0 <= int2sC(i) && int2sC(i) <= MAXARG_C) but without risk of
 ** overflows in the hidden addition inside 'int2sC'.
 */
/** 1 if i is from -OFFSET_sC to MAXARG_C - OFFSET_sC (-127 to 128), else 0. */
fitsC :: fn(i : lua_Integer) -> i32 {
    return if l_castS2U(i) + cast[lua_Unsigned](OFFSET_sC) <= cast[lua_Unsigned](MAXARG_C) { 1 } else { 0 }
}

/*
 ** Check whether 'i' can be stored in an 'sBx' operand.
 */
/** 1 if i is from -OFFSET_sBx to MAXARG_Bx - OFFSET_sBx, else 0. */
fitsBx :: fn(i : lua_Integer) -> i32 {
    return if -OFFSET_sBx <= i && i <= MAXARG_Bx - OFFSET_sBx { 1 } else { 0 }
}

/** Emits a load of integer i into register reg: OP_LOADI when it fits sBx, else a constant. */
luaK_int :: fn(fs : ptr[mut FuncState], reg : i32, i : lua_Integer) -> Result[void, Thrown] {
    if fitsBx(i) != 0 {
        _ = codeAsBx(fs, .OP_LOADI, reg, cast[i32](i))?
    }
    else {
        _ = luaK_codek(fs, reg, luaK_intK(fs, i)?)?
    }
    return .Ok
}

/** Emits a load of float f into register reg: OP_LOADF when it's integral and fits sBx, else a constant. */
luaK_float :: fn(fs : ptr[mut FuncState], reg : i32, f : lua_Number) -> Result[void, Thrown] {
    fi : lua_Integer
    if luaV_flttointeger(f, &fi, .F2Ieq) != 0 && fitsBx(fi) != 0 {
        _ = codeAsBx(fs, .OP_LOADF, reg, cast[i32](fi))?
    }
    else {
        _ = luaK_codek(fs, reg, luaK_numberK(fs, f)?)?
    }
    return .Ok
}

/*
 ** Get the value of 'var' in a register and generate an opcode to check
 ** whether that register is nil. 'k' is the index of the variable name
 ** in the list of constants. If its value cannot be encoded in Bx, a 0
 ** will use '?' for the name.
 */
/**
 * Emits var into a register and an OP_ERRNNIL on it, both on line line; frees the register.
 *
 * Precondition: putting var in a register emits an instruction (a global's access does), since luaK_fixline moves the
 * last instruction emitted to line.
 *
 * @param k The global's name's index in fs.f's constants, 0 or more; from MAXARG_Bx up, ERRNNIL's Bx is 0, which names
 *     the global '?' in the error. Below it, Bx is k + 1.
 * @param line The line the error is reported at.
 * @return Raises what emitting raises: LUA_ERRMEM, or a limit's syntax error.
 */
luaK_codecheckglobal :: fn(
    fs : ptr[mut FuncState],
    var : ptr[mut expdesc],
    k : i32,
    line : i32
) -> Result[void, Thrown] {
    _ = luaK_exp2anyreg(fs, var)?
    luaK_fixline(fs, line)?
    kname := if k >= MAXARG_Bx { 0 } else { k + 1 } // Upstream: k itself, a parameter here
    _ = luaK_codeABx(fs, .OP_ERRNNIL, var.u.info, kname)?
    luaK_fixline(fs, line)?
    freeexp(fs, var)
    return .Ok
}

/*
 ** Convert a constant in 'v' into an expression description 'e'
 */
/** Makes e the constant v: a number, boolean, nil or string (nothing else). */
const2exp :: fn(v : ptr[mut TValue], e : ptr[mut expdesc]) {
    // Upstream: a switch on LUA_V constants
    tag := ttypetag(v)
    if tag == cast[i32](LUA_VNUMINT) {
        e.k = .VKINT
        e.u.ival = ivalue(v)
    }
    else if tag == cast[i32](LUA_VNUMFLT) {
        e.k = .VKFLT
        e.u.nval = fltvalue(v)
    }
    else if tag == cast[i32](LUA_VFALSE) {
        e.k = .VFALSE
    }
    else if tag == cast[i32](LUA_VTRUE) {
        e.k = .VTRUE
    }
    else if tag == cast[i32](LUA_VNIL) {
        e.k = .VNIL
    }
    else if tag == cast[i32](LUA_VSHRSTR) || tag == cast[i32](LUA_VLNGSTR) {
        e.k = .VKSTR
        e.u.strval = tsvalue(v)
    }
    else {
        lua_assert(false)
    }
}

/*
 ** Fix an expression to return the number of results 'nresults'.
 ** 'e' must be a multi-ret expression (function call or vararg).
 */
/**
 * Makes e, a VCALL or VVARARG, give nresults results (LUA_MULTRET for all); a vararg's go to the next free register.
 *
 * @return Raises "too many multiple results" past MAXARG_C - 1.
 */
luaK_setreturns :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], nresults : i32) -> Result[void, Thrown] {
    pc := getinstruction(fs, e)
    luaY_checklimit(fs, nresults + 1, MAXARG_C, "multiple results")?
    if e.k == .VCALL {
        // expression is an open function call?
        SETARG_C(pc, nresults + 1)
    }
    else {
        lua_assert(e.k == .VVARARG)
        SETARG_C(pc, nresults + 1)
        SETARG_A(pc, cast[i32](fs.freereg))
        luaK_reserveregs(fs, 1)?
    }
    return .Ok
}

/*
 ** Convert a VKSTR to a VK
 */
/** Makes e, a VKSTR, a VK naming its string's constant; gives the constant's index. */
str2K :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    lua_assert(e.k == .VKSTR)
    e.u.info = stringK(fs, bit_cast[ptr[mut TString]](e.u.strval))?
    e.k = .VK
    return .Ok(e.u.info)
}

/*
 ** Fix an expression to return one result.
 ** If expression is not a multi-ret expression (function call or
 ** vararg), it already returns one result, so nothing needs to be done.
 ** Function calls become VNONRELOC expressions (as its result comes
 ** fixed in the base register of the call), while vararg expressions
 ** become VRELOC (as OP_VARARG puts its results where it wants).
 ** (Calls are created returning one result, so that does not need
 ** to be fixed.)
 */
/** Makes a VCALL a VNONRELOC in its base register, and a VVARARG a VRELOC of one value; others stay. */
luaK_setoneret :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) {
    if e.k == .VCALL {
        /*
         * expression is an open function call?
         * already returns 1 value
         */
        lua_assert(GETARG_C(getinstruction(fs, e)^) == 2)
        e.k = .VNONRELOC // result has fixed position
        e.u.info = GETARG_A(getinstruction(fs, e)^)
    }
    else if e.k == .VVARARG {
        SETARG_C(getinstruction(fs, e), 2)
        e.k = .VRELOC // can relocate its simple result
    }
}

/*
 ** Change a vararg parameter into a regular local variable
 */
/** Makes var, the vararg parameter, a VLOCAL, and fs.f a function that needs a vararg table. */
luaK_vapar2local :: fn(fs : ptr[mut FuncState], var : ptr[mut expdesc]) {
    needvatab(fsproto(fs)) // function will need a vararg table
    // now a vararg parameter is equivalent to a regular local variable
    var.k = .VLOCAL
}

/*
 ** Ensure that expression 'e' is not a variable (nor a <const>).
 ** (Expression still may have jump lists.)
 */
/**
 * Makes a variable e a value: a local VNONRELOC, a <const> its constant, an upvalue or indexed one a VRELOC load, a
 * call or vararg one result. Others stay.
 */
luaK_dischargevars :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    switch e.k {
        case .VCONST: const2exp(const2val(fs, e), e)
        case .VVARGVAR: luaK_vapar2local(fs, e) // turn it into a local variable
        #fall_through
        case .VLOCAL:
            // already in a register
            temp := cast[i32](e.u.var.ridx)
            e.u.info = temp // (avoid a direct assignment; values overlap)
            e.k = .VNONRELOC // becomes a non-relocatable value
        case .VUPVAL:
            // move value to some (pending) register
            e.u.info = luaK_codeABC(fs, .OP_GETUPVAL, 0, e.u.info, 0)?
            e.k = .VRELOC
        case .VINDEXUP:
            e.u.info = luaK_codeABC(fs, .OP_GETTABUP, 0, cast[i32](e.u.ind.t), cast[i32](e.u.ind.idx))?
            e.k = .VRELOC
        case .VINDEXI:
            freereg(fs, cast[i32](e.u.ind.t))
            e.u.info = luaK_codeABC(fs, .OP_GETI, 0, cast[i32](e.u.ind.t), cast[i32](e.u.ind.idx))?
            e.k = .VRELOC
        case .VINDEXSTR:
            freereg(fs, cast[i32](e.u.ind.t))
            e.u.info = luaK_codeABC(fs, .OP_GETFIELD, 0, cast[i32](e.u.ind.t), cast[i32](e.u.ind.idx))?
            e.k = .VRELOC
        case .VINDEXED:
            freeregs(fs, cast[i32](e.u.ind.t), cast[i32](e.u.ind.idx))
            e.u.info = luaK_codeABC(fs, .OP_GETTABLE, 0, cast[i32](e.u.ind.t), cast[i32](e.u.ind.idx))?
            e.k = .VRELOC
        case .VVARGIND:
            freeregs(fs, cast[i32](e.u.ind.t), cast[i32](e.u.ind.idx))
            e.u.info = luaK_codeABC(fs, .OP_GETVARG, 0, cast[i32](e.u.ind.t), cast[i32](e.u.ind.idx))?
            e.k = .VRELOC
        case .VVARARG, .VCALL: luaK_setoneret(fs, e)
        case _: {} // there is one value available (somewhere)
    }
    return .Ok
}

/*
 ** Ensure expression value is in register 'reg', making 'e' a
 ** non-relocatable expression.
 ** (Expression still may have jump lists.)
 */
/** Emits e's value into register reg, making it a VNONRELOC there; a VJMP stays as it is. */
discharge2reg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], reg : i32) -> Result[void, Thrown] {
    luaK_dischargevars(fs, e)?
    switch e.k {
        case .VNIL: luaK_nil(fs, reg, 1)?
        case .VFALSE: _ = luaK_codeABC(fs, .OP_LOADFALSE, reg, 0, 0)?
        case .VTRUE: _ = luaK_codeABC(fs, .OP_LOADTRUE, reg, 0, 0)?
        case .VKSTR: _ = str2K(fs, e)?
        #fall_through
        case .VK: _ = luaK_codek(fs, reg, e.u.info)?
        case .VKFLT: luaK_float(fs, reg, e.u.nval)?
        case .VKINT: luaK_int(fs, reg, e.u.ival)?
        case .VRELOC:
            pc := getinstruction(fs, e)
            SETARG_A(pc, reg) // instruction will put result in 'reg'
        case .VNONRELOC:
            if reg != e.u.info {
                _ = luaK_codeABC(fs, .OP_MOVE, reg, e.u.info, 0)?
            }
        case _:
            lua_assert(e.k == .VJMP)
            return .Ok // nothing to do...
    }
    e.u.info = reg
    e.k = .VNONRELOC
    return .Ok
}

/*
 ** Ensure expression value is in a register, making 'e' a
 ** non-relocatable expression.
 ** (Expression still may have jump lists.)
 */
/** Makes e a VNONRELOC: in the next free register, which it takes, unless it's one already. */
discharge2anyreg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    if e.k != .VNONRELOC {
        // no fixed register yet?
        luaK_reserveregs(fs, 1)? // get a register
        discharge2reg(fs, e, cast[i32](fs.freereg) - 1)? // put value there
    }
    return .Ok
}

/** Emits op (a boolean load) into register A at a new jump target; gives its position. */
code_loadbool :: fn(fs : ptr[mut FuncState], A : i32, op : OpCode) -> Result[i32, Thrown] {
    _ = luaK_getlabel(fs) // those instructions may be jump targets
    return luaK_codeABC(fs, op, A, 0, 0)
}

/*
 ** check whether list has any jump that do not produce a value
 ** or produce an inverted value
 */
/** 1 if a jump of list isn't controlled by a TESTSET, else 0. */
need_value :: fn(fs : ptr[mut FuncState], list : i32) -> i32 {
    at := list // Upstream: list itself, a parameter here
    loop {
        if at == NO_JUMP {
            break
        }
        i := getjumpcontrol(fs, at)^
        if GET_OPCODE(i) != .OP_TESTSET {
            return 1
        }
        at = getjump(fs, at)
    }
    return 0 // not found
}

/*
 ** Ensures final expression result (which includes results from its
 ** jump lists) is in register 'reg'.
 ** If expression has jumps, need to patch these jumps either to
 ** its final position or to "load" instructions (for those tests
 ** that do not produce values).
 */
/** Emits e's value, its jump lists' included, into register reg; e becomes a VNONRELOC there, with no jumps. */
exp2reg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], reg : i32) -> Result[void, Thrown] {
    discharge2reg(fs, e, reg)?
    if e.k == .VJMP {
        // expression itself is a test?
        luaK_concat(fs, &e.t, e.u.info)? // put this jump in 't' list
    }
    if hasjumps(e) {
        final : i32 // position after whole expression
        p_f : i32 = NO_JUMP // position of an eventual LOAD false
        p_t : i32 = NO_JUMP // position of an eventual LOAD true
        if need_value(fs, e.t) != 0 || need_value(fs, e.f) != 0 {
            fj := if e.k == .VJMP { NO_JUMP } else { luaK_jump(fs)? }
            p_f = code_loadbool(fs, reg, .OP_LFALSESKIP)? // skip next inst.
            p_t = code_loadbool(fs, reg, .OP_LOADTRUE)?
            // jump around these booleans if 'e' is not a test
            luaK_patchtohere(fs, fj)?
        }
        final = luaK_getlabel(fs)
        patchlistaux(fs, e.f, final, reg, p_f)?
        patchlistaux(fs, e.t, final, reg, p_t)?
    }
    e.t = NO_JUMP
    e.f = NO_JUMP
    e.u.info = reg
    e.k = .VNONRELOC
    return .Ok
}

/*
 ** Ensures final expression result is in next available register.
 */
/** Emits e's whole value into the next free register, which it takes. */
luaK_exp2nextreg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    luaK_dischargevars(fs, e)?
    freeexp(fs, e)
    luaK_reserveregs(fs, 1)?
    exp2reg(fs, e, cast[i32](fs.freereg) - 1)?
    return .Ok
}

/*
 ** Ensures final expression result is in some (any) register
 ** and return that register.
 */
/** Emits e's whole value into a register, its own when it can, and gives the register; e becomes a VNONRELOC. */
luaK_exp2anyreg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    luaK_dischargevars(fs, e)?
    if e.k == .VNONRELOC {
        // expression already has a register?
        if !hasjumps(e) {
            // no jumps?
            return .Ok(e.u.info) // result is already in a register
        }
        if e.u.info >= cast[i32](luaY_nvarstack(fs)) {
            // reg. is not a local?
            exp2reg(fs, e, e.u.info)? // put final result in it
            return .Ok(e.u.info)
        }
        /*
         * else expression has jumps and cannot change its register
         * to hold the jump values, because it is a local variable.
         * Go through to the default case.
         */
    }
    luaK_exp2nextreg(fs, e)? // default: use next available register
    return .Ok(e.u.info)
}

/*
 ** Ensures final expression result is either in a register,
 ** in an upvalue, or it is the vararg parameter.
 */
/** Leaves an upvalue or the vararg parameter with no jumps as it is; emits anything else into a register. */
luaK_exp2anyregup :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    if (e.k != .VUPVAL && e.k != .VVARGVAR) || hasjumps(e) {
        _ = luaK_exp2anyreg(fs, e)?
    }
    return .Ok
}

/*
 ** Ensures final expression result is either in a register
 ** or it is a constant.
 */
/** Emits e into a register when it has jumps; else only discharges its variable. */
luaK_exp2val :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    if e.k == .VJMP || hasjumps(e) {
        _ = luaK_exp2anyreg(fs, e)?
    }
    else {
        luaK_dischargevars(fs, e)?
    }
    return .Ok
}

/*
 ** Try to make 'e' a K expression with an index in the range of R/K
 ** indices. Return true iff succeeded.
 */
/**
 * Makes e, a constant with no jumps, a VK whose index is at most MAXINDEXRK. Adds the constant even when its index
 * turns out too big.
 *
 * @return 1 if e is now such a VK; 0, e unchanged, if not.
 */
luaK_exp2K :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    if !hasjumps(e) {
        info : i32
        switch e.k {
            // move constants to 'k'
            case .VTRUE: info = boolT(fs)?
            case .VFALSE: info = boolF(fs)?
            case .VNIL: info = nilK(fs)?
            case .VKINT: info = luaK_intK(fs, e.u.ival)?
            case .VKFLT: info = luaK_numberK(fs, e.u.nval)?
            case .VKSTR: info = stringK(fs, bit_cast[ptr[mut TString]](e.u.strval))?
            case .VK: info = e.u.info
            case _: return .Ok(0) // not a constant
        }
        if info <= MAXINDEXRK {
            // does constant fit in 'argC'?
            e.k = .VK // make expression a 'K' expression
            e.u.info = info
            return .Ok(1)
        }
    }
    // else, expression doesn't fit; leave it unchanged
    return .Ok(0)
}

/*
 ** Ensures final expression result is in a valid R/K index
 ** (that is, it is either in a register or in 'k' with an index
 ** in the range of R/K indices).
 ** Returns 1 iff expression is K.
 */
/** Makes e an RK operand: a VK (luaK_exp2K) or a register. 1 if it's a VK, 0 for a register. */
exp2RK :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    if luaK_exp2K(fs, e)? != 0 {
        return .Ok(1)
    }
    else {
        // not a constant in the right range: put it in a register
        _ = luaK_exp2anyreg(fs, e)?
        return .Ok(0)
    }
}

/** Emits o with A, B, and ec as an RK operand in C (k telling which). */
codeABRK :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, B : i32, ec : ptr[mut expdesc]) -> Result[void, Thrown] {
    k := exp2RK(fs, ec)?
    _ = luaK_codeABCk(fs, o, A, B, ec.u.info, k)?
    return .Ok
}

/*
 ** Generate code to store result of expression 'ex' into variable 'var'.
 */
/** Emits the store of ex into var, a local, upvalue or indexed variable, and frees ex's register. */
luaK_storevar :: fn(fs : ptr[mut FuncState], var : ptr[mut expdesc], ex : ptr[mut expdesc]) -> Result[void, Thrown] {
    switch var.k {
        case .VLOCAL:
            freeexp(fs, ex)
            exp2reg(fs, ex, cast[i32](var.u.var.ridx))? // compute 'ex' into proper place
            return .Ok
        case .VUPVAL:
            e := luaK_exp2anyreg(fs, ex)?
            _ = luaK_codeABC(fs, .OP_SETUPVAL, e, var.u.info, 0)?
        case .VINDEXUP: codeABRK(fs, .OP_SETTABUP, cast[i32](var.u.ind.t), cast[i32](var.u.ind.idx), ex)?
        case .VINDEXI: codeABRK(fs, .OP_SETI, cast[i32](var.u.ind.t), cast[i32](var.u.ind.idx), ex)?
        case .VINDEXSTR: codeABRK(fs, .OP_SETFIELD, cast[i32](var.u.ind.t), cast[i32](var.u.ind.idx), ex)?
        case .VVARGIND: needvatab(fsproto(fs)) // function will need a vararg table
        // now, assignment is to a regular table
        #fall_through
        case .VINDEXED: codeABRK(fs, .OP_SETTABLE, cast[i32](var.u.ind.t), cast[i32](var.u.ind.idx), ex)?
        case _: lua_assert(false) // invalid var kind to store
    }
    freeexp(fs, ex)
    return .Ok
}

/*
 ** Negate condition 'e' (where 'e' is a comparison).
 */
/** Flips k of the comparison controlling e, a VJMP. */
negatecondition :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) {
    pc := getjumpcontrol(fs, e.u.info)
    lua_assert(testTMode(GET_OPCODE(pc^)) && GET_OPCODE(pc^) != .OP_TESTSET && GET_OPCODE(pc^) != .OP_TEST)
    SETARG_k(pc, GETARG_k(pc^) ~ 1)
}

/*
 ** Emit instruction to jump if 'e' is 'cond' (that is, if 'cond'
 ** is true, code will jump if 'e' is true.) Return jump position.
 ** Optimize when 'e' is 'not' something, inverting the condition
 ** and removing the 'not'.
 */
/** Emits a test of e and a jump taken when e's truth is cond (0 or 1); gives the jump's position. */
jumponcond :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], cond : i32) -> Result[i32, Thrown] {
    if e.k == .VRELOC {
        ie := getinstruction(fs, e)^
        if GET_OPCODE(ie) == .OP_NOT {
            removelastinstruction(fs) // remove previous OP_NOT
            return condjump(fs, .OP_TEST, GETARG_B(ie), 0, 0, if cond == 0 { 1 } else { 0 })
        }
        // else go through
    }
    discharge2anyreg(fs, e)?
    freeexp(fs, e)
    return condjump(fs, .OP_TESTSET, NO_REG, e.u.info, 0, cond)
}

/*
 ** Emit code to go through if 'e' is true, jump otherwise.
 */
/** Emits code going on when e is true and jumping (e's false list) when it's false; e's true list ends here. */
luaK_goiftrue :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    pc : i32 // pc of new jump
    luaK_dischargevars(fs, e)?
    switch e.k {
        case .VJMP:
            // condition?
            negatecondition(fs, e) // jump when it is false
            pc = e.u.info // save jump position
        case .VK, .VKFLT, .VKINT, .VKSTR, .VTRUE: pc = NO_JUMP // always true; do nothing
        case _: pc = jumponcond(fs, e, 0)? // jump when false
    }
    luaK_concat(fs, &e.f, pc)? // insert new jump in false list
    luaK_patchtohere(fs, e.t)? // true list jumps to here (to go through)
    e.t = NO_JUMP
    return .Ok
}

/*
 ** Emit code to go through if 'e' is false, jump otherwise.
 */
/** Emits code going on when e is false and jumping (e's true list) when it's true; e's false list ends here. */
luaK_goiffalse :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    pc : i32 // pc of new jump
    luaK_dischargevars(fs, e)?
    switch e.k {
        case .VJMP: pc = e.u.info // already jump if true
        case .VNIL, .VFALSE: pc = NO_JUMP // always false; do nothing
        case _: pc = jumponcond(fs, e, 1)? // jump if true
    }
    luaK_concat(fs, &e.t, pc)? // insert new jump in 't' list
    luaK_patchtohere(fs, e.f)? // false list jumps to here (to go through)
    e.f = NO_JUMP
    return .Ok
}

/*
 ** Code 'not e', doing constant folding.
 */
/** Makes e 'not e': folded for a constant, the condition flipped for a VJMP, else an OP_NOT; swaps its lists. */
codenot :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    switch e.k {
        case .VNIL, .VFALSE: e.k = .VTRUE // true == not nil == not false
        case .VK, .VKFLT, .VKINT, .VKSTR, .VTRUE: e.k = .VFALSE // false == not "x" == not 0.5 == not 1 == not true
        case .VJMP: negatecondition(fs, e)
        case .VRELOC, .VNONRELOC:
            discharge2anyreg(fs, e)?
            freeexp(fs, e)
            e.u.info = luaK_codeABC(fs, .OP_NOT, 0, e.u.info, 0)?
            e.k = .VRELOC
        case _: lua_assert(false) // cannot happen
    }
    // interchange true and false lists
    {
        temp := e.f
        e.f = e.t
        e.t = temp
    }
    removevalues(fs, e.f) // values are useless when negated
    removevalues(fs, e.t)
    return .Ok
}

/*
 ** Check whether expression 'e' is a short literal string
 */
/** 1 if e is a VK with no jumps naming a short string at an index up to MAXINDEXRK, else 0. */
isKstr :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> i32 {
    return if e.k == .VK && !hasjumps(e) && e.u.info <= MAXINDEXRK && ttisshrstring(kat(fs, e.u.info)) { 1 } else { 0 }
}

/*
 ** Check whether expression 'e' is a literal integer.
 */
/** 1 if e is a VKINT with no jumps, else 0. */
isKint :: fn(e : ptr[mut expdesc]) -> i32 {
    return if e.k == .VKINT && !hasjumps(e) { 1 } else { 0 }
}

/*
 ** Check whether expression 'e' is a literal integer in
 ** proper range to fit in register C
 */
/** 1 if e is a literal integer from 0 to MAXARG_C, else 0. */
isCint :: fn(e : ptr[mut expdesc]) -> i32 {
    return if isKint(e) != 0 && l_castS2U(e.u.ival) <= l_castS2U(MAXARG_C) { 1 } else { 0 }
}

/*
 ** Check whether expression 'e' is a literal integer in
 ** proper range to fit in register sC
 */
/** 1 if e is a literal integer that fits sC (fitsC), else 0. */
isSCint :: fn(e : ptr[mut expdesc]) -> i32 {
    return if isKint(e) != 0 && fitsC(e.u.ival) != 0 { 1 } else { 0 }
}

/*
 ** Check whether expression 'e' is a literal integer or float in
 ** proper range to fit in a register (sB or sC).
 */
/**
 * Whether e is a numeral with no jumps whose value is an integer fitting sC (a float only with an integral value).
 *
 * @param pi Where the value goes, in excess K (int2sC), when it is.
 * @param isfloat Set to 1 when e is a float with an integral value, even when it doesn't fit; untouched otherwise.
 * @return 1 if it is, 0 if not.
 */
isSCnumber :: fn(e : ptr[mut expdesc], pi : ptr[mut i32], isfloat : ptr[mut i32]) -> i32 {
    i : lua_Integer
    if e.k == .VKINT {
        i = e.u.ival
    }
    else if e.k == .VKFLT && luaV_flttointeger(e.u.nval, &i, .F2Ieq) != 0 {
        isfloat^ = 1
    }
    else {
        return 0 // not a number
    }
    if !hasjumps(e) && fitsC(i) != 0 {
        pi^ = int2sC(cast[i32](i))
        return 1
    }
    else {
        return 0
    }
}

/*
 ** Emit SELF instruction or equivalent: the code will convert
 ** expression 'e' into 'e.key(e,'.
 */
/** Makes e 'e.key(e,': the method in a new register, e after it; key must be a VKSTR. */
luaK_self :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], key : ptr[mut expdesc]) -> Result[void, Thrown] {
    _ = luaK_exp2anyreg(fs, e)?
    ereg := e.u.info // register where 'e' (the receiver) was placed
    freeexp(fs, e)
    base := cast[i32](fs.freereg) // base register for op_self
    e.u.info = base
    e.k = .VNONRELOC // self expression has a fixed register
    luaK_reserveregs(fs, 2)? // method and 'self' produced by op_self
    lua_assert(key.k == .VKSTR)
    // is method name a short string in a valid K index?
    if strisshr(bit_cast[ptr[mut TString]](key.u.strval)) && luaK_exp2K(fs, key)? != 0 {
        // can use 'self' opcode
        _ = luaK_codeABCk(fs, .OP_SELF, base, ereg, key.u.info, 0)?
    }
    else {
        // cannot use 'self' opcode; use move+gettable
        _ = luaK_exp2anyreg(fs, key)? // put method name in a register
        _ = luaK_codeABC(fs, .OP_MOVE, base + 1, ereg, 0)? // copy self to base+1
        _ = luaK_codeABC(fs, .OP_GETTABLE, base, ereg, key.u.info)? // get method
    }
    freeexp(fs, key)
    return .Ok
}

/* auxiliary function to define indexing expressions */
/** Makes t an indexed expression of kind k, with key idx (a register or constant index, kept to a byte). */
fillidxk :: fn(t : ptr[mut expdesc], idx : i32, k : expkind) {
    t.u.ind.idx = cast[i16](cast[lu_byte](idx))
    t.k = k
}

/*
 ** Create expression 't[k]'. 't' must have its final result already in a
 ** register or upvalue. Upvalues can only be indexed by literal strings.
 ** Keys can be literal strings in the constant table or arbitrary
 ** values in registers.
 */
/**
 * Makes t 't[k]': VINDEXUP, VVARGIND, VINDEXSTR, VINDEXI or VINDEXED, putting t or k in a register when needed. t
 * must be a local, the vararg parameter, a VNONRELOC or an upvalue, with no jumps.
 */
luaK_indexed :: fn(fs : ptr[mut FuncState], t : ptr[mut expdesc], k : ptr[mut expdesc]) -> Result[void, Thrown] {
    keystr : i32 = -1
    if k.k == .VKSTR {
        keystr = str2K(fs, k)?
    }
    lua_assert(!hasjumps(t) && (t.k == .VLOCAL || t.k == .VVARGVAR || t.k == .VNONRELOC || t.k == .VUPVAL))
    if t.k == .VUPVAL && isKstr(fs, k) == 0 {
        // upvalue indexed by non 'Kstr'?
        _ = luaK_exp2anyreg(fs, t)? // put it in a register
    }
    if t.k == .VUPVAL {
        temp := cast[lu_byte](t.u.info) // upvalue index
        t.u.ind.t = temp // (avoid a direct assignment; values overlap)
        lua_assert(isKstr(fs, k) != 0)
        fillidxk(t, k.u.info, .VINDEXUP) // literal short string
    }
    else if t.k == .VVARGVAR {
        // indexing the vararg parameter?
        kreg := luaK_exp2anyreg(fs, k)? // put key in some register
        vreg := t.u.var.ridx // register with vararg param.
        lua_assert(vreg == fsproto(fs).numparams)
        t.u.ind.t = vreg // (avoid a direct assignment; values may overlap?)
        fillidxk(t, kreg, .VVARGIND) // 't' represents 'vararg[k]'
    }
    else {
        // register index of the table
        temp := if t.k == .VLOCAL { t.u.var.ridx } else { cast[lu_byte](t.u.info) }
        t.u.ind.t = temp // (avoid a direct assignment; values may overlap?)
        if isKstr(fs, k) != 0 {
            fillidxk(t, k.u.info, .VINDEXSTR) // literal short string
        }
        else if isCint(k) != 0 {
            // int. constant in proper range?
            fillidxk(t, cast[i32](k.u.ival), .VINDEXI)
        }
        else {
            fillidxk(t, luaK_exp2anyreg(fs, k)?, .VINDEXED) // register
        }
    }
    t.u.ind.keystr = keystr // string index in 'k'
    t.u.ind.ro = 0 // by default, not read-only
    return .Ok
}

/*
 ** Return false if folding can raise an error.
 ** Bitwise operations need operands convertible to integers; division
 ** operations cannot have 0 as divisor.
 */
/** 1 if folding op (a LUA_OP constant) on v1 and v2 can't raise, else 0. */
validop :: fn(op : i32, v1 : ptr[mut TValue], v2 : ptr[mut TValue]) -> i32 {
    // Upstream: a switch on LUA_OP constants
    if op == LUA_OPBAND
        || op == LUA_OPBOR
        || op == LUA_OPBXOR
        || op == LUA_OPSHL
        || op == LUA_OPSHR
        || op == LUA_OPBNOT {
        // conversion errors
        i : lua_Integer
        return if luaV_tointegerns(v1, &i, LUA_FLOORN2I) != 0 && luaV_tointegerns(v2, &i, LUA_FLOORN2I) != 0 {
            1
        }
        else {
            0
        }
    }
    else if op == LUA_OPDIV || op == LUA_OPIDIV || op == LUA_OPMOD {
        // division by 0
        return if nvalue(v2) != 0 { 1 } else { 0 }
    }
    else {
        return 1 // everything else is valid
    }
}

/*
 ** Try to "constant-fold" an operation; return 1 iff successful.
 ** (In this case, 'e1' has the final result.)
 */
/**
 * Folds op (a LUA_OP constant) on numerals e1 and e2 into e1, unless it could raise or gives NaN or a float 0.
 *
 * @return 1 if folded, 0 (e1 unchanged) if not.
 */
constfolding :: fn(fs : ptr[mut FuncState], op : i32, e1 : ptr[mut expdesc], e2 : ptr[expdesc]) -> Result[i32, Thrown] {
    v1 : TValue
    v2 : TValue
    res : TValue
    if tonumeral(e1, &v1) == 0 || tonumeral(e2, &v2) == 0 || validop(op, &v1, &v2) == 0 {
        return .Ok(0) // non-numeric operands or not safe to fold
    }
    _ = luaO_rawarith(fsthread(fs), op, &v1, &v2, &res)? // does operation
    if ttisinteger(&res) {
        e1.k = .VKINT
        e1.u.ival = ivalue(&res)
    }
    else {
        // folds neither NaN nor 0.0 (to avoid problems with -0.0)
        n := fltvalue(&res)
        if luai_numisnan(n) || n == 0 {
            return .Ok(0)
        }
        e1.k = .VKFLT
        e1.u.nval = n
    }
    return .Ok(1)
}

/*
 ** Convert a BinOpr to an OpCode  (ORDER OPR - ORDER OP)
 */
/** The opcode as far from base as opr is from baser: ADD to SHR from OPR_ADD, or LT and LE from OPR_LT. */
binopr2op :: fn(opr : BinOpr, baser : BinOpr, base : OpCode) -> OpCode {
    lua_assert(baser <= opr && ((baser == .OPR_ADD && opr <= .OPR_SHR) || (baser == .OPR_LT && opr <= .OPR_LE)))
    return cast[OpCode](cast[u8]((cast[i32](opr) - cast[i32](baser)) + cast[i32](base)))
}

/*
 ** Convert a UnOpr to an OpCode  (ORDER OPR - ORDER OP)
 */
/** The opcode of unary operator opr: OP_UNM, OP_BNOT, OP_NOT or OP_LEN. */
unopr2op :: fn(opr : UnOpr) -> OpCode {
    return cast[OpCode](cast[u8]((cast[i32](opr) - cast[i32](UnOpr.OPR_MINUS)) + cast[i32](OpCode.OP_UNM)))
}

/*
 ** Convert a BinOpr to a tag method  (ORDER OPR - ORDER TM)
 */
/** The tag method of opr, ADD to SHR: TM_ADD to TM_SHR. */
binopr2TM :: fn(opr : BinOpr) -> TMS {
    lua_assert(.OPR_ADD <= opr && opr <= .OPR_SHR)
    return cast[TMS](cast[u8]((cast[i32](opr) - cast[i32](BinOpr.OPR_ADD)) + cast[i32](TMS.TM_ADD)))
}

/*
 ** Emit code for unary expressions that "produce values"
 ** (everything but 'not').
 ** Expression to produce final result will be encoded in 'e'.
 */
/** Makes e 'op e', a VRELOC on line line, op being OP_UNM, OP_BNOT or OP_LEN. */
codeunexpval :: fn(fs : ptr[mut FuncState], op : OpCode, e : ptr[mut expdesc], line : i32) -> Result[void, Thrown] {
    r := luaK_exp2anyreg(fs, e)? // opcodes operate only on registers
    freeexp(fs, e)
    e.u.info = luaK_codeABC(fs, op, 0, r, 0)? // generate opcode
    e.k = .VRELOC // all those operations are relocatable
    luaK_fixline(fs, line)?
    return .Ok
}

/*
 ** Emit code for binary expressions that "produce values"
 ** (everything but logical operators 'and'/'or' and comparison
 ** operators).
 ** Expression to produce final result will be encoded in 'e1'.
 */
/**
 * Makes e1 'e1 op v2', a VRELOC on line line, followed by mmop for its metamethod (event, flip telling whether the
 * operands were swapped).
 */
finishbinexpval :: fn(
    fs : ptr[mut FuncState],
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    op : OpCode,
    v2 : i32,
    flip : i32,
    line : i32,
    mmop : OpCode,
    event : TMS
) -> Result[void, Thrown] {
    v1 := luaK_exp2anyreg(fs, e1)?
    pc := luaK_codeABCk(fs, op, 0, v1, v2, 0)?
    freeexps(fs, e1, e2)
    e1.u.info = pc
    e1.k = .VRELOC // all those operations are relocatable
    luaK_fixline(fs, line)?
    _ = luaK_codeABCk(fs, mmop, v1, v2, cast[i32](event), flip)? // metamethod
    luaK_fixline(fs, line)?
    return .Ok
}

/*
 ** Emit code for binary expressions that "produce values" over
 ** two registers.
 */
/** Makes e1 'e1 opr e2' over two registers (ADD to SHR), with OP_MMBIN. */
codebinexpval :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    op := binopr2op(opr, .OPR_ADD, .OP_ADD)
    v2 := luaK_exp2anyreg(fs, e2)? // make sure 'e2' is in a register
    // 'e1' must be already in a register or it is a constant
    lua_assert((.VNIL <= e1.k && e1.k <= .VKSTR) || e1.k == .VNONRELOC || e1.k == .VRELOC)
    lua_assert(.OP_ADD <= op && op <= .OP_SHR)
    finishbinexpval(fs, e1, e2, op, v2, 0, line, .OP_MMBIN, binopr2TM(opr))?
    return .Ok
}

/*
 ** Code binary operators with immediate operands.
 */
/** Makes e1 'e1 op e2', e2 an integer fitting sC as an immediate, with OP_MMBINI. */
codebini :: fn(
    fs : ptr[mut FuncState],
    op : OpCode,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32,
    event : TMS
) -> Result[void, Thrown] {
    v2 := int2sC(cast[i32](e2.u.ival)) // immediate operand
    lua_assert(e2.k == .VKINT)
    finishbinexpval(fs, e1, e2, op, v2, flip, line, .OP_MMBINI, event)?
    return .Ok
}

/*
 ** Code binary operators with K operand.
 */
/** Makes e1 'e1 opr e2', e2 a VK, with the K opcode and OP_MMBINK. */
codebinK :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32
) -> Result[void, Thrown] {
    event := binopr2TM(opr)
    v2 := e2.u.info // K index
    op := binopr2op(opr, .OPR_ADD, .OP_ADDK)
    finishbinexpval(fs, e1, e2, op, v2, flip, line, .OP_MMBINK, event)?
    return .Ok
}

/*
 * Try to code a binary operator negating its second operand.
 ** For the metamethod, 2nd operand must keep its original value.
 ** As a special case, avoid the optimization for (exp - 0), because
 ** (-0.0 - 0) is -0.0, while (-0.0 + 0) is +0.0.
 */
/**
 * Makes e1 'e1 op -e2' when e2 is a literal integer whose value and negation fit sC; OP_MMBINI keeps e2's own value.
 * Not for 'exp - 0', which must stay a subtraction so -0.0 - 0 keeps its sign.
 *
 * @return 1 if coded, 0 (nothing emitted) if not.
 */
finishbinexpneg :: fn(
    fs : ptr[mut FuncState],
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    op : OpCode,
    line : i32,
    event : TMS
) -> Result[i32, Thrown] {
    if isKint(e2) == 0 {
        return .Ok(0) // not an integer constant
    }
    else {
        i2 := e2.u.ival
        if !(fitsC(i2) != 0 && fitsC(-i2) != 0) {
            return .Ok(0) // not in the proper range
        }
        // Upstream: 5.5.1 bug 3 (commit b35736b9d7)
        if event == TMS.TM_SUB && i2 == 0 {
            return .Ok(0) // do not optimize (exp - 0)
        }
        else {
            // operating a small integer constant
            v2 := cast[i32](i2)
            finishbinexpval(fs, e1, e2, op, int2sC(-v2), 0, line, .OP_MMBINI, event)?
            // correct metamethod argument
            SETARG_B(codeat(fs, fs.pc - 1), int2sC(v2))
            return .Ok(1) // successfully coded
        }
    }
}

/** Swaps e1 and e2. */
swapexps :: fn(e1 : ptr[mut expdesc], e2 : ptr[mut expdesc]) {
    temp := e1^
    e1^ = e2^
    e2^ = temp // swap 'e1' and 'e2'
}

/*
 ** Code binary operators with no constant operand.
 */
/** Makes e1 'e1 opr e2' over registers, swapping them back first when flip is 1. */
codebinNoK :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32
) -> Result[void, Thrown] {
    if flip != 0 {
        swapexps(e1, e2) // back to original order
    }
    codebinexpval(fs, opr, e1, e2, line)? // use standard operators
    return .Ok
}

/*
 ** Code arithmetic operators ('+', '-', ...). If second operand is a
 ** constant in the proper range, use variant opcodes with K operands.
 */
/** Makes e1 'e1 opr e2': with a K opcode when e2 is a numeral that makes a VK, else over registers. */
codearith :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32
) -> Result[void, Thrown] {
    if tonumeral(e2, null) != 0 && luaK_exp2K(fs, e2)? != 0 {
        // K operand?
        codebinK(fs, opr, e1, e2, flip, line)?
    }
    else {
        // 'e2' is neither an immediate nor a K operand
        codebinNoK(fs, opr, e1, e2, flip, line)?
    }
    return .Ok
}

/*
 ** Code commutative operators ('+', '*'). If first operand is a
 ** numeric constant, change order of operands to try to use an
 ** immediate or K operator.
 */
/** Makes e1 'e1 op e2' for + or *, a numeral first operand moved second for OP_ADDI or a K opcode. */
codecommutative :: fn(
    fs : ptr[mut FuncState],
    op : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    flip : i32 = 0
    if tonumeral(e1, null) != 0 {
        // is first operand a numeric constant?
        swapexps(e1, e2) // change order
        flip = 1
    }
    if op == .OPR_ADD && isSCint(e2) != 0 {
        // immediate operand?
        codebini(fs, .OP_ADDI, e1, e2, flip, line, .TM_ADD)?
    }
    else {
        codearith(fs, op, e1, e2, flip, line)?
    }
    return .Ok
}

/*
 ** Code bitwise operations; they are all commutative, so the function
 ** tries to put an integer constant as the 2nd operand (a K operand).
 */
/** Makes e1 'e1 opr e2' for &, | or ~, an integer constant moved second for a K opcode. */
codebitwise :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    flip : i32 = 0
    if e1.k == .VKINT {
        swapexps(e1, e2) // 'e2' will be the constant operand
        flip = 1
    }
    if e2.k == .VKINT && luaK_exp2K(fs, e2)? != 0 {
        // K operand?
        codebinK(fs, opr, e1, e2, flip, line)?
    }
    else {
        // no constants
        codebinNoK(fs, opr, e1, e2, flip, line)?
    }
    return .Ok
}

/*
 ** Emit code for order comparisons. When using an immediate operand,
 ** 'isfloat' tells whether the original value was a float.
 */
/** Makes e1 the VJMP of 'e1 opr e2', opr OPR_LT or OPR_LE: with an immediate when either is a small numeral. */
codeorder :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc]
) -> Result[void, Thrown] {
    r1 : i32
    r2 : i32
    im : i32
    isfloat : i32 = 0
    op : OpCode
    if isSCnumber(e2, &im, &isfloat) != 0 {
        // use immediate operand
        r1 = luaK_exp2anyreg(fs, e1)?
        r2 = im
        op = binopr2op(opr, .OPR_LT, .OP_LTI)
    }
    else if isSCnumber(e1, &im, &isfloat) != 0 {
        // transform (A < B) to (B > A) and (A <= B) to (B >= A)
        r1 = luaK_exp2anyreg(fs, e2)?
        r2 = im
        op = binopr2op(opr, .OPR_LT, .OP_GTI)
    }
    else {
        // regular case, compare two registers
        r1 = luaK_exp2anyreg(fs, e1)?
        r2 = luaK_exp2anyreg(fs, e2)?
        op = binopr2op(opr, .OPR_LT, .OP_LT)
    }
    freeexps(fs, e1, e2)
    e1.u.info = condjump(fs, op, r1, r2, isfloat, 1)?
    e1.k = .VJMP
    return .Ok
}

/*
 ** Emit code for equality comparisons ('==', '~=').
 ** 'e1' was already put as RK by 'luaK_infix'.
 */
/** Makes e1 the VJMP of 'e1 opr e2', opr OPR_EQ or OPR_NE: OP_EQI, OP_EQK or OP_EQ. */
codeeq :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc]
) -> Result[void, Thrown] {
    r1 : i32
    r2 : i32
    im : i32
    isfloat : i32 = 0 // not needed here, but kept for symmetry
    op : OpCode
    if e1.k != .VNONRELOC {
        lua_assert(e1.k == .VK || e1.k == .VKINT || e1.k == .VKFLT)
        swapexps(e1, e2)
    }
    r1 = luaK_exp2anyreg(fs, e1)? // 1st expression must be in register
    if isSCnumber(e2, &im, &isfloat) != 0 {
        op = .OP_EQI
        r2 = im // immediate operand
    }
    else if exp2RK(fs, e2)? != 0 {
        // 2nd expression is constant?
        op = .OP_EQK
        r2 = e2.u.info // constant index
    }
    else {
        op = .OP_EQ // will compare two registers
        r2 = luaK_exp2anyreg(fs, e2)?
    }
    freeexps(fs, e1, e2)
    e1.u.info = condjump(fs, op, r1, r2, isfloat, if opr == .OPR_EQ { 1 } else { 0 })?
    e1.k = .VJMP
    return .Ok
}

/*
 ** Apply prefix operation 'op' to expression 'e'.
 */
/** Makes e 'opr e' on line line: folded for a numeral when it can be. */
luaK_prefix :: fn(fs : ptr[mut FuncState], opr : UnOpr, e : ptr[mut expdesc], line : i32) -> Result[void, Thrown] {
    // Upstream: a static const
    ef := expdesc.{k = .VKINT, t = NO_JUMP, f = NO_JUMP}
    luaK_dischargevars(fs, e)?
    switch opr {
        case .OPR_MINUS, .OPR_BNOT:
            // use 'ef' as fake 2nd operand
            if constfolding(fs, cast[i32](opr) + LUA_OPUNM, e, &ef)? != 0 {
                break
            }
            // else
            codeunexpval(fs, unopr2op(opr), e, line)?
        case .OPR_LEN: codeunexpval(fs, unopr2op(opr), e, line)?
        case .OPR_NOT: codenot(fs, e)?
        case _: lua_assert(false)
    }
    return .Ok
}

/*
 ** Process 1st operand 'v' of binary operation 'op' before reading
 ** 2nd operand.
 */
/** Readies v, the first operand of op, before the second is read. */
luaK_infix :: fn(fs : ptr[mut FuncState], op : BinOpr, v : ptr[mut expdesc]) -> Result[void, Thrown] {
    luaK_dischargevars(fs, v)?
    switch op {
        case .OPR_AND: luaK_goiftrue(fs, v)? // go ahead only if 'v' is true
        case .OPR_OR: luaK_goiffalse(fs, v)? // go ahead only if 'v' is false
        case .OPR_CONCAT: luaK_exp2nextreg(fs, v)? // operand must be on the stack
        case .OPR_ADD, .OPR_SUB, .OPR_MUL, .OPR_DIV, .OPR_IDIV, .OPR_MOD, .OPR_POW, .OPR_BAND, .OPR_BOR, .OPR_BXOR,
            .OPR_SHL, .OPR_SHR:
            if tonumeral(v, null) == 0 {
                _ = luaK_exp2anyreg(fs, v)?
            }
        /*
         * else keep numeral, which may be folded or used as an immediate
         * operand
         */
        case .OPR_EQ, .OPR_NE:
            if tonumeral(v, null) == 0 {
                _ = exp2RK(fs, v)?
            }
        // else keep numeral, which may be an immediate operand
        case .OPR_LT, .OPR_LE, .OPR_GT, .OPR_GE:
            dummy : i32
            dummy2 : i32
            if isSCnumber(v, &dummy, &dummy2) == 0 {
                _ = luaK_exp2anyreg(fs, v)?
            }
        // else keep numeral, which may be an immediate operand
        case _: lua_assert(false)
    }
    return .Ok
}

/*
 ** Create code for '(e1 .. e2)'.
 ** For '(e1 .. e2.1 .. e2.2)' (which is '(e1 .. (e2.1 .. e2.2))',
 ** because concatenation is right associative), merge both CONCATs.
 */
/** Makes e1 'e1 .. e2', e2 in the register after e1's: one more operand of e2's CONCAT when e2 is one. */
codeconcat :: fn(
    fs : ptr[mut FuncState],
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    previous := previousinstruction(fs)
    if previous is_some && GET_OPCODE(bit_cast[ptr[mut Instruction]](previous)^) == .OP_CONCAT {
        // is 'e2' a concatenation?
        ie2 := bit_cast[ptr[mut Instruction]](previous)
        n := GETARG_B(ie2^) // # of elements concatenated in 'e2'
        lua_assert(e1.u.info + 1 == GETARG_A(ie2^))
        freeexp(fs, e2)
        SETARG_A(ie2, e1.u.info) // correct first element ('e1')
        SETARG_B(ie2, n + 1) // will concatenate one more element
    }
    else {
        // 'e2' is not a concatenation
        _ = luaK_codeABC(fs, .OP_CONCAT, e1.u.info, 2, 0)? // new concat opcode
        freeexp(fs, e2)
        luaK_fixline(fs, line)?
    }
    return .Ok
}

/*
 ** Finalize code for binary operation, after reading 2nd operand.
 */
/** Makes e1 'e1 opr e2' on line line, e1 readied by luaK_infix: folded when both are numerals and it can be. */
luaK_posfix :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    luaK_dischargevars(fs, e2)?
    if foldbinop(opr) && constfolding(fs, cast[i32](opr) + LUA_OPADD, e1, e2)? != 0 {
        return .Ok // done by folding
    }
    switch opr {
        case .OPR_AND:
            lua_assert(e1.t == NO_JUMP) // list closed by 'luaK_infix'
            luaK_concat(fs, &e2.f, e1.f)?
            e1^ = e2^
        case .OPR_OR:
            lua_assert(e1.f == NO_JUMP) // list closed by 'luaK_infix'
            luaK_concat(fs, &e2.t, e1.t)?
            e1^ = e2^
        case .OPR_CONCAT:
            // e1 .. e2
            luaK_exp2nextreg(fs, e2)?
            codeconcat(fs, e1, e2, line)?
        case .OPR_ADD, .OPR_MUL: codecommutative(fs, opr, e1, e2, line)?
        case .OPR_SUB:
            if finishbinexpneg(fs, e1, e2, .OP_ADDI, line, .TM_SUB)? != 0 {
                break // coded as (r1 + -I)
            }
            // ELSE
            codearith(fs, opr, e1, e2, 0, line)?
        case .OPR_DIV, .OPR_IDIV, .OPR_MOD, .OPR_POW: codearith(fs, opr, e1, e2, 0, line)?
        case .OPR_BAND, .OPR_BOR, .OPR_BXOR: codebitwise(fs, opr, e1, e2, line)?
        case .OPR_SHL:
            if isSCint(e1) != 0 {
                swapexps(e1, e2)
                codebini(fs, .OP_SHLI, e1, e2, 1, line, .TM_SHL)? // I << r2
            }
            else if finishbinexpneg(fs, e1, e2, .OP_SHRI, line, .TM_SHL)? != 0 {
                // coded as (r1 >> -I)
            }
            else {
                // regular case (two registers)
                codebinexpval(fs, opr, e1, e2, line)?
            }
        case .OPR_SHR:
            if isSCint(e2) != 0 {
                codebini(fs, .OP_SHRI, e1, e2, 0, line, .TM_SHR)? // r1 >> I
            }
            else {
                // regular case (two registers)
                codebinexpval(fs, opr, e1, e2, line)?
            }
        case .OPR_EQ, .OPR_NE: codeeq(fs, opr, e1, e2)?
        case .OPR_GT, .OPR_GE:
            // '(a > b)' <=> '(b < a)';  '(a >= b)' <=> '(b <= a)'
            swapexps(e1, e2)
            lt := cast[BinOpr](cast[u8]((cast[i32](opr) - cast[i32](BinOpr.OPR_GT)) + cast[i32](BinOpr.OPR_LT)))
            codeorder(fs, lt, e1, e2)?
        case .OPR_LT, .OPR_LE: codeorder(fs, opr, e1, e2)?
        case _: lua_assert(false)
    }
    return .Ok
}

/*
 ** Change line information associated with current position, by removing
 ** previous info and adding it again with new line.
 */
/** Makes line the line of the last instruction coded (savelineinfo's raises). */
luaK_fixline :: fn(fs : ptr[mut FuncState], line : i32) -> Result[void, Thrown] {
    removelastlineinfo(fs)
    savelineinfo(fs, fsproto(fs), line)?
    return .Ok
}

/**
 * Sets the OP_NEWTABLE at pc, and the OP_EXTRAARG after it, to make a table in register ra with room for asize array
 * elements and hsize hash ones.
 */
luaK_settablesize :: fn(fs : ptr[mut FuncState], pc : i32, ra : i32, asize : i32, hsize : i32) {
    inst := codeat(fs, pc)
    extra := asize / (MAXARG_vC + 1) // higher bits of array size
    rc := asize % (MAXARG_vC + 1) // lower bits of array size
    k : i32 = if extra > 0 { 1 } else { 0 } // true iff needs extra argument
    // Upstream: hsize itself, a parameter here
    hlog : i32 = if hsize != 0 { cast[i32](luaO_ceillog2(cast[u32](hsize))) + 1 } else { 0 }
    inst^ = CREATE_vABCk(.OP_NEWTABLE, ra, hlog, rc, k)
    codeat(fs, pc + 1)^ = CREATE_Ax(.OP_EXTRAARG, extra)
}

/*
 ** Emit a SETLIST instruction.
 ** 'base' is register that keeps table;
 ** 'nelems' is #table plus those to be stored now;
 ** 'tostore' is number of values (in registers 'base + 1',...) to add to
 ** table (or LUA_MULTRET to add up to stack top).
 */
/** Emits an OP_SETLIST (with an OP_EXTRAARG past MAXARG_vC elements), and frees the registers above base. */
luaK_setlist :: fn(fs : ptr[mut FuncState], base : i32, nelems : i32, tostore : i32) -> Result[void, Thrown] {
    lua_assert(tostore != 0)
    count := if tostore == LUA_MULTRET { 0 } else { tostore } // Upstream: tostore itself
    if nelems <= MAXARG_vC {
        _ = luaK_codevABCk(fs, .OP_SETLIST, base, count, nelems, 0)?
    }
    else {
        extra := nelems / (MAXARG_vC + 1)
        low := nelems % (MAXARG_vC + 1) // Upstream: nelems %= ...
        _ = luaK_codevABCk(fs, .OP_SETLIST, base, count, low, 1)?
        _ = codeextraarg(fs, extra)?
    }
    fs.freereg = cast[lu_byte](base + 1) // free registers with list values
    return .Ok
}

/*
 ** return the final target of a jump (skipping jumps to jumps)
 */
/** Where the jump at i ends up, following up to 100 jumps to jumps; i itself when it's no jump. */
// Upstream: code is an Instruction *; a view here
finaltarget :: fn(code : Instruction[], i : i32) -> i32 {
    at := i // Upstream: i itself, a parameter here
    for count in 0..<100 {
        // avoid infinite loops
        if at < 0 || cast[usize](at) >= code.count {
            abort_state("a jump past the code's end") // Bounds: fixjump checked each jump stays in the code
        }
        pc := code[cast[usize](at)]
        if GET_OPCODE(pc) != .OP_JMP {
            break
        }
        else {
            at += GETARG_sJ(pc) + 1
        }
    }
    return at
}

/*
 ** Do a final pass over the code of a function, doing small peephole
 ** optimizations and adjustments.
 */
/**
 * The last pass over fs's code: returns that must close upvalues or restore hidden varargs, vararg reads from a vararg
 * table, and jumps to jumps sent to their final target.
 *
 * @return Raises "control structure too long" when a final target is too far.
 */
luaK_finish :: fn(fs : ptr[mut FuncState]) -> Result[void, Thrown] {
    p := fsproto(fs)
    if (p.flag & PF_VATAB) != 0 {
        // will it use a vararg table?
        p.flag &= ~cast[lu_byte](PF_VAHID) // then it will not use hidden args.
    }
    for i in 0..<fs.pc {
        pc := codeat(fs, i)
        lua_assert(i == 0 || luaP_isOT(codeat(fs, i - 1)^) == luaP_isIT(pc^))
        switch GET_OPCODE(pc^) {
            case .OP_RETURN0, .OP_RETURN1:
                if !(fs.needclose != 0 || (p.flag & PF_VAHID) != 0) {
                    break // no extra work
                }
                // else use OP_RETURN to do the extra work
                SET_OPCODE(pc, .OP_RETURN)
            #fall_through
            case .OP_RETURN, .OP_TAILCALL:
                if fs.needclose != 0 {
                    SETARG_k(pc, 1) // signal that it needs to close
                }
                if (p.flag & PF_VAHID) != 0 {
                    // does it use hidden arguments?
                    SETARG_C(pc, cast[i32](p.numparams) + 1) // signal that
                }
            case .OP_GETVARG:
                if (p.flag & PF_VATAB) != 0 {
                    // function has a vararg table?
                    SET_OPCODE(pc, .OP_GETTABLE) // must get vararg there
                }
            case .OP_VARARG:
                if (p.flag & PF_VATAB) != 0 {
                    // function has a vararg table?
                    SETARG_k(pc, 1) // must get vararg there
                }
            case .OP_JMP:
                // to optimize jumps to jumps
                target := finaltarget(p.code, i)
                fixjump(fs, i, target)? // jump directly to final target
            case _: {}
        }
    }
    return .Ok
}
