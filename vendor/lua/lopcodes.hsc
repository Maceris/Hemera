package lua

/*
 * lopcodes.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Opcodes for Lua virtual machine
 */

/** Whether all of lopcodes.c is ported. */
LOPCODES_PORTED :: false

OpMode :: enum #backed_by(u8) {
    iABC,
    ivABC,
    iABx,
    iAsBx,
    iAx,
    isJ,
}

OpCode :: enum #backed_by(u8) {
    OP_MOVE,
    OP_LOADI,
    OP_LOADF,
    OP_LOADK,
    OP_LOADKX,
    OP_LOADFALSE,
    OP_LFALSESKIP,
    OP_LOADTRUE,
    OP_LOADNIL,
    OP_GETUPVAL,
    OP_SETUPVAL,
    OP_GETTABUP,
    OP_GETTABLE,
    OP_GETI,
    OP_GETFIELD,
    OP_SETTABUP,
    OP_SETTABLE,
    OP_SETI,
    OP_SETFIELD,
    OP_NEWTABLE,
    OP_SELF,
    OP_ADDI,
    OP_ADDK,
    OP_SUBK,
    OP_MULK,
    OP_MODK,
    OP_POWK,
    OP_DIVK,
    OP_IDIVK,
    OP_BANDK,
    OP_BORK,
    OP_BXORK,
    OP_SHLI,
    OP_SHRI,
    OP_ADD,
    OP_SUB,
    OP_MUL,
    OP_MOD,
    OP_POW,
    OP_DIV,
    OP_IDIV,
    OP_BAND,
    OP_BOR,
    OP_BXOR,
    OP_SHL,
    OP_SHR,
    OP_MMBIN,
    OP_MMBINI,
    OP_MMBINK,
    OP_UNM,
    OP_BNOT,
    OP_NOT,
    OP_LEN,
    OP_CONCAT,
    OP_CLOSE,
    OP_TBC,
    OP_JMP,
    OP_EQ,
    OP_LT,
    OP_LE,
    OP_EQK,
    OP_EQI,
    OP_LTI,
    OP_LEI,
    OP_GTI,
    OP_GEI,
    OP_TEST,
    OP_TESTSET,
    OP_CALL,
    OP_TAILCALL,
    OP_RETURN,
    OP_RETURN0,
    OP_RETURN1,
    OP_FORLOOP,
    OP_FORPREP,
    OP_TFORPREP,
    OP_TFORCALL,
    OP_TFORLOOP,
    OP_SETLIST,
    OP_CLOSURE,
    OP_VARARG,
    OP_GETVARG,
    OP_ERRNNIL,
    OP_VARARGPREP,
    OP_EXTRAARG,
}

// lopcodes.h's constants
SIZE_C  :: 8
SIZE_vC :: 10
SIZE_B  :: 8
SIZE_vB :: 6
SIZE_A  :: 8
SIZE_OP :: 7
POS_OP  :: 0

