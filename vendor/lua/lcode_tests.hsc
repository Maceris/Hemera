package lua

import compiler from "base:compiler"
import math from "std:math"
import testing from "std:testing"

/*
 * Tests of lcode.hsc, and of lvm.hsc's luaV_equalobj and luaV_rawequalobj, which it needs: code generated on a
 * FuncState and Proto built by hand, as open_func leaves them, with upstream's lcode.c as the expectation. Tests that
 * free a register reach lparser's luaY_nvarstack, so they wait for LPARSER_PORTED; they keep nactvar 0, so every
 * register is a temporary. The parser's own tests compile whole chunks through parse_chunk.
 */

/** A hand-built compile: a LexState with its Dyndata, and a FuncState coding a new Proto with its kcache. */
CodeFixture :: struct {
    counted : CountedState,
    L       : ptr[mut lua_State],
    ls      : ptr[mut LexState],
    fs      : ptr[mut FuncState],
    f       : ptr[mut Proto],
}

/** A new state and a FuncState on it as open_func leaves one for a main chunk: no code, no constants, line 1. */
open_code :: fn() -> CodeFixture {
    counted := open_counted(0)
    L := counted.L or_else abort_state("no state")
    /*
     * the Proto and kcache below are anchored nowhere, as the parser anchors them (luaY_parser's closure, open_func's
     * stack slot): no collection may run while the fixture is open, a LUA_HARDMEMTESTS one at each new key included
     */
    G(L).gcstp |= GCSTPGC
    ls := test_ok(luaM_new(L, LexState))
    ls.L = L
    ls.dyd = test_ok(luaM_new(L, Dyndata))
    ls.lastline = 1
    fs := test_ok(newfuncstate(ls))
    f := test_ok(luaF_newproto(L))
    fs.f = f
    fs.ls = lexstate_handle(ls)
    fs.kcache = test_ok(luaH_new(L))
    ls.fs = fs
    return CodeFixture.{counted = counted, L = L, ls = ls, fs = fs, f = f}
}

/** Frees what open_code made (the Proto and kcache with the state) and checks every block was given back. */
close_code :: fn(t : ptr[mut testing.T], fx : ptr[mut CodeFixture], location := #caller_location) {
    dyd := bit_cast[ptr[mut Dyndata]](fx.ls.dyd)
    releasefuncstate(fx.ls, fx.fs)
    luaY_freeframes(fx.L, dyd)
    luaM_freearray(fx.L, dyd.actvar.arr)
    luaM_free(fx.L, dyd)
    luaM_free(fx.L, fx.ls)
    close_counted(t, fx.counted, location)
}

/** An expression of kind k with info i and no jumps (lparser's init_exp). */
exp_of :: fn(k : expkind, i : i32) -> expdesc {
    e := expdesc.{k = k, t = NO_JUMP, f = NO_JUMP}
    e.u.info = i
    return e
}

/** A literal integer expression. */
kint_exp :: fn(i : lua_Integer) -> expdesc {
    e := expdesc.{k = .VKINT, t = NO_JUMP, f = NO_JUMP}
    e.u.ival = i
    return e
}

/** A literal float expression. */
kflt_exp :: fn(n : lua_Number) -> expdesc {
    e := expdesc.{k = .VKFLT, t = NO_JUMP, f = NO_JUMP}
    e.u.nval = n
    return e
}

/** A literal string expression of text, interned in fx's state. */
kstr_exp :: fn(fx : ptr[CodeFixture], text : string) -> expdesc {
    e := expdesc.{k = .VKSTR, t = NO_JUMP, f = NO_JUMP}
    e.u.strval = test_ok(luaS_new(fx.L, text))
    return e
}

/** Instruction pc of fx's code. */
inst :: fn(fx : ptr[CodeFixture], pc : i32) -> Instruction {
    return codeat(fx.fs, pc)^
}

/** Whether instruction pc of fx's code has opcode op. */
is_op :: fn(fx : ptr[CodeFixture], pc : i32, op : OpCode) -> bool {
    return pc < fx.fs.pc && GET_OPCODE(inst(fx, pc)) == op
}

/** The line information byte of instruction pc: a difference, or ABSLINEINFO. */
lineat :: fn(fx : ptr[CodeFixture], pc : i32) -> i32 {
    if pc < 0 || cast[usize](pc) >= fx.f.lineinfo.count {
        abort_state("no line information for pc")
    }
    return cast[i32](fx.f.lineinfo[cast[usize](pc)])
}

/** Absolute line entry i. */
absat :: fn(fx : ptr[CodeFixture], i : i32) -> AbsLineInfo {
    if i < 0 || cast[usize](i) >= fx.f.abslineinfo.count {
        abort_state("no absolute line entry i")
    }
    return fx.f.abslineinfo[cast[usize](i)]
}

/** A numeral operand for the folding tests: an integer, or a float when isfloat. */
Num :: struct {
    isfloat : bool,
    i : lua_Integer,
    n : lua_Number,
}

/** The integer numeral i. */
numi :: fn(i : lua_Integer) -> Num {
    return Num.{isfloat = false, i = i}
}

/** The float numeral n. */
numf :: fn(n : lua_Number) -> Num {
    return Num.{isfloat = true, n = n}
}

/** num as an expression. */
num_exp :: fn(num : Num) -> expdesc {
    return if num.isfloat { kflt_exp(num.n) } else { kint_exp(num.i) }
}

/** luaK_posfix(opr) on a and b; gives e1 after it. */
posfix_nums :: fn(fx : ptr[CodeFixture], opr : BinOpr, a : Num, b : Num) -> expdesc {
    e1 := num_exp(a)
    e2 := num_exp(b)
    test_done(luaK_posfix(fx.fs, opr, &e1, &e2, 1))
    return e1
}

/** Expects posfix(opr) on a and b to fold to the integer want. */
folds_to_int :: fn(
    t : ptr[mut testing.T],
    fx : ptr[CodeFixture],
    opr : BinOpr,
    a : Num,
    b : Num,
    want : lua_Integer,
    why : string
) {
    r := posfix_nums(fx, opr, a, b)
    testing.expect(t, r.k == .VKINT && r.u.ival == want, why)
}

/** Expects posfix(opr) on a and b to fold to the float want. */
folds_to_float :: fn(
    t : ptr[mut testing.T],
    fx : ptr[CodeFixture],
    opr : BinOpr,
    a : Num,
    b : Num,
    want : lua_Number,
    why : string
) {
    r := posfix_nums(fx, opr, a, b)
    testing.expect(t, r.k == .VKFLT && r.u.nval == want, why)
}

/** Expects constfolding(op) on a and b to refuse, leaving e1 as it was. */
refuses_to_fold :: fn(t : ptr[mut testing.T], fx : ptr[CodeFixture], op : i32, a : Num, b : Num, why : string) {
    e1 := num_exp(a)
    e2 := num_exp(b)
    testing.expect_eq(t, test_ok(constfolding(fx.fs, op, &e1, &e2)), 0, why)
    testing.expect(t, e1.k == num_exp(a).k && e1.u.ival == num_exp(a).u.ival, "e1 is left as it was")
}

/**
 * Arithmetic and bitwise operators on numerals fold as Lua computes them: integers stay integers, / and ^ give floats.
 */
