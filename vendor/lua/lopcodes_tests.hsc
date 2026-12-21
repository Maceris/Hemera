package lua

import testing from "std:testing"

/*
 * Tests of lopcodes.hsc: every instruction format's fields, written and read back at their limits, against
 * lopcodes.h's layout; luaP_opmodes and opnames against upstream's own table and names; luaP_isIT and luaP_isOT.
 */

/** The bits each field covers in a 32-bit instruction, as lopcodes.h's layout drawing shows them. */
layout_matches_upstreams_drawing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // iABC: C(8) B(8) k A(8) Op(7), from the top bit down
    testing.expect_eq(t, CREATE_ABCk(.OP_MOVE, 0, 0, 0, 0), cast[Instruction](0), "OP_MOVE is 0, all fields 0")
    testing.expect_eq(t, CREATE_ABCk(cast[OpCode](0x7F), 0, 0, 0, 0), cast[Instruction](0x7F), "Op is bits 0-6")
    testing.expect_eq(t, CREATE_ABCk(.OP_MOVE, 0xFF, 0, 0, 0), cast[Instruction](0xFF << 7), "A is bits 7-14")
    testing.expect_eq(t, CREATE_ABCk(.OP_MOVE, 0, 0, 0, 1), cast[Instruction](1 << 15), "k is bit 15")
    testing.expect_eq(t, CREATE_ABCk(.OP_MOVE, 0, 0xFF, 0, 0), cast[Instruction](0xFF << 16), "B is bits 16-23")
    testing.expect_eq(t, CREATE_ABCk(.OP_MOVE, 0, 0, 0xFF, 0), cast[Instruction](0xFF000000), "C is bits 24-31")
    // ivABC: vC(10) vB(6) k A(8) Op(7)
    testing.expect_eq(t, CREATE_vABCk(.OP_MOVE, 0, 0x3F, 0, 0), cast[Instruction](0x3F << 16), "vB is bits 16-21")
    testing.expect_eq(t, CREATE_vABCk(.OP_MOVE, 0, 0, 0x3FF, 0), cast[Instruction](0xFFC00000), "vC is bits 22-31")
    // iABx: Bx(17) A(8) Op(7); Bx takes k's bit
    testing.expect_eq(t, CREATE_ABx(.OP_MOVE, 0, MAXARG_Bx), cast[Instruction](0xFFFF8000), "Bx is bits 15-31")
    // iAx and isJ: 25 bits above Op
    testing.expect_eq(t, CREATE_Ax(.OP_MOVE, MAXARG_Ax), cast[Instruction](0xFFFFFF80), "Ax is bits 7-31")
    testing.expect_eq(t, CREATE_sJ(.OP_MOVE, MAXARG_sJ, 0), cast[Instruction](0xFFFFFF80), "sJ is bits 7-31")
    return .Ok
}

/** The limits lopcodes.h derives from the sizes. */
limits_are_upstreams #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, MAXARG_A, 255, "MAXARG_A")
    testing.expect_eq(t, MAXARG_B, 255, "MAXARG_B")
    testing.expect_eq(t, MAXARG_C, 255, "MAXARG_C")
    testing.expect_eq(t, MAXARG_vB, 63, "MAXARG_vB")
    testing.expect_eq(t, MAXARG_vC, 1023, "MAXARG_vC")
    testing.expect_eq(t, MAXARG_Bx, 131071, "MAXARG_Bx, 2^17 - 1")
    testing.expect_eq(t, OFFSET_sBx, 65535, "OFFSET_sBx")
    testing.expect_eq(t, MAXARG_Ax, 33554431, "MAXARG_Ax, 2^25 - 1")
    testing.expect_eq(t, MAXARG_sJ, 33554431, "MAXARG_sJ, 2^25 - 1")
    testing.expect_eq(t, OFFSET_sJ, 16777215, "OFFSET_sJ")
    testing.expect_eq(t, OFFSET_sC, 127, "OFFSET_sC")
    testing.expect_eq(t, MAX_FSTACK, 255, "MAX_FSTACK")
    testing.expect_eq(t, NO_REG, 255, "NO_REG")
    testing.expect_eq(t, MAXINDEXRK, if LUA_TESTS { 1 } else { 255 }, "MAXINDEXRK (1 in the test build, as ltests.h)")
    testing.expect_eq(t, NUM_OPCODES, 85, "85 opcodes in 5.5.1")
    return .Ok
}