/*
 * lopcodes.h's macros, to port as functions or constants (README, Names):
 *
 * #define SIZE_Bx (SIZE_C + SIZE_B + 1)
 * #define SIZE_Ax (SIZE_Bx + SIZE_A)
 * #define SIZE_sJ (SIZE_Bx + SIZE_A)
 * #define POS_A (POS_OP + SIZE_OP)
 * #define POS_k (POS_A + SIZE_A)
 * #define POS_B (POS_k + 1)
 * #define POS_vB (POS_k + 1)
 * #define POS_C (POS_B + SIZE_B)
 * #define POS_vC (POS_vB + SIZE_vB)
 * #define POS_Bx POS_k
 * #define POS_Ax POS_A
 * #define POS_sJ POS_A
 * #define L_INTHASBITS(b) ((UINT_MAX >> (b)) >= 1)
 * #define MAXARG_Bx ((1<<SIZE_Bx)-1)  (defined more than once, under #if)
 * #define OFFSET_sBx (MAXARG_Bx>>1)         / * 'sBx' is signed * /
 * #define MAXARG_Ax ((1<<SIZE_Ax)-1)  (defined more than once, under #if)
 * #define MAXARG_sJ ((1 << SIZE_sJ) - 1)  (defined more than once, under #if)
 * #define OFFSET_sJ (MAXARG_sJ >> 1)
 * #define MAXARG_A ((1<<SIZE_A)-1)
 * #define MAXARG_B ((1<<SIZE_B)-1)
 * #define MAXARG_vB ((1<<SIZE_vB)-1)
 * #define MAXARG_C ((1<<SIZE_C)-1)
 * #define MAXARG_vC ((1<<SIZE_vC)-1)
 * #define OFFSET_sC (MAXARG_C >> 1)
 * #define int2sC(i) ((i) + OFFSET_sC)
 * #define sC2int(i) ((i) - OFFSET_sC)
 * #define MASK1(n,p) ((~((~(Instruction)0)<<(n)))<<(p))
 * #define MASK0(n,p) (~MASK1(n,p))
 * #define GET_OPCODE(i) (cast(OpCode, ((i)>>POS_OP) & MASK1(SIZE_OP,0)))
 * #define SET_OPCODE(i,o) ((i) = (((i)&MASK0(SIZE_OP,POS_OP)) | \
 * 		((cast_Inst(o)<<POS_OP)&MASK1(SIZE_OP,POS_OP))))
 * #define checkopm(i,m) (getOpMode(GET_OPCODE(i)) == m)
 * #define getarg(i,pos,size) (cast_int(((i)>>(pos)) & MASK1(size,0)))
 * #define setarg(i,v,pos,size) ((i) = (((i)&MASK0(size,pos)) | \
 *                 ((cast_Inst(v)<<pos)&MASK1(size,pos))))
 * #define GETARG_A(i) getarg(i, POS_A, SIZE_A)
 * #define SETARG_A(i,v) setarg(i, v, POS_A, SIZE_A)
 * #define GETARG_B(i) \
 * 	check_exp(checkopm(i, iABC), getarg(i, POS_B, SIZE_B))
 * #define GETARG_vB(i) \
 * 	check_exp(checkopm(i, ivABC), getarg(i, POS_vB, SIZE_vB))
 * #define GETARG_sB(i) sC2int(GETARG_B(i))
 * #define SETARG_B(i,v) setarg(i, v, POS_B, SIZE_B)
 * #define SETARG_vB(i,v) setarg(i, v, POS_vB, SIZE_vB)
 * #define GETARG_C(i) \
 * 	check_exp(checkopm(i, iABC), getarg(i, POS_C, SIZE_C))
 * #define GETARG_vC(i) \
 * 	check_exp(checkopm(i, ivABC), getarg(i, POS_vC, SIZE_vC))
 * #define GETARG_sC(i) sC2int(GETARG_C(i))
 * #define SETARG_C(i,v) setarg(i, v, POS_C, SIZE_C)
 * #define SETARG_vC(i,v) setarg(i, v, POS_vC, SIZE_vC)
 * #define TESTARG_k(i) (cast_int(((i) & (1u << POS_k))))
 * #define GETARG_k(i) getarg(i, POS_k, 1)
 * #define SETARG_k(i,v) setarg(i, v, POS_k, 1)
 * #define GETARG_Bx(i) check_exp(checkopm(i, iABx), getarg(i, POS_Bx, SIZE_Bx))
 * #define SETARG_Bx(i,v) setarg(i, v, POS_Bx, SIZE_Bx)
 * #define GETARG_Ax(i) check_exp(checkopm(i, iAx), getarg(i, POS_Ax, SIZE_Ax))
 * #define SETARG_Ax(i,v) setarg(i, v, POS_Ax, SIZE_Ax)
 * #define GETARG_sBx(i) \
 * 	check_exp(checkopm(i, iAsBx), getarg(i, POS_Bx, SIZE_Bx) - OFFSET_sBx)
 * #define SETARG_sBx(i,b) SETARG_Bx((i),cast_uint((b)+OFFSET_sBx))
 * #define GETARG_sJ(i) \
 * 	check_exp(checkopm(i, isJ), getarg(i, POS_sJ, SIZE_sJ) - OFFSET_sJ)
 * #define SETARG_sJ(i,j) \
 * 	setarg(i, cast_uint((j)+OFFSET_sJ), POS_sJ, SIZE_sJ)
 * #define CREATE_ABCk(o,a,b,c,k) ((cast_Inst(o)<<POS_OP) \
 * 			| (cast_Inst(a)<<POS_A) \
 * 			| (cast_Inst(b)<<POS_B) \
 * 			| (cast_Inst(c)<<POS_C) \
 * 			| (cast_Inst(k)<<POS_k))
 * #define CREATE_vABCk(o,a,b,c,k) ((cast_Inst(o)<<POS_OP) \
 * 			| (cast_Inst(a)<<POS_A) \
 * 			| (cast_Inst(b)<<POS_vB) \
 * 			| (cast_Inst(c)<<POS_vC) \
 * 			| (cast_Inst(k)<<POS_k))
 * #define CREATE_ABx(o,a,bc) ((cast_Inst(o)<<POS_OP) \
 * 			| (cast_Inst(a)<<POS_A) \
 * 			| (cast_Inst(bc)<<POS_Bx))
 * #define CREATE_Ax(o,a) ((cast_Inst(o)<<POS_OP) \
 * 			| (cast_Inst(a)<<POS_Ax))
 * #define CREATE_sJ(o,j,k) ((cast_Inst(o) << POS_OP) \
 * 			| (cast_Inst(j) << POS_sJ) \
 * 			| (cast_Inst(k) << POS_k))
 * #define MAXINDEXRK MAXARG_B
 * #define MAX_FSTACK MAXARG_A
 * #define NO_REG MAX_FSTACK
 * #define NUM_OPCODES ((int)(OP_EXTRAARG) + 1)
 * #define getOpMode(m) (cast(enum OpMode, luaP_opmodes[m] & 7))
 * #define testAMode(m) (luaP_opmodes[m] & (1 << 3))
 * #define testTMode(m) (luaP_opmodes[m] & (1 << 4))
 * #define testMMMode(m) (luaP_opmodes[m] & (1 << 7))
 * #define luaP_isOT(i) \
 * 	(GET_OPCODE(i) == OP_TAILCALL || \
 * 	 ((luaP_opmodes[GET_OPCODE(i)] & (1 << 6)) && GETARG_C(i) == 0))
 */