folds_operators_on_numerals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    folds_to_int(t, &fx, .OPR_ADD, numi(2), numi(3), 5, "2 + 3 is the integer 5")
    folds_to_int(t, &fx, .OPR_SUB, numi(3), numi(5), -2, "3 - 5 is -2")
    folds_to_float(t, &fx, .OPR_MUL, numf(1.5), numi(2), 3.0, "1.5 * 2 is the float 3.0")
    folds_to_int(t, &fx, .OPR_IDIV, numi(7), numi(2), 3, "7 // 2 is 3")
    folds_to_int(t, &fx, .OPR_MOD, numi(-7), numi(3), 2, "-7 mod 3 takes the divisor's sign: 2")
    folds_to_float(t, &fx, .OPR_DIV, numi(7), numi(2), 3.5, "7 / 2 is the float 3.5")
    folds_to_float(t, &fx, .OPR_POW, numi(2), numi(10), 1024.0, "2 ^ 10 is the float 1024.0")
    folds_to_int(t, &fx, .OPR_SHL, numi(1), numi(4), 16, "1 << 4 is 16")
    folds_to_int(t, &fx, .OPR_SHR, numi(-1), numi(63), 1, "-1 >> 63 is a logical shift: 1")
    folds_to_int(t, &fx, .OPR_BAND, numf(6.0), numi(3), 2, "6.0 & 3: an integral float converts, giving 2")
    folds_to_int(t, &fx, .OPR_BXOR, numi(5), numi(3), 6, "5 ~ 3 is 6")
    folds_to_int(t, &fx, .OPR_SUB, numi(2), numi(2), 0, "an integer 0 folds (only a float 0 doesn't)")
    folds_to_int(
        t,
        &fx,
        .OPR_ADD,
        numi(LUA_MAXINTEGER),
        numi(1),
        LUA_MININTEGER,
        "integer overflow wraps, as at run time"
    )
    testing.expect_eq(t, fx.fs.pc, 0, "folding emits no code")
    close_code(t, &fx)
    return .Ok
}

/** constfolding gives up, leaving e1 as it was, where folding could raise, or give NaN or a float 0 (-0.0's sign). */
doesnt_fold_what_could_raise_or_lose_a_sign #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    refuses_to_fold(t, &fx, LUA_OPIDIV, numi(1), numi(0), "1 // 0 raises")
    refuses_to_fold(t, &fx, LUA_OPMOD, numi(1), numi(0), "1 mod 0 raises")
    refuses_to_fold(t, &fx, LUA_OPDIV, numi(1), numi(0), "1 / 0 has a 0 divisor, even giving inf")
    refuses_to_fold(t, &fx, LUA_OPIDIV, numf(1.0), numf(0.0), "a float 0 divisor too")
    refuses_to_fold(t, &fx, LUA_OPBOR, numf(1.5), numi(1), "1.5 | 1: 1.5 has no integer value")
    refuses_to_fold(t, &fx, LUA_OPSHL, numi(1), numf(0.5), "1 << 0.5: neither has 0.5")
    refuses_to_fold(t, &fx, LUA_OPSUB, numf(0.5), numf(0.5), "0.5 - 0.5 is a float 0")
    refuses_to_fold(t, &fx, LUA_OPMUL, numf(-1.0), numf(0.0), "-1.0 * 0.0 is -0.0")
    refuses_to_fold(t, &fx, LUA_OPSUB, numf(math.infinity_64()), numf(math.infinity_64()), "inf - inf is NaN")
    nonnumeral := exp_of(.VNONRELOC, 0)
    two := kint_exp(2)
    testing.expect_eq(t, test_ok(constfolding(fx.fs, LUA_OPADD, &nonnumeral, &two)), 0, "a register isn't a numeral")
    jumpy := kint_exp(2)
    jumpy.t = 4
    testing.expect_eq(t, test_ok(constfolding(fx.fs, LUA_OPADD, &jumpy, &two)), 0, "a numeral with jumps isn't one")
    testing.expect_eq(t, fx.fs.pc, 0, "nothing was emitted")
    close_code(t, &fx)
    return .Ok
}

/** Expects posfix(opr) on a and b to fold to a float whose bits, as an i64, are want. */
folds_to_bits :: fn(
    t : ptr[mut testing.T],
    fx : ptr[CodeFixture],
    opr : BinOpr,
    a : Num,
    b : Num,
    want : i64,
    why : string
) {
    r := posfix_nums(fx, opr, a, b)
    testing.expect(t, r.k == .VKFLT, why)
    testing.expect_eq(t, bit_cast[i64](r.u.nval), want, why)
}

/**
 * Folded floats are the C build's, bit for bit: a listing prints floats with "%.14g" only, so it can't show a last
 * bit gone astray in pow, fmod or floor. Each expected value is what the C build's lua.exe gives for the same
 * expression, as string.unpack("i8", string.pack("d", x)); infinities, the smallest subnormal and fmod's sign rule
 * included.
 */
folds_floats_bit_for_bit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    folds_to_bits(t, &fx, .OPR_POW, numi(2), numf(0.5), 4609047870845172685, "2^0.5")
    folds_to_bits(t, &fx, .OPR_POW, numi(10), numi(-2), 4576918229304087675, "10^-2")
    folds_to_bits(t, &fx, .OPR_POW, numi(3), numf(1.5), 4617536365956053376, "3^1.5")
    folds_to_bits(t, &fx, .OPR_POW, numf(1.1), numi(100), 4668801586081217429, "1.1^100")
    folds_to_bits(t, &fx, .OPR_POW, numi(0), numi(-1), 9218868437227405312, "0^-1 is inf")
    folds_to_bits(t, &fx, .OPR_POW, numi(7), numf(0.3333), 4611293336547217462, "7^0.3333")
    folds_to_bits(t, &fx, .OPR_POW, numi(2), numi(-1074), 1, "2^-1074, the smallest subnormal")
    folds_to_bits(t, &fx, .OPR_POW, numf(1.0000001), numf(1e9), 5256625748023871378, "1.0000001^1e9")
    folds_to_bits(t, &fx, .OPR_POW, numi(-2), numi(3), -4602678819172646912, "(-2)^3")
    folds_to_bits(t, &fx, .OPR_POW, numi(9), numf(0.5), 4613937818241073152, "9^0.5 is sqrt's 3.0")
    folds_to_bits(t, &fx, .OPR_MOD, numi(-5), numf(math.infinity_64()), 9218868437227405312, "-5 % inf is inf")
    folds_to_bits(t, &fx, .OPR_MOD, numf(5.5), numi(-2), -4620693217682128896, "5.5 % -2 takes the divisor's sign")
    folds_to_bits(t, &fx, .OPR_MOD, numf(-5.5), numi(2), 4602678819172646912, "-5.5 % 2 too")
    folds_to_bits(t, &fx, .OPR_MOD, numf(5.3), numf(0.1), 4591870180066957688, "5.3 % 0.1, fmod's exact remainder")
    folds_to_bits(t, &fx, .OPR_IDIV, numf(7.5), numi(2), 4613937818241073152, "7.5 // 2 is floor's 3.0")
    folds_to_bits(t, &fx, .OPR_IDIV, numf(-7.5), numi(2), -4607182418800017408, "-7.5 // 2 is -4.0")
    folds_to_bits(t, &fx, .OPR_DIV, numi(1), numi(3), 4599676419421066581, "1 / 3")
    folds_to_bits(t, &fx, .OPR_MUL, numf(0.1), numi(3), 4599075939470750516, "0.1 * 3")
    folds_to_bits(t, &fx, .OPR_MUL, numf(1e308), numi(10), 9218868437227405312, "1e308 * 10 overflows to inf")
    close_code(t, &fx)
    return .Ok
}

/**
 * Integer folding at its edges, as lvm.c's luaV_idiv, luaV_mod and luaV_shiftl compute them: minint // -1 and
 * minint % -1 (which C would trap on), shifts by 64 or more either way, wrapping, and the floats that do and don't
 * have an integer value for a bitwise operator.
 */