/** iABC fields round trip at 0 and their maximum, in every combination of A, B, C and k at the edges. */
iABC_fields_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    edges :: i32.[0, 1, 127, 128, 254, 255]
    for a in edges {
        for b in edges {
            for c in edges {
                for k in i32.[0, 1] {
                    i := CREATE_ABCk(.OP_ADD, a, b, c, k)
                    testing.expect_eq(t, GET_OPCODE(i), OpCode.OP_ADD, "the opcode survives the fields")
                    testing.expect_eq(t, GETARG_A(i), cast[i32](a), "A")
                    testing.expect_eq(t, GETARG_B(i), cast[i32](b), "B")
                    testing.expect_eq(t, GETARG_C(i), cast[i32](c), "C")
                    testing.expect_eq(t, GETARG_k(i), cast[i32](k), "k")
                    testing.expect_eq(t, TESTARG_k(i) != 0, k != 0, "TESTARG_k is nonzero exactly when k is set")
                    testing.expect_eq(t, GETARG_sB(i), b - 127, "sB is B in excess 127")
                    testing.expect_eq(t, GETARG_sC(i), c - 127, "sC is C in excess 127")
                }
            }
        }
    }
    return .Ok
}

/** ivABC fields round trip at their edges: vB is 6 bits, vC 10. */
ivABC_fields_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for a in i32.[0, 255] {
        for vb in i32.[0, 1, 62, 63] {
            for vc in i32.[0, 1, 511, 512, 1022, 1023] {
                for k in i32.[0, 1] {
                    i := CREATE_vABCk(.OP_NEWTABLE, a, vb, vc, k)
                    testing.expect_eq(t, GET_OPCODE(i), OpCode.OP_NEWTABLE, "the opcode survives the fields")
                    testing.expect_eq(t, GETARG_A(i), cast[i32](a), "A")
                    testing.expect_eq(t, GETARG_vB(i), cast[i32](vb), "vB")
                    testing.expect_eq(t, GETARG_vC(i), cast[i32](vc), "vC")
                    testing.expect_eq(t, GETARG_k(i), cast[i32](k), "k")
                }
            }
        }
    }
    return .Ok
}

/** iABx and iAsBx round trip: Bx from 0 to 2^17 - 1, sBx from -OFFSET_sBx to OFFSET_sBx + 1. */
iABx_and_iAsBx_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for bx in i32.[0, 1, 65535, 65536, 131070, 131071] {
        i := CREATE_ABx(.OP_LOADK, 255, bx)
        testing.expect_eq(t, GET_OPCODE(i), OpCode.OP_LOADK, "the opcode")
        testing.expect_eq(t, GETARG_A(i), cast[i32](255), "A")
        testing.expect_eq(t, GETARG_Bx(i), cast[i32](bx), "Bx")
    }
    for sbx in i32.[-65535, -1, 0, 1, 65535, 65536] {
        // upstream's codeAsBx writes sBx in excess OFFSET_sBx
        i := CREATE_ABx(.OP_LOADI, 7, sbx + OFFSET_sBx)
        testing.expect_eq(t, GETARG_sBx(i), sbx, "sBx")
        testing.expect_eq(t, GETARG_A(i), cast[i32](7), "A")
        j := CREATE_ABx(.OP_LOADI, 7, 0)
        SETARG_sBx(&j, sbx)
        testing.expect_eq(t, j, i, "SETARG_sBx writes what CREATE_ABx did")
    }
    return .Ok
}