/*
 * Upstream's luaP_opmodes, to port as a constant (README, Writing the Code):
 *
 * LUAI_DDEF const lu_byte luaP_opmodes[NUM_OPCODES] = {
 * / *       MM OT IT T  A  mode		   opcode  * /
 *   opmode(0, 0, 0, 0, 1, iABC)		/ * OP_MOVE * /
 *  ,opmode(0, 0, 0, 0, 1, iAsBx)		/ * OP_LOADI * /
 *  ,opmode(0, 0, 0, 0, 1, iAsBx)		/ * OP_LOADF * /
 *  ,opmode(0, 0, 0, 0, 1, iABx)		/ * OP_LOADK * /
 *  ,opmode(0, 0, 0, 0, 1, iABx)		/ * OP_LOADKX * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_LOADFALSE * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_LFALSESKIP * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_LOADTRUE * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_LOADNIL * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_GETUPVAL * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_SETUPVAL * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_GETTABUP * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_GETTABLE * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_GETI * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_GETFIELD * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_SETTABUP * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_SETTABLE * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_SETI * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_SETFIELD * /
 *  ,opmode(0, 0, 0, 0, 1, ivABC)		/ * OP_NEWTABLE * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_SELF * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_ADDI * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_ADDK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_SUBK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_MULK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_MODK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_POWK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_DIVK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_IDIVK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_BANDK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_BORK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_BXORK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_SHLI * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_SHRI * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_ADD * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_SUB * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_MUL * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_MOD * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_POW * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_DIV * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_IDIV * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_BAND * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_BOR * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_BXOR * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_SHL * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_SHR * /
 *  ,opmode(1, 0, 0, 0, 0, iABC)		/ * OP_MMBIN * /
 *  ,opmode(1, 0, 0, 0, 0, iABC)		/ * OP_MMBINI * /
 *  ,opmode(1, 0, 0, 0, 0, iABC)		/ * OP_MMBINK * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_UNM * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_BNOT * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_NOT * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_LEN * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_CONCAT * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_CLOSE * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_TBC * /
 *  ,opmode(0, 0, 0, 0, 0, isJ)		/ * OP_JMP * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_EQ * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_LT * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_LE * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_EQK * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_EQI * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_LTI * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_LEI * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_GTI * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_GEI * /
 *  ,opmode(0, 0, 0, 1, 0, iABC)		/ * OP_TEST * /
 *  ,opmode(0, 0, 0, 1, 1, iABC)		/ * OP_TESTSET * /
 *  ,opmode(0, 1, 1, 0, 1, iABC)		/ * OP_CALL * /
 *  ,opmode(0, 1, 1, 0, 1, iABC)		/ * OP_TAILCALL * /
 *  ,opmode(0, 0, 1, 0, 0, iABC)		/ * OP_RETURN * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_RETURN0 * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_RETURN1 * /
 *  ,opmode(0, 0, 0, 0, 1, iABx)		/ * OP_FORLOOP * /
 *  ,opmode(0, 0, 0, 0, 1, iABx)		/ * OP_FORPREP * /
 *  ,opmode(0, 0, 0, 0, 0, iABx)		/ * OP_TFORPREP * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_TFORCALL * /
 *  ,opmode(0, 0, 0, 0, 1, iABx)		/ * OP_TFORLOOP * /
 *  ,opmode(0, 0, 1, 0, 0, ivABC)		/ * OP_SETLIST * /
 *  ,opmode(0, 0, 0, 0, 1, iABx)		/ * OP_CLOSURE * /
 *  ,opmode(0, 1, 0, 0, 1, iABC)		/ * OP_VARARG * /
 *  ,opmode(0, 0, 0, 0, 1, iABC)		/ * OP_GETVARG * /
 *  ,opmode(0, 0, 0, 0, 0, iABx)		/ * OP_ERRNNIL * /
 *  ,opmode(0, 0, 0, 0, 0, iABC)		/ * OP_VARARGPREP * /
 *  ,opmode(0, 0, 0, 0, 0, iAx)		/ * OP_EXTRAARG * /
 * };
 */

/*
 ** Check whether instruction uses top. That happens for OP_VARARGPREP
 ** and for instructions that use multiple values set by the previous
 ** instruction.
 */
luaP_isIT :: fn(i : Instruction) -> i32 {
    not_ported("lopcodes.c's luaP_isIT isn't ported")
}