folds_integer_edges #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    folds_to_int(t, &fx, .OPR_IDIV, numi(LUA_MININTEGER), numi(-1), LUA_MININTEGER, "minint // -1 wraps")
    folds_to_int(t, &fx, .OPR_MOD, numi(LUA_MININTEGER), numi(-1), 0, "minint % -1 is 0")
    folds_to_int(t, &fx, .OPR_SHL, numi(1), numi(64), 0, "1 << 64 shifts everything out")
    folds_to_int(t, &fx, .OPR_SHR, numi(1), numi(64), 0, "1 >> 64 too")
    folds_to_int(t, &fx, .OPR_SHL, numi(1), numi(-1), 0, "1 << -1 is 1 >> 1")
    folds_to_int(t, &fx, .OPR_SHL, numi(1), numi(63), LUA_MININTEGER, "1 << 63 is minint")
    folds_to_int(t, &fx, .OPR_SHR, numi(1), numi(LUA_MININTEGER), 0, "1 >> minint, a shift whose negation wraps")
    folds_to_int(t, &fx, .OPR_SHL, numi(1), numi(LUA_MININTEGER), 0, "1 << minint")
    folds_to_int(t, &fx, .OPR_BOR, numf(-9223372036854775808.0), numi(0), LUA_MININTEGER, "-2^63 | 0 converts")
    folds_to_int(t, &fx, .OPR_MUL, numi(LUA_MININTEGER), numi(-1), LUA_MININTEGER, "minint * -1 wraps")
    folds_to_int(t, &fx, .OPR_SUB, numi(LUA_MININTEGER), numi(1), LUA_MAXINTEGER, "minint - 1 wraps")
    refuses_to_fold(t, &fx, LUA_OPBOR, numf(9223372036854775808.0), numi(0), "2^63 | 0: 2^63 has no integer")
    refuses_to_fold(t, &fx, LUA_OPMOD, numf(1.0), numf(0.0), "1.0 % 0.0 is NaN")
    refuses_to_fold(t, &fx, LUA_OPPOW, numf(-8.0), numf(0.5), "(-8)^0.5 is NaN")
    close_code(t, &fx)
    return .Ok
}

/** Unary minus and ~ fold on numerals; 'not' folds on every constant, nil and false giving true. */
prefix_folds_constants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    e := kint_exp(3)
    test_done(luaK_prefix(fx.fs, .OPR_MINUS, &e, 1))
    testing.expect(t, e.k == .VKINT && e.u.ival == -3, "-3")
    e = kint_exp(5)
    test_done(luaK_prefix(fx.fs, .OPR_BNOT, &e, 1))
    testing.expect(t, e.k == .VKINT && e.u.ival == -6, "~5 is -6")
    e = kflt_exp(2.5)
    test_done(luaK_prefix(fx.fs, .OPR_MINUS, &e, 1))
    testing.expect(t, e.k == .VKFLT && e.u.nval == -2.5, "-2.5")
    e = kint_exp(LUA_MININTEGER)
    test_done(luaK_prefix(fx.fs, .OPR_MINUS, &e, 1))
    testing.expect(t, e.k == .VKINT && e.u.ival == LUA_MININTEGER, "-minint wraps to itself")
    e = exp_of(.VNIL, 0)
    test_done(luaK_prefix(fx.fs, .OPR_NOT, &e, 1))
    testing.expect(t, e.k == .VTRUE, "not nil is true")
    e = exp_of(.VFALSE, 0)
    test_done(luaK_prefix(fx.fs, .OPR_NOT, &e, 1))
    testing.expect(t, e.k == .VTRUE, "not false is true")
    e = kint_exp(0)
    test_done(luaK_prefix(fx.fs, .OPR_NOT, &e, 1))
    testing.expect(t, e.k == .VFALSE, "not 0 is false: 0 is true in Lua")
    e = kstr_exp(&fx, "")
    test_done(luaK_prefix(fx.fs, .OPR_NOT, &e, 1))
    testing.expect(t, e.k == .VFALSE, "not '' is false")
    testing.expect_eq(t, fx.fs.pc, 0, "folding emits no code")
    close_code(t, &fx)
    return .Ok
}

/** luaK_exp2const gives the value of each constant kind, a <const>'s from its variable, and nothing for the rest. */
exp2const_gives_constants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    v : TValue
    e := exp_of(.VTRUE, 0)
    testing.expect(t, luaK_exp2const(fx.fs, &e, &v) == 1 && ttistrue(&v), "true")
    e = exp_of(.VFALSE, 0)
    testing.expect(t, luaK_exp2const(fx.fs, &e, &v) == 1 && ttisfalse(&v), "false")
    e = exp_of(.VNIL, 0)
    testing.expect(t, luaK_exp2const(fx.fs, &e, &v) == 1 && ttisnil(&v), "nil")
    e = kint_exp(7)
    testing.expect(t, luaK_exp2const(fx.fs, &e, &v) == 1 && ttisinteger(&v) && ivalue(&v) == 7, "an integer")
    e = kflt_exp(0.25)
    testing.expect(t, luaK_exp2const(fx.fs, &e, &v) == 1 && ttisfloat(&v) && fltvalue(&v) == 0.25, "a float")
    e = kstr_exp(&fx, "name")
    testing.expect(t, luaK_exp2const(fx.fs, &e, &v) == 1 && ttisstring(&v), "a string")
    testing.expect(t, getstring(tsvalue(&v)) == "name", "its text")
    // a <const> variable: its value is in its Vardesc
    dyd := bit_cast[ptr[mut Dyndata]](fx.ls.dyd)
    test_done(luaM_growvector(fx.L, &dyd.actvar.arr, 0, &dyd.actvar.size, 100, "variables"))
    if dyd.actvar.arr.count == 0 {
        abort_state("luaM_growvector made no room for a variable")
    }
    setivalue(&dyd.actvar.arr[0].k, 42)
    e = exp_of(.VCONST, 0)
    testing.expect(t, luaK_exp2const(fx.fs, &e, &v) == 1 && ivalue(&v) == 42, "a <const> gives its variable's value")
    e = exp_of(.VNONRELOC, 0)
    testing.expect_eq(t, luaK_exp2const(fx.fs, &e, &v), 0, "a register isn't a constant")
    e = exp_of(.VLOCAL, 0)
    testing.expect_eq(t, luaK_exp2const(fx.fs, &e, &v), 0, "nor a local")
    e = exp_of(.VTRUE, 0)
    e.f = 3
    testing.expect_eq(t, luaK_exp2const(fx.fs, &e, &v), 0, "a constant with jumps isn't one")
    close_code(t, &fx)
    return .Ok
}

/** Jumps chain into a list through their offsets, which luaK_patchtohere points at one place, marking it a target. */
jump_lists_link_and_patch #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    j1 := test_ok(luaK_jump(fs))
    j2 := test_ok(luaK_jump(fs))
    j3 := test_ok(luaK_jump(fs))
    testing.expect_eq(t, getjump(fs, j1), NO_JUMP, "a new jump is a list of one: it jumps to itself")
    list : i32 = NO_JUMP
    test_done(luaK_concat(fs, &list, NO_JUMP))
    testing.expect_eq(t, list, NO_JUMP, "concatenating nothing changes nothing")
    test_done(luaK_concat(fs, &list, j1))
    testing.expect_eq(t, list, j1, "into an empty list, the list becomes l2")
    test_done(luaK_concat(fs, &list, j2))
    test_done(luaK_concat(fs, &list, j3))
    testing.expect_eq(t, getjump(fs, j1), j2, "the first links to the second")
    testing.expect_eq(t, getjump(fs, j2), j3, "the second to the third")
    testing.expect_eq(t, getjump(fs, j3), NO_JUMP, "the last ends the list")
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    test_done(luaK_patchtohere(fs, list))
    testing.expect_eq(t, fs.lasttarget, 4, "here (pc 4) is marked a jump target")
    testing.expect_eq(t, GETARG_sJ(inst(&fx, j1)), 4 - (j1 + 1), "offsets are relative to the next instruction")
    testing.expect_eq(t, GETARG_sJ(inst(&fx, j2)), 4 - (j2 + 1), "the second goes there too")
    testing.expect_eq(t, GETARG_sJ(inst(&fx, j3)), 4 - (j3 + 1), "and the third, past the MOVE")
    // a backward jump, as a loop's
    back := test_ok(luaK_jump(fs))
    test_done(luaK_patchlist(fs, back, 0))
    testing.expect_eq(t, GETARG_sJ(inst(&fx, back)), -(back + 1), "back to 0")
    test_done(luaK_jumpto(fs, 3))
    testing.expect_eq(t, GETARG_sJ(inst(&fx, 5)), 3 - 6, "luaK_jumpto codes a jump straight to its target")
    close_code(t, &fx)
    return .Ok
}