/** iAx and isJ round trip: Ax from 0 to 2^25 - 1, sJ from -OFFSET_sJ to OFFSET_sJ + 1. */
iAx_and_isJ_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for ax in i32.[0, 1, 16777215, 16777216, 33554431] {
        i := CREATE_Ax(.OP_EXTRAARG, ax)
        testing.expect_eq(t, GET_OPCODE(i), OpCode.OP_EXTRAARG, "the opcode")
        testing.expect_eq(t, GETARG_Ax(i), cast[i32](ax), "Ax")
        j := CREATE_Ax(.OP_EXTRAARG, 0)
        SETARG_Ax(&j, ax)
        testing.expect_eq(t, j, i, "SETARG_Ax writes what CREATE_Ax did")
    }
    for sj in i32.[-16777215, -1, 0, 1, 16777215, 16777216] {
        // upstream's codesJ writes sJ in excess OFFSET_sJ, k 0
        i := CREATE_sJ(.OP_JMP, sj + OFFSET_sJ, 0)
        testing.expect_eq(t, GET_OPCODE(i), OpCode.OP_JMP, "the opcode")
        testing.expect_eq(t, GETARG_sJ(i), sj, "sJ")
        j := CREATE_sJ(.OP_JMP, OFFSET_sJ, 0)
        SETARG_sJ(&j, sj)
        testing.expect_eq(t, j, i, "SETARG_sJ writes what CREATE_sJ did")
    }
    return .Ok
}

/** Each SETARG_ changes its own field only, masking what's too big to its bits, as upstream's setarg does. */
setters_change_only_their_field #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    full := CREATE_ABCk(.OP_SETFIELD, 0xFF, 0xFF, 0xFF, 1)
    i := full
    SETARG_A(&i, 0)
    testing.expect_eq(t, i, full & ~cast[Instruction](0xFF << 7), "SETARG_A clears bits 7-14 only")
    i = full
    SETARG_B(&i, 0)
    testing.expect_eq(t, i, full & ~cast[Instruction](0xFF << 16), "SETARG_B clears bits 16-23 only")
    i = full
    SETARG_C(&i, 0)
    testing.expect_eq(t, i, full & 0x00FFFFFF, "SETARG_C clears bits 24-31 only")
    i = full
    SETARG_k(&i, 0)
    testing.expect_eq(t, i, full & ~cast[Instruction](1 << 15), "SETARG_k clears bit 15 only")
    i = 0
    SETARG_A(&i, 0x1FF)
    testing.expect_eq(t, i, cast[Instruction](0xFF << 7), "a value past 8 bits is masked to A's bits")
    i = 0
    SETARG_C(&i, -1)
    testing.expect_eq(t, GETARG_C(i), cast[i32](255), "-1 sets every bit of C, as cast_Inst(-1) does")
    testing.expect_eq(t, i, cast[Instruction](0xFF000000), "and no other")
    vfull := CREATE_vABCk(.OP_NEWTABLE, 0, 0x3F, 0x3FF, 1)
    i = vfull
    SETARG_vB(&i, 5)
    testing.expect_eq(t, GETARG_vB(i), cast[i32](5), "SETARG_vB")
    testing.expect_eq(t, GETARG_vC(i), cast[i32](0x3FF), "leaves vC")
    SETARG_vC(&i, 6)
    testing.expect_eq(t, GETARG_vC(i), cast[i32](6), "SETARG_vC")
    testing.expect_eq(t, GETARG_vB(i), cast[i32](5), "leaves vB")
    testing.expect_eq(t, GETARG_k(i), cast[i32](1), "and k")
    bx := CREATE_ABx(.OP_LOADK, 9, 0)
    SETARG_Bx(&bx, MAXARG_Bx)
    testing.expect_eq(t, GETARG_Bx(bx), cast[i32](MAXARG_Bx), "SETARG_Bx")
    testing.expect_eq(t, GETARG_A(bx), cast[i32](9), "leaves A")
    return .Ok
}

/** SET_OPCODE changes the opcode only, for every opcode. */
set_opcode_keeps_the_fields #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    i := CREATE_ABCk(.OP_MOVE, 0xAB, 0xCD, 0xEF, 1)
    for n in 0..<NUM_OPCODES {
        op := cast[OpCode](n)
        SET_OPCODE(&i, op)
        testing.expect_eq(t, GET_OPCODE(i), op, "the opcode set")
        testing.expect_eq(t, i >> POS_A, CREATE_ABCk(.OP_MOVE, 0xAB, 0xCD, 0xEF, 1) >> POS_A, "the rest kept")
    }
    return .Ok
}

/**
 * The 8-bit fields index a 256-slot frame with no check: luaV_execute's frame view relies on the masks' bound
 * reaching the caller (plan.md 2.3). This compiles only if the prover sees it.
 */
register_fields_index_a_frame_unchecked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame : u8[256]
    i : Instruction = 0xFFFFFFFF
    frame[GETARG_A(i)] = 1
    j := CREATE_ABCk(.OP_ADD, 1, 2, 3, 0)
    frame[GETARG_B(j)] = 3
    frame[GETARG_C(j)] = 4
    testing.expect_eq(t, frame[255], cast[u8](1), "A of all ones is 255")
    testing.expect_eq(t, frame[2], cast[u8](3), "B")
    testing.expect_eq(t, frame[3], cast[u8](4), "C")
    return .Ok
}

/** luaP_opmodes is upstream's table, byte for byte (the expectation is computed from lopcodes.c's opmode lines). */
opmodes_are_upstreams #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.require_eq(t, UPSTREAM_OPMODES.count, luaP_opmodes.count, "one byte per opcode")?
    for expected, n in UPSTREAM_OPMODES {
        testing.expect_eq(t, luaP_opmodes[n], expected, "each opcode has upstream's properties")
    }
    return .Ok
}

/** The property readers read luaP_opmodes' bits as upstream's macros do, on opcodes of each kind. */
opmode_readers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, getOpMode(.OP_MOVE), OpMode.iABC, "MOVE is iABC")
    testing.expect_eq(t, getOpMode(.OP_NEWTABLE), OpMode.ivABC, "NEWTABLE is ivABC")
    testing.expect_eq(t, getOpMode(.OP_SETLIST), OpMode.ivABC, "SETLIST is ivABC")
    testing.expect_eq(t, getOpMode(.OP_LOADK), OpMode.iABx, "LOADK is iABx")
    testing.expect_eq(t, getOpMode(.OP_LOADI), OpMode.iAsBx, "LOADI is iAsBx")
    testing.expect_eq(t, getOpMode(.OP_EXTRAARG), OpMode.iAx, "EXTRAARG is iAx")
    testing.expect_eq(t, getOpMode(.OP_JMP), OpMode.isJ, "JMP is isJ")
    testing.expect_eq(t, getOpMode(.OP_ERRNNIL), OpMode.iABx, "5.5's ERRNNIL is iABx")
    testing.expect(t, testAMode(.OP_MOVE) && !testAMode(.OP_SETUPVAL), "A mode: MOVE sets A, SETUPVAL doesn't")
    testing.expect(t, testTMode(.OP_EQ) && testTMode(.OP_TESTSET) && !testTMode(.OP_JMP), "T mode: the tests")
    testing.expect(t, testMMMode(.OP_MMBIN) && testMMMode(.OP_MMBINK) && !testMMMode(.OP_ADD), "MM mode")
    testing.expect(t, testITMode(.OP_CALL) && testITMode(.OP_RETURN) && testITMode(.OP_SETLIST), "IT mode")
    testing.expect(t, !testITMode(.OP_VARARG) && !testITMode(.OP_VARARGPREP), "IT mode: not VARARG(PREP)'s bit")
    testing.expect(t, testOTMode(.OP_CALL) && testOTMode(.OP_VARARG) && !testOTMode(.OP_RETURN), "OT mode")
    return .Ok
}