/**
 * patchlistaux sends a jump after a TESTSET to vtarget, putting the value in reg, and others to dtarget; a TESTSET with
 * no register (or reg its own source) becomes a TEST.
 */
patching_tests_sets_registers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    j1 := test_ok(condjump(fs, .OP_TESTSET, NO_REG, 5, 0, 1))
    j2 := test_ok(luaK_jump(fs))
    j3 := test_ok(condjump(fs, .OP_TESTSET, NO_REG, 6, 0, 0))
    list : i32 = NO_JUMP
    test_done(luaK_concat(fs, &list, j1))
    test_done(luaK_concat(fs, &list, j2))
    testing.expect_eq(t, need_value(fs, list), 1, "a plain jump needs a value loaded")
    testing.expect_eq(t, need_value(fs, j3), 0, "a TESTSET's jump doesn't")
    _ = luaK_getlabel(fs)
    test_done(patchlistaux(fs, list, 10, 3, 20))
    testing.expect(t, is_op(&fx, 0, .OP_TESTSET), "the TESTSET stays")
    testing.expect_eq(t, GETARG_A(inst(&fx, 0)), 3, "its value goes to reg")
    testing.expect_eq(t, GETARG_B(inst(&fx, 0)), 5, "from its own register")
    testing.expect_eq(t, getjump(fs, j1), 10, "its jump goes to vtarget")
    testing.expect_eq(t, getjump(fs, j2), 20, "the plain jump to dtarget")
    test_done(patchlistaux(fs, j3, 4, 6, 4))
    testing.expect(t, is_op(&fx, 3, .OP_TEST), "a TESTSET into its own register becomes a TEST")
    testing.expect_eq(t, GETARG_A(inst(&fx, 3)), 6, "testing that register")
    testing.expect_eq(t, GETARG_k(inst(&fx, 3)), 0, "with its condition")
    j4 := test_ok(condjump(fs, .OP_TESTSET, NO_REG, 7, 0, 1))
    removevalues(fs, j4)
    testing.expect(t, is_op(&fx, j4 - 1, .OP_TEST), "removevalues makes TESTSETs TESTs")
    testing.expect_eq(t, GETARG_A(inst(&fx, j4 - 1)), 7, "testing the source register")
    testing.expect_eq(t, GETARG_k(inst(&fx, j4 - 1)), 1, "keeping k")
    close_code(t, &fx)
    return .Ok
}

/** luaK_nil merges with a LOADNIL just before it whose range touches its own, unless a jump target is between. */
nil_loads_merge #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    test_done(luaK_nil(fs, 0, 1))
    test_done(luaK_nil(fs, 1, 2))
    testing.expect_eq(t, fs.pc, 1, "'local a; local b, c' is one LOADNIL")
    testing.expect_eq(t, GETARG_A(inst(&fx, 0)), 0, "from register 0")
    testing.expect_eq(t, GETARG_B(inst(&fx, 0)), 2, "through 2")
    test_done(luaK_nil(fs, 5, 1))
    testing.expect_eq(t, fs.pc, 2, "a range apart from it isn't merged")
    test_done(luaK_nil(fs, 4, 1))
    testing.expect_eq(t, fs.pc, 2, "one just below it is")
    testing.expect_eq(t, GETARG_A(inst(&fx, 1)), 4, "from 4")
    testing.expect_eq(t, GETARG_B(inst(&fx, 1)), 1, "to 5")
    _ = luaK_getlabel(fs)
    test_done(luaK_nil(fs, 6, 1))
    testing.expect_eq(t, fs.pc, 3, "nothing merges across a jump target")
    close_code(t, &fx)
    return .Ok
}

/** Numbers load as immediates when they fit sBx (floats only when integral), else from constants (LOADKX past Bx). */
number_loads_pick_their_opcode #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    test_done(luaK_int(fs, 0, 100))
    testing.expect(t, is_op(&fx, 0, .OP_LOADI) && GETARG_sBx(inst(&fx, 0)) == 100, "LOADI 100")
    test_done(luaK_int(fs, 0, -OFFSET_sBx))
    testing.expect(t, is_op(&fx, 1, .OP_LOADI) && GETARG_sBx(inst(&fx, 1)) == -OFFSET_sBx, "sBx's least")
    test_done(luaK_int(fs, 0, cast[lua_Integer](MAXARG_Bx - OFFSET_sBx) + 1))
    testing.expect(t, is_op(&fx, 2, .OP_LOADK), "one past sBx's most is a constant")
    test_done(luaK_float(fs, 1, 2.0))
    testing.expect(t, is_op(&fx, 3, .OP_LOADF) && GETARG_sBx(inst(&fx, 3)) == 2, "LOADF 2 for 2.0")
    test_done(luaK_float(fs, 1, 2.5))
    testing.expect(t, is_op(&fx, 4, .OP_LOADK), "2.5 is a constant")
    testing.expect_eq(t, GETARG_A(inst(&fx, 4)), 1, "into register 1")
    _ = test_ok(luaK_codek(fs, 2, MAXARG_Bx + 1))
    testing.expect(t, is_op(&fx, 5, .OP_LOADKX), "a constant past Bx loads with LOADKX")
    testing.expect(t, is_op(&fx, 6, .OP_EXTRAARG) && GETARG_Ax(inst(&fx, 6)) == MAXARG_Bx + 1, "its index after it")
    close_code(t, &fx)
    return .Ok
}

/**
 * Constants are reused through kcache: each kind keyed by itself, a float by a nudged key that integers can't share,
 * 0.0 by the function, nil by kcache itself.
 */
constants_are_reused_through_kcache #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    i5 := test_ok(luaK_intK(fs, 5))
    testing.expect_eq(t, test_ok(luaK_intK(fs, 5)), i5, "an integer is reused")
    f5 := test_ok(luaK_numberK(fs, 5.0))
    testing.expect_ne(t, f5, i5, "5.0 isn't 5's constant")
    testing.expect(t, ttisfloat(kat(fs, f5)), "it's a float")
    testing.expect_eq(t, test_ok(luaK_numberK(fs, 5.0)), f5, "and is reused")
    z := test_ok(luaK_numberK(fs, 0.0))
    testing.expect_eq(t, test_ok(luaK_numberK(fs, 0.0)), z, "0.0 is reused, keyed by the function")
    testing.expect_eq(t, test_ok(luaK_numberK(fs, -0.0)), z, "so is -0.0 for it, being raw equal (upstream's too)")
    s := test_ok(luaK_numberK(fs, 0.1))
    testing.expect_eq(t, test_ok(luaK_numberK(fs, 0.1)), s, "a fraction is reused")
    // 2^53's key is still an integer: never cached, a new entry each time
    big := test_ok(luaK_numberK(fs, 9007199254740992.0))
    testing.expect_ne(t, test_ok(luaK_numberK(fs, 9007199254740992.0)), big, "2^53 isn't reused")
    // the two largest floats both key as inf: the second finds the first's entry, which isn't it
    m1 := test_ok(luaK_numberK(fs, 1.7976931348623157e308))
    m2 := test_ok(luaK_numberK(fs, 1.7976931348623155e308))
    testing.expect_ne(t, m2, m1, "a colliding key gets its own entry")
    testing.expect_eq(t, test_ok(luaK_numberK(fs, 1.7976931348623157e308)), m1, "the first is still found")
    name := test_ok(luaS_new(fx.L, "name"))
    sk := test_ok(stringK(fs, name))
    testing.expect_eq(t, test_ok(stringK(fs, name)), sk, "a string is reused")
    bt := test_ok(boolT(fs))
    bf := test_ok(boolF(fs))
    testing.expect_ne(t, bt, bf, "true and false differ")
    testing.expect_eq(t, test_ok(boolT(fs)), bt, "true is reused")
    testing.expect_eq(t, test_ok(boolF(fs)), bf, "false is reused")
    n := test_ok(nilK(fs))
    testing.expect(t, ttisnil(kat(fs, n)), "nil's constant is nil")
    testing.expect_eq(t, test_ok(nilK(fs)), n, "and is reused")
    testing.expect_eq(t, fs.nk, n + 1, "nk counts the constants")
    testing.expect_ge(t, fx.f.sizek, fs.nk, "sizek holds them")
    close_code(t, &fx)
    return .Ok
}