/** luaP_isIT: VARARGPREP always; SETLIST when vB is 0; CALL, TAILCALL and RETURN when B is 0; nothing else. */
isIT_cases #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(t, luaP_isIT(CREATE_ABCk(.OP_VARARGPREP, 0, 1, 0, 0)), "VARARGPREP uses top")
    testing.expect(t, luaP_isIT(CREATE_vABCk(.OP_SETLIST, 0, 0, 5, 0)), "SETLIST with vB 0 uses top")
    testing.expect(t, !luaP_isIT(CREATE_vABCk(.OP_SETLIST, 0, 3, 0, 0)), "SETLIST with vB 3 doesn't")
    testing.expect(t, luaP_isIT(CREATE_ABCk(.OP_CALL, 0, 0, 1, 0)), "CALL with B 0 uses top")
    testing.expect(t, !luaP_isIT(CREATE_ABCk(.OP_CALL, 0, 2, 0, 0)), "CALL with B 2 doesn't")
    testing.expect(t, luaP_isIT(CREATE_ABCk(.OP_TAILCALL, 0, 0, 0, 0)), "TAILCALL with B 0")
    testing.expect(t, luaP_isIT(CREATE_ABCk(.OP_RETURN, 0, 0, 0, 0)), "RETURN with B 0")
    testing.expect(t, !luaP_isIT(CREATE_ABCk(.OP_MOVE, 0, 0, 0, 0)), "MOVE with B 0 doesn't: no IT bit")
    testing.expect(t, !luaP_isIT(CREATE_ABCk(.OP_VARARG, 0, 0, 0, 0)), "VARARG doesn't use top")
    // luaK_finish's check, as upstream writes it: an instruction uses top exactly when the one before it set top
    multret := CREATE_ABCk(.OP_CALL, 0, 1, 0, 0)
    fixed := CREATE_ABCk(.OP_CALL, 0, 1, 2, 0)
    uses := CREATE_ABCk(.OP_RETURN, 0, 0, 0, 0)
    keeps := CREATE_ABCk(.OP_RETURN, 0, 2, 0, 0)
    testing.expect(t, luaP_isOT(multret) == luaP_isIT(uses), "a multiple-result call, then a return of all of them")
    testing.expect(t, luaP_isOT(fixed) == luaP_isIT(keeps), "a one-result call, then a return of one value")
    testing.expect(t, luaP_isOT(multret) != luaP_isIT(keeps), "a mismatch is caught")
    return .Ok
}

/** luaP_isOT: TAILCALL always; CALL and VARARG when C is 0 (multiple results); nothing else. */
isOT_cases #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(t, luaP_isOT(CREATE_ABCk(.OP_TAILCALL, 0, 1, 1, 0)), "TAILCALL sets top whatever C is")
    testing.expect(t, luaP_isOT(CREATE_ABCk(.OP_CALL, 0, 1, 0, 0)), "CALL with C 0 sets top")
    testing.expect(t, !luaP_isOT(CREATE_ABCk(.OP_CALL, 0, 1, 2, 0)), "CALL with C 2 doesn't")
    testing.expect(t, luaP_isOT(CREATE_ABCk(.OP_VARARG, 0, 0, 0, 0)), "VARARG with C 0 sets top")
    testing.expect(t, !luaP_isOT(CREATE_ABCk(.OP_RETURN, 0, 0, 0, 0)), "RETURN doesn't")
    testing.expect(t, !luaP_isOT(CREATE_ABCk(.OP_MOVE, 0, 0, 0, 0)), "MOVE doesn't")
    return .Ok
}

/** opnames is upstream's lopnames.h, in ORDER OP, without its NULL. */
opnames_are_upstreams #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.require_eq(t, UPSTREAM_OPNAMES.count, opnames.count, "one name per opcode")?
    for expected, n in UPSTREAM_OPNAMES {
        testing.expect_eq(t, opnames[n], expected, "each opcode has upstream's name")
    }
    testing.expect_eq(t, opnames[cast[usize](OpCode.OP_GETVARG)], "GETVARG", "a 5.5 opcode at its place")
    return .Ok
}

/** int2sC and sC2int are inverses, centered on OFFSET_sC. */
sC_conversions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, int2sC(0), 127, "0 is 127")
    testing.expect_eq(t, int2sC(-127), 0, "the least is 0")
    testing.expect_eq(t, int2sC(128), 255, "the most is 255")
    for v in cast[i32](-127)..=128 {
        testing.expect_eq(t, sC2int(int2sC(v)), v, "each value round trips")
    }
    return .Ok
}

/*
 * Generated by gen_opmodes.py from upstream lopcodes.c: each opcode's properties byte, computed from its opmode(...)
 * line
 */