/** luaK_exp2K moves a constant into k and makes it a VK, unless its index is past MAXINDEXRK. */
exp2k_makes_rk_constants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    e := kint_exp(1000)
    testing.expect_eq(t, test_ok(luaK_exp2K(fs, &e)), 1, "an integer becomes a K")
    testing.expect(t, e.k == .VK && e.u.info == 0, "the first constant")
    e = exp_of(.VNONRELOC, 3)
    testing.expect_eq(t, test_ok(luaK_exp2K(fs, &e)), 0, "a register doesn't")
    for i in 1..=MAXINDEXRK {
        _ = test_ok(luaK_intK(fs, cast[lua_Integer](i) + 5000))
    }
    e = kint_exp(-1)
    testing.expect_eq(t, test_ok(luaK_exp2K(fs, &e)), 0, "a constant past MAXINDEXRK isn't an RK operand")
    testing.expect(t, e.k == .VKINT && e.u.ival == -1, "and is left as it was")
    testing.expect_eq(t, fs.nk, MAXINDEXRK + 2, "though its constant was added")
    close_code(t, &fx)
    return .Ok
}

/**
 * Line information: a byte of difference per instruction, an absolute entry when the difference reaches LIMLINEDIFF,
 * and luaK_fixline redoing the last one's.
 */
line_info_relative_and_absolute #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    f := fx.f
    fx.ls.lastline = 1
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    fx.ls.lastline = 3
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    testing.expect_eq(t, lineat(&fx, 0), 1, "line 1 is 1 past the function's line 0")
    testing.expect_eq(t, lineat(&fx, 1), 2, "line 3, 2 past")
    testing.expect_eq(t, lineat(&fx, 2), 0, "the same line again")
    fx.ls.lastline = 3 + LIMLINEDIFF
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    testing.expect_eq(t, lineat(&fx, 3), ABSLINEINFO, "LIMLINEDIFF lines on is absolute")
    testing.expect_eq(t, fs.nabslineinfo, 1, "one absolute entry")
    testing.expect_eq(t, absat(&fx, 0).pc, 3, "for pc 3")
    testing.expect_eq(t, absat(&fx, 0).line, 3 + LIMLINEDIFF, "with its line")
    fx.ls.lastline = 2
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    testing.expect_eq(t, lineat(&fx, 4), ABSLINEINFO, "LIMLINEDIFF lines back is too")
    fx.ls.lastline = 2 - LIMLINEDIFF + 1
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    testing.expect_eq(t, lineat(&fx, 5), -LIMLINEDIFF + 1, "one less back is relative")
    // luaK_fixline: a relative line redone
    test_done(luaK_fixline(fs, 10))
    testing.expect_eq(t, lineat(&fx, 5), 10 - 2, "relative to the line before it")
    testing.expect_eq(t, fs.previousline, 10, "the last line saved")
    // and an absolute one
    fx.ls.lastline = 500
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    testing.expect_eq(t, fs.nabslineinfo, 3, "a third absolute entry")
    test_done(luaK_fixline(fs, 11))
    testing.expect_eq(t, lineat(&fx, 6), ABSLINEINFO, "replacing an absolute line stays absolute")
    testing.expect_eq(t, fs.nabslineinfo, 3, "in place of the old entry")
    testing.expect_eq(t, absat(&fx, 2).line, 11, "with the new line")
    // removelastinstruction drops its line too
    fx.ls.lastline = 13
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    removelastinstruction(fs)
    testing.expect_eq(t, fs.pc, 7, "the instruction is gone")
    testing.expect_eq(t, fs.previousline, 11, "and its line")
    close_code(t, &fx)
    return .Ok
}

/** After MAXIWTHABS relative lines an absolute one is saved, so a line can be found from a nearby absolute entry. */
line_info_absolute_every_maxiwthabs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    for i in 0..<MAXIWTHABS {
        _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    }
    testing.expect_eq(t, fs.nabslineinfo, 0, "MAXIWTHABS instructions are all relative")
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    testing.expect_eq(t, fs.nabslineinfo, 1, "the next is absolute")
    testing.expect_eq(t, absat(&fx, 0).pc, MAXIWTHABS, "at pc MAXIWTHABS")
    testing.expect_eq(t, absat(&fx, 0).line, 1, "on line 1")
    for i in 0..<MAXIWTHABS - 1 {
        _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    }
    testing.expect_eq(t, fs.nabslineinfo, 1, "after it, MAXIWTHABS - 1 more relative ones")
    _ = test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    testing.expect_eq(t, fs.nabslineinfo, 2, "then an absolute one again")
    testing.expect_eq(t, absat(&fx, 1).pc, 2 * MAXIWTHABS, "MAXIWTHABS after the last")
    close_code(t, &fx)
    return .Ok
}

/** luaK_finish sends jumps to jumps to their final target and makes returns close upvalues when they must. */
finish_fixes_jumps_and_returns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    j1 := test_ok(luaK_jump(fs))
    j2 := test_ok(luaK_jump(fs))
    mv := test_ok(luaK_codeABC(fs, .OP_MOVE, 0, 1, 0))
    test_done(luaK_patchlist(fs, j1, j2))
    test_done(luaK_patchlist(fs, j2, mv))
    _ = test_ok(luaK_codeABC(fs, .OP_TAILCALL, 0, 1, 0))
    rm := test_ok(luaK_codeABC(fs, .OP_RETURN, 0, 0, 0)) // a tail call returns all it gets: RETURN with B 0
    r0 := test_ok(luaK_codeABC(fs, .OP_RETURN0, 0, 1, 0))
    fs.needclose = 1
    test_done(luaK_finish(fs))
    testing.expect_eq(t, getjump(fs, j1), mv, "a jump to a jump goes to the final target")
    testing.expect_eq(t, getjump(fs, j2), mv, "the second already did")
    testing.expect(t, is_op(&fx, r0, .OP_RETURN), "RETURN0 must close upvalues: it becomes RETURN")
    testing.expect_eq(t, GETARG_k(inst(&fx, r0)), 1, "with k set")
    testing.expect_eq(t, GETARG_k(inst(&fx, 3)), 1, "a tail call closes too")
    testing.expect_eq(t, GETARG_k(inst(&fx, rm)), 1, "and so does RETURN")
    testing.expect_eq(t, GETARG_C(inst(&fx, r0)), 0, "C stays without hidden varargs")
    close_code(t, &fx)
    return .Ok
}

/**
 * luaK_finish for vararg functions: hidden varargs make returns RETURNs with C numparams + 1; a vararg table makes
 * GETVARG a GETTABLE and VARARG read the table, and drops PF_VAHID.
 */
finish_adjusts_varargs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    fx.f.numparams = 2
    fx.f.flag |= PF_VAHID
    r1 := test_ok(luaK_codeABC(fs, .OP_RETURN1, 0, 2, 0))
    r0 := test_ok(luaK_codeABC(fs, .OP_RETURN0, 0, 1, 0))
    test_done(luaK_finish(fs))
    testing.expect(t, is_op(&fx, r1, .OP_RETURN) && is_op(&fx, r0, .OP_RETURN), "hidden varargs need RETURN")
    testing.expect_eq(t, GETARG_C(inst(&fx, r0)), 3, "C is numparams + 1")
    testing.expect_eq(t, GETARG_k(inst(&fx, r0)), 0, "no upvalues to close")
    close_code(t, &fx)
    fx = open_code()
    fs = fx.fs
    fx.f.flag |= PF_VAHID | PF_VATAB
    gv := test_ok(luaK_codeABC(fs, .OP_GETVARG, 0, 1, 2))
    va := test_ok(luaK_codeABC(fs, .OP_VARARG, 0, 0, 2))
    r0 = test_ok(luaK_codeABC(fs, .OP_RETURN0, 0, 1, 0))
    test_done(luaK_finish(fs))
    testing.expect_eq(t, fx.f.flag & PF_VAHID, 0, "a vararg table means no hidden varargs")
    testing.expect(t, is_op(&fx, gv, .OP_GETTABLE), "GETVARG reads the table")
    testing.expect_eq(t, GETARG_k(inst(&fx, va)), 1, "VARARG gets them from the table")
    testing.expect(t, is_op(&fx, r0, .OP_RETURN0), "RETURN0 has nothing to do")
    close_code(t, &fx)
    return .Ok
}

/** SETLIST and NEWTABLE sizes: vC below MAXARG_vC + 1, the rest in an EXTRAARG. */
table_sizes_split_into_extraarg #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    fs.freereg = 10
    test_done(luaK_setlist(fs, 2, 50, 50))
    testing.expect(t, is_op(&fx, 0, .OP_SETLIST), "SETLIST")
    testing.expect(t, GETARG_vB(inst(&fx, 0)) == 50 && GETARG_vC(inst(&fx, 0)) == 50, "50 stored, 50 in all")
    testing.expect_eq(t, GETARG_k(inst(&fx, 0)), 0, "no EXTRAARG")
    testing.expect_eq(t, cast[i32](fs.freereg), 3, "the list's registers are freed")
    test_done(luaK_setlist(fs, 2, 3000, LUA_MULTRET))
    testing.expect_eq(t, GETARG_vB(inst(&fx, 1)), 0, "LUA_MULTRET stores up to the top")
    testing.expect_eq(t, GETARG_vC(inst(&fx, 1)), 3000 % (MAXARG_vC + 1), "the low bits")
    testing.expect_eq(t, GETARG_k(inst(&fx, 1)), 1, "with an EXTRAARG")
    testing.expect_eq(t, GETARG_Ax(inst(&fx, 2)), 3000 / (MAXARG_vC + 1), "holding the high ones")
    pc := test_ok(luaK_codevABCk(fs, .OP_NEWTABLE, 0, 0, 0, 0))
    _ = test_ok(codeextraarg(fs, 0))
    luaK_settablesize(fs, pc, 1, 2000, 5)
    testing.expect_eq(t, GETARG_A(inst(&fx, pc)), 1, "the table's register")
    testing.expect_eq(t, GETARG_vB(inst(&fx, pc)), 4, "5 hash slots: ceil(log2(5)) + 1")
    testing.expect_eq(t, GETARG_vC(inst(&fx, pc)), 2000 % (MAXARG_vC + 1), "the array size's low bits")
    testing.expect_eq(t, GETARG_k(inst(&fx, pc)), 1, "k says the EXTRAARG counts")
    testing.expect_eq(t, GETARG_Ax(inst(&fx, pc + 1)), 2000 / (MAXARG_vC + 1), "its high bits")
    luaK_settablesize(fs, pc, 1, 3, 0)
    testing.expect(t, GETARG_vB(inst(&fx, pc)) == 0 && GETARG_k(inst(&fx, pc)) == 0, "no hash part, no extra")
    close_code(t, &fx)
    return .Ok
}

/** Raw equality: numbers by value across integer and float, strings by bytes, everything else by identity. */
raw_equality #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    a : TValue
    b : TValue
    setivalue(&a, 3)
    setfltvalue(&b, 3.0)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "3 == 3.0")
    testing.expect_eq(t, luaV_rawequalobj(&b, &a), 1, "3.0 == 3")
    setfltvalue(&b, 3.5)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "3 ~= 3.5")
    setfltvalue(&a, math.nan_64())
    testing.expect_eq(t, luaV_rawequalobj(&a, &a), 0, "NaN ~= NaN")
    setivalue(&a, LUA_MAXINTEGER)
    setfltvalue(&b, 9223372036854775808.0)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "maxinteger ~= 2^63, which has no integer value")
    setnilvalue(&a)
    setbfvalue(&b)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "nil ~= false: different types")
    setbfvalue(&a)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "false == false")
    setbtvalue(&b)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "false ~= true")
    setsvalue(fx.L, &a, test_ok(luaS_new(fx.L, "same")))
    setsvalue(fx.L, &b, test_ok(luaS_new(fx.L, "same")))
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "equal short strings")
    long := "a long string, longer than LUAI_MAXSHORTLEN, which is forty bytes"
    setsvalue(fx.L, &a, test_ok(luaS_newlstr(fx.L, long, long.count)))
    setsvalue(fx.L, &b, test_ok(luaS_newlstr(fx.L, long, long.count)))
    testing.expect(t, tsvalue(&a) != tsvalue(&b), "two long strings")
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "equal by their bytes")
    t1 := test_ok(luaH_new(fx.L))
    t2 := test_ok(luaH_new(fx.L))
    sethvalue(fx.L, &a, t1)
    sethvalue(fx.L, &b, t2)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "two tables differ")
    testing.expect_eq(t, test_ok(luaV_equalobj(fx.L, &a, &b)), 0, "with no __eq, even not raw")
    sethvalue(fx.L, &b, t1)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "a table equals itself")
    close_code(t, &fx)
    return .Ok
}

/**
 * Raw equality across variants: a short string and an external one (a long variant) with the same bytes are equal,
 * either way round, since luaV_equalobj compares strings by bytes when their variants differ; light userdata by
 * pointer; integers and floats by exact value, with no rounding of a big integer to a float.
 */
raw_equality_across_variants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    text := "an external string"
    a : TValue
    b : TValue
    setsvalue(fx.L, &a, test_ok(luaS_newlstr(fx.L, "an ex", 5)))
    setsvalue(fx.L, &b, test_ok(luaS_newextlstr(fx.L, text, 5, null, null)))
    testing.expect(t, ttypetag(&a) != ttypetag(&b), "a short and a long variant")
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "equal by bytes")
    testing.expect_eq(t, luaV_rawequalobj(&b, &a), 1, "either way")
    setsvalue(fx.L, &a, test_ok(luaS_newlstr(fx.L, "an ey", 5)))
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "different bytes")
    setpvalue(&a, cast[rawptr](fx.f))
    setpvalue(&b, cast[rawptr](fx.f))
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "the same light userdata")
    setpvalue(&b, cast[rawptr](fx.fs))
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "different light userdata")
    setivalue(&a, 0)
    setfltvalue(&b, -0.0)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "0 == -0.0")
    setivalue(&a, LUA_MININTEGER)
    setfltvalue(&b, -9223372036854775808.0)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 1, "minint == -2^63")
    setivalue(&a, 9007199254740993)
    setfltvalue(&b, 9007199254740992.0)
    testing.expect_eq(t, luaV_rawequalobj(&a, &b), 0, "2^53 + 1 ~= 2^53 (no float rounding of the integer)")
    close_code(t, &fx)
    return .Ok
}

/** Expects result to be a raise whose message, on L's top, is message; pops it. */
expect_raised :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    result #escaping : Result[void, Thrown],
    message : string,
    location := #caller_location
) {
    held := result
    match compiler.take(&held) {
        case Ok => testing.fail(t, "no raise", location)
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.expect_eq(t, lobject_top_text(L), message, "the message", location)
            L.top.p -= 1
        }
    }
}

/**
 * fixjump takes every offset sJ holds, -OFFSET_sJ to OFFSET_sJ + 1, and raises "control structure too long" one past
 * either end, rather than writing an offset that wraps. With no source, the message's position is "?:?:".
 */