UPSTREAM_OPMODES :: u8.[
    0x08, // OP_MOVE
    0x0B, // OP_LOADI
    0x0B, // OP_LOADF
    0x0A, // OP_LOADK
    0x0A, // OP_LOADKX
    0x08, // OP_LOADFALSE
    0x08, // OP_LFALSESKIP
    0x08, // OP_LOADTRUE
    0x08, // OP_LOADNIL
    0x08, // OP_GETUPVAL
    0x00, // OP_SETUPVAL
    0x08, // OP_GETTABUP
    0x08, // OP_GETTABLE
    0x08, // OP_GETI
    0x08, // OP_GETFIELD
    0x00, // OP_SETTABUP
    0x00, // OP_SETTABLE
    0x00, // OP_SETI
    0x00, // OP_SETFIELD
    0x09, // OP_NEWTABLE
    0x08, // OP_SELF
    0x08, // OP_ADDI
    0x08, // OP_ADDK
    0x08, // OP_SUBK
    0x08, // OP_MULK
    0x08, // OP_MODK
    0x08, // OP_POWK
    0x08, // OP_DIVK
    0x08, // OP_IDIVK
    0x08, // OP_BANDK
    0x08, // OP_BORK
    0x08, // OP_BXORK
    0x08, // OP_SHLI
    0x08, // OP_SHRI
    0x08, // OP_ADD
    0x08, // OP_SUB
    0x08, // OP_MUL
    0x08, // OP_MOD
    0x08, // OP_POW
    0x08, // OP_DIV
    0x08, // OP_IDIV
    0x08, // OP_BAND
    0x08, // OP_BOR
    0x08, // OP_BXOR
    0x08, // OP_SHL
    0x08, // OP_SHR
    0x80, // OP_MMBIN
    0x80, // OP_MMBINI
    0x80, // OP_MMBINK
    0x08, // OP_UNM
    0x08, // OP_BNOT
    0x08, // OP_NOT
    0x08, // OP_LEN
    0x08, // OP_CONCAT
    0x00, // OP_CLOSE
    0x00, // OP_TBC
    0x05, // OP_JMP
    0x10, // OP_EQ
    0x10, // OP_LT
    0x10, // OP_LE
    0x10, // OP_EQK
    0x10, // OP_EQI
    0x10, // OP_LTI
    0x10, // OP_LEI
    0x10, // OP_GTI
    0x10, // OP_GEI
    0x10, // OP_TEST
    0x18, // OP_TESTSET
    0x68, // OP_CALL
    0x68, // OP_TAILCALL
    0x20, // OP_RETURN
    0x00, // OP_RETURN0
    0x00, // OP_RETURN1
    0x0A, // OP_FORLOOP
    0x0A, // OP_FORPREP
    0x02, // OP_TFORPREP
    0x00, // OP_TFORCALL
    0x0A, // OP_TFORLOOP
    0x21, // OP_SETLIST
    0x0A, // OP_CLOSURE
    0x48, // OP_VARARG
    0x08, // OP_GETVARG
    0x02, // OP_ERRNNIL
    0x00, // OP_VARARGPREP
    0x04 // OP_EXTRAARG
]

/* Generated from upstream lopnames.h */
UPSTREAM_OPNAMES :: string.[
    "MOVE",
    "LOADI",
    "LOADF",
    "LOADK",
    "LOADKX",
    "LOADFALSE",
    "LFALSESKIP",
    "LOADTRUE",
    "LOADNIL",
    "GETUPVAL",
    "SETUPVAL",
    "GETTABUP",
    "GETTABLE",
    "GETI",
    "GETFIELD",
    "SETTABUP",
    "SETTABLE",
    "SETI",
    "SETFIELD",
    "NEWTABLE",
    "SELF",
    "ADDI",
    "ADDK",
    "SUBK",
    "MULK",
    "MODK",
    "POWK",
    "DIVK",
    "IDIVK",
    "BANDK",
    "BORK",
    "BXORK",
    "SHLI",
    "SHRI",
    "ADD",
    "SUB",
    "MUL",
    "MOD",
    "POW",
    "DIV",
    "IDIV",
    "BAND",
    "BOR",
    "BXOR",
    "SHL",
    "SHR",
    "MMBIN",
    "MMBINI",
    "MMBINK",
    "UNM",
    "BNOT",
    "NOT",
    "LEN",
    "CONCAT",
    "CLOSE",
    "TBC",
    "JMP",
    "EQ",
    "LT",
    "LE",
    "EQK",
    "EQI",
    "LTI",
    "LEI",
    "GTI",
    "GEI",
    "TEST",
    "TESTSET",
    "CALL",
    "TAILCALL",
    "RETURN",
    "RETURN0",
    "RETURN1",
    "FORLOOP",
    "FORPREP",
    "TFORPREP",
    "TFORCALL",
    "TFORLOOP",
    "SETLIST",
    "CLOSURE",
    "VARARG",
    "GETVARG",
    "ERRNNIL",
    "VARARGPREP",
    "EXTRAARG"
]