fixjump_range_and_sJ_extremes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fx := open_code()
    fs := fx.fs
    j := test_ok(luaK_jump(fs))
    test_done(fixjump(fs, j, OFFSET_sJ + 2))
    testing.expect_eq(t, GETARG_sJ(inst(&fx, j)), OFFSET_sJ + 1, "the largest offset")
    test_done(fixjump(fs, j, -OFFSET_sJ + 1))
    testing.expect_eq(t, GETARG_sJ(inst(&fx, j)), -OFFSET_sJ, "the smallest offset")
    fx.L.nerrorJmp += 1 // as if in a protected call: luaD_throw only records the status
    expect_raised(t, fx.L, fixjump(fs, j, OFFSET_sJ + 3), "?:?: control structure too long")
    expect_raised(t, fx.L, fixjump(fs, j, -OFFSET_sJ), "?:?: control structure too long")
    fx.L.nerrorJmp -= 1
    close_code(t, &fx)
    return .Ok
}

/*
 * Code generation over registers, which frees them through lparser's luaY_nvarstack: these wait for LPARSER_PORTED.
 * Register 0 holds 'x', a temporary (nactvar is 0).
 */

/** A fixture with 'x' in register 0, or a skip until lparser is ported. */
open_with_x :: fn() -> CodeFixture {
    fx := open_code()
    test_done(luaK_reserveregs(fx.fs, 1))
    return fx
}

/** 'x + 1' is ADDI with an immediate, then MMBINI for __add; 'x - 1' is ADDI -1 whose MMBINI keeps 1, for __sub. */
codes_immediate_arithmetic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_with_x()
    fs := fx.fs
    e1 := exp_of(.VNONRELOC, 0)
    e2 := kint_exp(1)
    test_done(luaK_infix(fs, .OPR_ADD, &e1))
    test_done(luaK_posfix(fs, .OPR_ADD, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 0, .OP_ADDI), "ADDI")
    testing.expect(t, GETARG_B(inst(&fx, 0)) == 0 && GETARG_C(inst(&fx, 0)) == int2sC(1), "x and 1 as sC")
    testing.expect(t, is_op(&fx, 1, .OP_MMBINI), "MMBINI after it")
    testing.expect_eq(t, GETARG_C(inst(&fx, 1)), cast[i32](TMS.TM_ADD), "for __add")
    testing.expect(t, e1.k == .VRELOC && e1.u.info == 0, "the result is relocatable, at the ADDI")
    testing.expect_eq(t, cast[i32](fs.freereg), 0, "x's register is freed")
    test_done(luaK_reserveregs(fs, 1))
    e1 = exp_of(.VNONRELOC, 0)
    e2 = kint_exp(1)
    test_done(luaK_infix(fs, .OPR_SUB, &e1))
    test_done(luaK_posfix(fs, .OPR_SUB, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 2, .OP_ADDI) && GETARG_C(inst(&fx, 2)) == int2sC(-1), "x - 1 is x + -1")
    testing.expect_eq(t, GETARG_B(inst(&fx, 3)), int2sC(1), "the metamethod sees 1")
    testing.expect_eq(t, GETARG_C(inst(&fx, 3)), cast[i32](TMS.TM_SUB), "for __sub")
    test_done(luaK_reserveregs(fs, 1))
    e1 = kint_exp(2)
    e2 = exp_of(.VNONRELOC, 0)
    test_done(luaK_infix(fs, .OPR_ADD, &e1))
    test_done(luaK_posfix(fs, .OPR_ADD, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 4, .OP_ADDI) && GETARG_C(inst(&fx, 4)) == int2sC(2), "2 + x is swapped to x + 2")
    testing.expect_eq(t, GETARG_k(inst(&fx, 5)), 1, "its MMBINI flipped")
    test_done(luaK_reserveregs(fs, 1))
    e1 = exp_of(.VNONRELOC, 0)
    e2 = kflt_exp(0.5)
    test_done(luaK_infix(fs, .OPR_MUL, &e1))
    test_done(luaK_posfix(fs, .OPR_MUL, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 6, .OP_MULK) && is_op(&fx, 7, .OP_MMBINK), "x * 0.5 uses a K operand")
    testing.expect(t, ttisfloat(kat(fs, GETARG_C(inst(&fx, 6)))), "0.5's constant")
    close_code(t, &fx)
    return .Ok
}

/** Comparisons code a test and a jump: EQK for a constant, EQI and LTI/GTI for small numbers, LT for registers. */
codes_comparisons #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_with_x()
    fs := fx.fs
    e1 := exp_of(.VNONRELOC, 0)
    e2 := kstr_exp(&fx, "a")
    test_done(luaK_infix(fs, .OPR_EQ, &e1))
    test_done(luaK_posfix(fs, .OPR_EQ, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 0, .OP_EQK) && is_op(&fx, 1, .OP_JMP), "x == 'a' is EQK and a jump")
    testing.expect_eq(t, GETARG_k(inst(&fx, 0)), 1, "jumping when equal")
    testing.expect(t, e1.k == .VJMP && e1.u.info == 1, "a VJMP at the jump")
    test_done(luaK_reserveregs(fs, 1))
    e1 = exp_of(.VNONRELOC, 0)
    e2 = kint_exp(3)
    test_done(luaK_infix(fs, .OPR_NE, &e1))
    test_done(luaK_posfix(fs, .OPR_NE, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 2, .OP_EQI) && GETARG_k(inst(&fx, 2)) == 0, "x ~= 3 is EQI, k 0")
    testing.expect_eq(t, GETARG_B(inst(&fx, 2)), int2sC(3), "3 as sB")
    test_done(luaK_reserveregs(fs, 1))
    e1 = exp_of(.VNONRELOC, 0)
    e2 = kflt_exp(3.0)
    test_done(luaK_infix(fs, .OPR_LT, &e1))
    test_done(luaK_posfix(fs, .OPR_LT, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 4, .OP_LTI) && GETARG_C(inst(&fx, 4)) == 1, "x < 3.0 is LTI, C saying a float")
    test_done(luaK_reserveregs(fs, 1))
    e1 = kint_exp(3)
    e2 = exp_of(.VNONRELOC, 0)
    test_done(luaK_infix(fs, .OPR_LE, &e1))
    test_done(luaK_posfix(fs, .OPR_LE, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 6, .OP_GEI) && GETARG_A(inst(&fx, 6)) == 0, "3 <= x is x >= 3: GEI")
    test_done(luaK_reserveregs(fs, 2))
    e1 = exp_of(.VNONRELOC, 0)
    e2 = exp_of(.VNONRELOC, 1)
    test_done(luaK_infix(fs, .OPR_GT, &e1))
    test_done(luaK_posfix(fs, .OPR_GT, &e1, &e2, 1))
    testing.expect(t, is_op(&fx, 8, .OP_LT), "x > y is y < x")
    testing.expect(t, GETARG_A(inst(&fx, 8)) == 1 && GETARG_B(inst(&fx, 8)) == 0, "the operands swapped")
    testing.expect_eq(t, cast[i32](fs.freereg), 0, "both registers freed")
    close_code(t, &fx)
    return .Ok
}

/** A comparison's value in a register: the test, then LFALSESKIP and LOADTRUE its jumps land on. */
codes_condition_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_code()
    fs := fx.fs
    test_done(luaK_reserveregs(fs, 2))
    e1 := exp_of(.VNONRELOC, 0)
    e2 := exp_of(.VNONRELOC, 1)
    test_done(luaK_infix(fs, .OPR_EQ, &e1))
    test_done(luaK_posfix(fs, .OPR_EQ, &e1, &e2, 1))
    test_done(luaK_exp2nextreg(fs, &e1))
    testing.expect(t, is_op(&fx, 0, .OP_EQ) && is_op(&fx, 1, .OP_JMP), "EQ and its jump")
    testing.expect(t, is_op(&fx, 2, .OP_LFALSESKIP) && is_op(&fx, 3, .OP_LOADTRUE), "then false-and-skip, true")
    testing.expect_eq(t, getjump(fs, 1), 3, "jumping to true when equal")
    testing.expect(t, e1.k == .VNONRELOC && e1.u.info == 0, "the value in register 0")
    testing.expect(t, e1.t == NO_JUMP && e1.f == NO_JUMP, "with no jumps left")
    testing.expect_eq(t, GETARG_A(inst(&fx, 2)), 0, "both loads into it")
    close_code(t, &fx)
    return .Ok
}

/** 'not x' is NOT; testing it drops the NOT for a TEST with the condition flipped. */
codes_not_and_tests #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_with_x()
    fs := fx.fs
    e := exp_of(.VNONRELOC, 0)
    test_done(luaK_prefix(fs, .OPR_NOT, &e, 1))
    testing.expect(t, is_op(&fx, 0, .OP_NOT) && e.k == .VRELOC, "NOT, relocatable")
    test_done(luaK_goiftrue(fs, &e))
    testing.expect(t, is_op(&fx, 0, .OP_TEST) && is_op(&fx, 1, .OP_JMP), "the NOT became a TEST and a jump")
    testing.expect_eq(t, GETARG_A(inst(&fx, 0)), 0, "testing x")
    testing.expect_eq(t, GETARG_k(inst(&fx, 0)), 1, "jumping when x is true, which is 'not x' false")
    testing.expect(t, e.f == 1 && e.t == NO_JUMP, "the jump is the false list")
    testing.expect_eq(t, fs.pc, 2, "nothing else")
    close_code(t, &fx)
    return .Ok
}

/** Indexing: a short-string key is GETFIELD, a small integer GETI, an upvalue table GETTABUP, others GETTABLE. */
codes_indexing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_with_x()
    fs := fx.fs
    e := exp_of(.VNONRELOC, 0)
    k := kstr_exp(&fx, "f")
    test_done(luaK_indexed(fs, &e, &k))
    testing.expect(t, e.k == .VINDEXSTR && e.u.ind.t == 0 && e.u.ind.keystr == 0, "x.f")
    test_done(luaK_dischargevars(fs, &e))
    testing.expect(t, is_op(&fx, 0, .OP_GETFIELD) && GETARG_C(inst(&fx, 0)) == 0, "GETFIELD with 'f's constant")
    test_done(luaK_reserveregs(fs, 1))
    e = exp_of(.VNONRELOC, 0)
    k = kint_exp(3)
    test_done(luaK_indexed(fs, &e, &k))
    testing.expect(t, e.k == .VINDEXI && e.u.ind.keystr == -1, "x[3]")
    test_done(luaK_dischargevars(fs, &e))
    testing.expect(t, is_op(&fx, 1, .OP_GETI) && GETARG_C(inst(&fx, 1)) == 3, "GETI 3")
    e = exp_of(.VUPVAL, 0)
    k = kstr_exp(&fx, "print")
    test_done(luaK_indexed(fs, &e, &k))
    testing.expect(t, e.k == .VINDEXUP, "_ENV.print")
    test_done(luaK_dischargevars(fs, &e))
    testing.expect(t, is_op(&fx, 2, .OP_GETTABUP), "GETTABUP")
    test_done(luaK_reserveregs(fs, 1))
    e = exp_of(.VNONRELOC, 0)
    k = kflt_exp(0.5)
    test_done(luaK_indexed(fs, &e, &k))
    testing.expect(t, e.k == .VINDEXED, "x[0.5] needs a register")
    test_done(luaK_dischargevars(fs, &e))
    testing.expect(t, is_op(&fx, 3, .OP_LOADK) && is_op(&fx, 4, .OP_GETTABLE), "LOADK and GETTABLE")
    testing.expect_eq(t, cast[i32](fs.freereg), 0, "the table's and key's registers freed")
    close_code(t, &fx)
    return .Ok
}

/** 'x:m(' is SELF for a short name, the method in a new register and x after it. */
codes_self #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_with_x()
    fs := fx.fs
    e := exp_of(.VNONRELOC, 0)
    key := kstr_exp(&fx, "m")
    test_done(luaK_self(fs, &e, &key))
    testing.expect(t, is_op(&fx, 0, .OP_SELF), "SELF")
    testing.expect(t, GETARG_A(inst(&fx, 0)) == 0 && GETARG_B(inst(&fx, 0)) == 0, "from x, into its register")
    testing.expect_eq(t, cast[i32](fs.freereg), 2, "the method and x take two registers")
    testing.expect(t, e.k == .VNONRELOC && e.u.info == 0, "the call's base")
    close_code(t, &fx)
    return .Ok
}

/** 'a .. b .. c' is one CONCAT of three registers: the second merges into the first. */
codes_one_concat #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_code()
    fs := fx.fs
    a := kstr_exp(&fx, "a")
    b := kstr_exp(&fx, "b")
    c := kstr_exp(&fx, "c")
    test_done(luaK_infix(fs, .OPR_CONCAT, &a))
    test_done(luaK_infix(fs, .OPR_CONCAT, &b))
    test_done(luaK_posfix(fs, .OPR_CONCAT, &b, &c, 1))
    test_done(luaK_posfix(fs, .OPR_CONCAT, &a, &b, 1))
    testing.expect(t, is_op(&fx, 3, .OP_CONCAT), "the three loads, then CONCAT")
    testing.expect_eq(t, fs.pc, 4, "only one CONCAT")
    testing.expect(t, GETARG_A(inst(&fx, 3)) == 0 && GETARG_B(inst(&fx, 3)) == 3, "of registers 0 to 2")
    testing.expect_eq(t, cast[i32](fs.freereg), 1, "leaving the result in register 0")
    close_code(t, &fx)
    return .Ok
}

/** Stores: to a local, the value is computed into its register; to a field, SETFIELD with an RK value. */
codes_stores #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_with_x()
    fs := fx.fs
    var := expdesc.{k = .VLOCAL, t = NO_JUMP, f = NO_JUMP}
    var.u.var.ridx = 0
    ex := kint_exp(5)
    test_done(luaK_storevar(fs, &var, &ex))
    testing.expect(t, is_op(&fx, 0, .OP_LOADI) && GETARG_A(inst(&fx, 0)) == 0, "x = 5 loads 5 into x")
    var = exp_of(.VNONRELOC, 0)
    key := kstr_exp(&fx, "f")
    test_done(luaK_indexed(fs, &var, &key))
    ex = exp_of(.VTRUE, 0)
    test_done(luaK_storevar(fs, &var, &ex))
    testing.expect(t, is_op(&fx, 1, .OP_SETFIELD), "x.f = true is SETFIELD")
    testing.expect_eq(t, GETARG_k(inst(&fx, 1)), 1, "true as a constant")
    testing.expect(t, ttistrue(kat(fs, GETARG_C(inst(&fx, 1)))), "true's constant")
    close_code(t, &fx)
    return .Ok
}

/**
 * luaK_codecheckglobal's k is the name's constant index: below MAXARG_Bx, ERRNNIL's Bx is k + 1; from MAXARG_Bx up, k
 * + 1 can't be held, and Bx is 0, so the error names the global '?'.
 */
codecheckglobal_names_by_constant_index #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LPARSER_PORTED {
        return testing.skip(t, "needs lparser's luaY_nvarstack")
    }
    fx := open_with_x()
    fs := fx.fs
    v := exp_of(.VUPVAL, 0)
    test_done(luaK_codecheckglobal(fs, &v, MAXARG_Bx - 1, 7))
    testing.expect(t, is_op(&fx, 1, .OP_ERRNNIL) && GETARG_Bx(inst(&fx, 1)) == MAXARG_Bx, "k + 1 fits")
    test_done(luaK_reserveregs(fs, 1))
    v = exp_of(.VUPVAL, 0)
    test_done(luaK_codecheckglobal(fs, &v, MAXARG_Bx, 7))
    testing.expect(t, is_op(&fx, 3, .OP_ERRNNIL) && GETARG_Bx(inst(&fx, 3)) == 0, "k past Bx: 0, for '?'")
    close_code(t, &fx)
    return .Ok
}
