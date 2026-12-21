package lua

/*
 * lopcodes.c from Lua 5.5.1, with lopcodes.h and lopnames.h, translated to Hemera (README.md). Under LICENSE.txt, as
 * upstream is.
 * Opcodes for Lua virtual machine
 */

/** Whether all of lopcodes.c is ported. */
LOPCODES_PORTED :: true

/*
 * ===========================================================================
 *   We assume that instructions are unsigned 32-bit integers.
 *   All instructions have an opcode in the first 7 bits.
 *   Instructions can have the following formats:
 *
 *         3 3 2 2 2 2 2 2 2 2 2 2 1 1 1 1 1 1 1 1 1 1 0 0 0 0 0 0 0 0 0 0
 *         1 0 9 8 7 6 5 4 3 2 1 0 9 8 7 6 5 4 3 2 1 0 9 8 7 6 5 4 3 2 1 0
 * iABC          C(8)     |      B(8)     |k|     A(8)      |   Op(7)     |
 * ivABC         vC(10)     |     vB(6)   |k|     A(8)      |   Op(7)     |
 * iABx                Bx(17)               |     A(8)      |   Op(7)     |
 * iAsBx              sBx (signed)(17)      |     A(8)      |   Op(7)     |
 * iAx                           Ax(25)                     |   Op(7)     |
 * isJ                           sJ (signed)(25)            |   Op(7)     |
 *
 *   ('v' stands for "variant", 's' for "signed", 'x' for "extended".)
 *   A signed argument is represented in excess K: The represented value is
 *   the written unsigned value minus K, where K is half (rounded down) the
 *   maximum value for the corresponding unsigned argument.
 * ===========================================================================
 */

/* basic instruction formats */
OpMode :: enum #backed_by(u8) {
    iABC,
    ivABC,
    iABx,
    iAsBx,
    iAx,
    isJ,
}

/*
 * R[x] - register
 * K[x] - constant (in constant table)
 * RK(x) == if k(i) then K[x] else R[x]
 */

/*
 * Grep "ORDER OP" if you change this enum.
 * See "Notes" below for more information about some instructions.
 *
 *   name          args    description
 */
OpCode :: enum #backed_by(u8) {
    OP_MOVE, // A B R[A] := R[B]
    OP_LOADI, // A sBx R[A] := sBx
    OP_LOADF, // A sBx R[A] := (lua_Number)sBx
    OP_LOADK, // A Bx R[A] := K[Bx]
    OP_LOADKX, // A R[A] := K[extra arg]
    OP_LOADFALSE, // A R[A] := false
    OP_LFALSESKIP, // A R[A] := false; pc++
    OP_LOADTRUE, // A R[A] := true
    OP_LOADNIL, // A B R[A], R[A+1], ..., R[A+B] := nil
    OP_GETUPVAL, // A B R[A] := UpValue[B]
    OP_SETUPVAL, // A B UpValue[B] := R[A]

    OP_GETTABUP, // A B C R[A] := UpValue[B][K[C]:shortstring]
    OP_GETTABLE, // A B C R[A] := R[B][R[C]]
    OP_GETI, // A B C R[A] := R[B][C]
    OP_GETFIELD, // A B C R[A] := R[B][K[C]:shortstring]

    OP_SETTABUP, // A B C UpValue[A][K[B]:shortstring] := RK(C)
    OP_SETTABLE, // A B C R[A][R[B]] := RK(C)
    OP_SETI, // A B C R[A][B] := RK(C)
    OP_SETFIELD, // A B C R[A][K[B]:shortstring] := RK(C)

    OP_NEWTABLE, // A vB vC k R[A] := {}

    OP_SELF, // A B C R[A+1] := R[B]; R[A] := R[B][K[C]:shortstring]

    OP_ADDI, // A B sC R[A] := R[B] + sC

    OP_ADDK, // A B C R[A] := R[B] + K[C]:number
    OP_SUBK, // A B C R[A] := R[B] - K[C]:number
    OP_MULK, // A B C R[A] := R[B] * K[C]:number
    OP_MODK, // A B C R[A] := R[B] % K[C]:number
    OP_POWK, // A B C R[A] := R[B] ^ K[C]:number
    OP_DIVK, // A B C R[A] := R[B] / K[C]:number
    OP_IDIVK, // A B C R[A] := R[B] // K[C]:number

    OP_BANDK, // A B C R[A] := R[B] & K[C]:integer
    OP_BORK, // A B C R[A] := R[B] | K[C]:integer
    OP_BXORK, // A B C R[A] := R[B] ~ K[C]:integer

    OP_SHLI, // A B sC R[A] := sC << R[B]
    OP_SHRI, // A B sC R[A] := R[B] >> sC

    OP_ADD, // A B C R[A] := R[B] + R[C]
    OP_SUB, // A B C R[A] := R[B] - R[C]
    OP_MUL, // A B C R[A] := R[B] * R[C]
    OP_MOD, // A B C R[A] := R[B] % R[C]
    OP_POW, // A B C R[A] := R[B] ^ R[C]
    OP_DIV, // A B C R[A] := R[B] / R[C]
    OP_IDIV, // A B C R[A] := R[B] // R[C]

    OP_BAND, // A B C R[A] := R[B] & R[C]
    OP_BOR, // A B C R[A] := R[B] | R[C]
    OP_BXOR, // A B C R[A] := R[B] ~ R[C]
    OP_SHL, // A B C R[A] := R[B] << R[C]
    OP_SHR, // A B C R[A] := R[B] >> R[C]

    OP_MMBIN, // A B C call C metamethod over R[A] and R[B]
    OP_MMBINI, // A sB C k call C metamethod over R[A] and sB
    OP_MMBINK, // A B C k call C metamethod over R[A] and K[B]

    OP_UNM, // A B R[A] := -R[B]
    OP_BNOT, // A B R[A] := ~R[B]
    OP_NOT, // A B R[A] := not R[B]
    OP_LEN, // A B R[A] := #R[B] (length operator)

    OP_CONCAT, // A B R[A] := R[A].. ... ..R[A + B - 1]

    OP_CLOSE, // A close all upvalues >= R[A]
    OP_TBC, // A mark variable A "to be closed"
    OP_JMP, // sJ pc += sJ
    OP_EQ, // A B k if ((R[A] == R[B]) ~= k) then pc++
    OP_LT, // A B k if ((R[A] <  R[B]) ~= k) then pc++
    OP_LE, // A B k if ((R[A] <= R[B]) ~= k) then pc++

    OP_EQK, // A B k if ((R[A] == K[B]) ~= k) then pc++
    OP_EQI, // A sB k if ((R[A] == sB) ~= k) then pc++
    OP_LTI, // A sB k if ((R[A] < sB) ~= k) then pc++
    OP_LEI, // A sB k if ((R[A] <= sB) ~= k) then pc++
    OP_GTI, // A sB k if ((R[A] > sB) ~= k) then pc++
    OP_GEI, // A sB k if ((R[A] >= sB) ~= k) then pc++

    OP_TEST, // A k if (not R[A] == k) then pc++
    OP_TESTSET, // A B k if (not R[B] == k) then pc++ else R[A] := R[B]

    OP_CALL, // A B C R[A], ... ,R[A+C-2] := R[A](R[A+1], ... ,R[A+B-1])
    OP_TAILCALL, // A B C k return R[A](R[A+1], ... ,R[A+B-1])

    OP_RETURN, // A B C k return R[A], ... ,R[A+B-2]
    OP_RETURN0, // return
    OP_RETURN1, // A return R[A]

    OP_FORLOOP, // A Bx update counters; if loop continues then pc-=Bx;
    OP_FORPREP, // A Bx <check values and prepare counters>; if not to run then pc+=Bx+1;

    OP_TFORPREP, // A Bx create upvalue for R[A + 3]; pc+=Bx
    OP_TFORCALL, // A C R[A+4], ... ,R[A+3+C] := R[A](R[A+1], R[A+2]);
    OP_TFORLOOP, // A Bx if R[A+2] ~= nil then { R[A]=R[A+2]; pc -= Bx }

    OP_SETLIST, // A vB vC k R[A][vC+i] := R[A+i], 1 <= i <= vB

    OP_CLOSURE, // A Bx R[A] := closure(KPROTO[Bx])

    OP_VARARG, // A B C k R[A], ..., R[A+C-2] = varargs

    OP_GETVARG, // A B C R[A] := R[B][R[C]], R[B] is vararg parameter

    OP_ERRNNIL, // A Bx raise error if R[A] ~= nil (K[Bx - 1] is global name)

    OP_VARARGPREP, // (adjust varargs)

    OP_EXTRAARG, // Ax extra (larger) argument for previous opcode
}

/** How many opcodes there are: OP_EXTRAARG is the last. */
NUM_OPCODES :: cast[i32](OpCode.OP_EXTRAARG) + 1

/*
 * size and position of opcode arguments.
 */
SIZE_C  :: 8
SIZE_vC :: 10
SIZE_B  :: 8
SIZE_vB :: 6
SIZE_Bx :: SIZE_C + SIZE_B + 1
SIZE_A  :: 8
SIZE_Ax :: SIZE_Bx + SIZE_A
SIZE_sJ :: SIZE_Bx + SIZE_A

SIZE_OP :: 7

POS_OP :: 0

POS_A  :: POS_OP + SIZE_OP
POS_k  :: POS_A + SIZE_A
POS_B  :: POS_k + 1
POS_vB :: POS_k + 1
POS_C  :: POS_B + SIZE_B
POS_vC :: POS_vB + SIZE_vB

POS_Bx :: POS_k

POS_Ax :: POS_A

POS_sJ :: POS_A

/*
 * limits for opcode arguments.
 * we use (signed) 'int' to manipulate most arguments,
 * so they must fit in ints.
 */

/*
 * Upstream: L_INTHASBITS(b) checks whether an int has at least b + 1 bits, picking INT_MAX for MAXARG_Bx, MAXARG_Ax
 * and MAXARG_sJ where it doesn't; an i32 has 32, more than every size here needs, so the first choice always holds.
 */
MAXARG_Bx :: (1 << SIZE_Bx) - 1

OFFSET_sBx :: MAXARG_Bx >> 1 // 'sBx' is signed

MAXARG_Ax :: (1 << SIZE_Ax) - 1

MAXARG_sJ :: (1 << SIZE_sJ) - 1

OFFSET_sJ :: MAXARG_sJ >> 1

MAXARG_A  :: (1 << SIZE_A) - 1
MAXARG_B  :: (1 << SIZE_B) - 1
MAXARG_vB :: (1 << SIZE_vB) - 1
MAXARG_C  :: (1 << SIZE_C) - 1
MAXARG_vC :: (1 << SIZE_vC) - 1
OFFSET_sC :: MAXARG_C >> 1

/** Signed argument i in excess K: the unsigned value a C or sB field holds for it. */
int2sC :: fn(i : i32) -> i32 {
    return i + OFFSET_sC
}

/** The signed value i, a C or sB field's unsigned value in excess K, stands for. */
sC2int :: fn(i : i32) -> i32 {
    return i - OFFSET_sC
}

/* creates a mask with 'n' 1 bits at position 'p' */

/** A mask with n 1 bits at position p; n + p is at most 32, n less than 32. */
MASK1 :: fn(n : u32, p : u32) -> Instruction {
    return (~(~cast[Instruction](0) << n)) << p
}

/* creates a mask with 'n' 0 bits at position 'p' */

/** A mask with n 0 bits at position p, the rest 1; n + p is at most 32, n less than 32. */
MASK0 :: fn(n : u32, p : u32) -> Instruction {
    return ~MASK1(n, p)
}

/*
 * the following macros help to manipulate instructions
 */

/**
 * Instruction i's opcode, its low 7 bits. A value past OP_EXTRAARG (85 to 127) is no opcode: the code generator never
 * makes one, and the verifier rejects a binary chunk holding one (lverify.hsc), so no code the VM runs has one.
 */
GET_OPCODE :: fn(i : Instruction) -> OpCode {
    op := (i >> POS_OP) & MASK1(SIZE_OP, 0)
    /*
     * Upstream: no check; a cast of 85 to 127 to OpCode is an enum value with no name, which the port asserts against
     * under LUAI_ASSERT. Neither the parser nor lundump (whose verifier rejects one, "invalid opcode") lets such an
     * instruction reach the VM; code that reads raw instructions of unknown origin uses lverify.hsc's rawopcode.
     */
    lua_assert(op < cast[u32](NUM_OPCODES))
    return cast[OpCode](op)
}

/** Sets *i's opcode to o, keeping its other fields. */
SET_OPCODE :: fn(i : ptr[mut Instruction], o : OpCode) {
    i^ = (i^ & MASK0(SIZE_OP, POS_OP)) | ((cast[Instruction](o) << POS_OP) & MASK1(SIZE_OP, POS_OP))
}

/** Whether instruction i's opcode has format m. */
checkopm :: fn(i : Instruction, m : OpMode) -> bool {
    return getOpMode(GET_OPCODE(i)) == m
}

/**
 * The size bits of i at pos, as an unsigned value below 2^size.
 *
 * Upstream: an int; a u32 here, the instruction's own type, which the GETARG_ getters give as an i32, upstream's int.
 * Each getter's mask bounds what it gives, which reaches its callers through the i32 (an 8-bit field is below 256).
 */
getarg :: fn(i : Instruction, pos : u32, size : u32) -> u32 {
    return (i >> pos) & MASK1(size, 0)
}

/** Sets the size bits of *i at pos to v's low size bits, keeping the others. */
setarg :: fn(i : ptr[mut Instruction], v : i32, pos : u32, size : u32) {
    i^ = (i^ & MASK0(size, pos)) | ((cast[Instruction](v) << pos) & MASK1(size, pos))
}

/** Field A of i, a register: at most MAXARG_A (255). Every format but iAx and isJ has it. */
GETARG_A :: fn(i : Instruction) -> i32 {
    return cast[i32]((i >> POS_A) & MAXARG_A)
}

/** Sets field A of *i to v's low 8 bits. */
SETARG_A :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_A, SIZE_A)
}

/** Field B of i, whose format must be iABC: at most MAXARG_B (255). */
GETARG_B :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .iABC))
    return cast[i32]((i >> POS_B) & MAXARG_B)
}

/** Field vB of i, whose format must be ivABC: at most MAXARG_vB (63). */
GETARG_vB :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .ivABC))
    return cast[i32]((i >> POS_vB) & MAXARG_vB)
}

/** Field B of i, an iABC, as the signed sB it holds in excess K: from -127 to 128. */
GETARG_sB :: fn(i : Instruction) -> i32 {
    return sC2int(GETARG_B(i))
}

/** Sets field B of *i to v's low 8 bits. */
SETARG_B :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_B, SIZE_B)
}

/** Sets field vB of *i to v's low 6 bits. */
SETARG_vB :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_vB, SIZE_vB)
}

/** Field C of i, whose format must be iABC: at most MAXARG_C (255). */
GETARG_C :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .iABC))
    return cast[i32]((i >> POS_C) & MAXARG_C)
}

/** Field vC of i, whose format must be ivABC: at most MAXARG_vC (1023). */
GETARG_vC :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .ivABC))
    return cast[i32]((i >> POS_vC) & MAXARG_vC)
}

/** Field C of i, an iABC, as the signed sC it holds in excess K: from -127 to 128. */
GETARG_sC :: fn(i : Instruction) -> i32 {
    return sC2int(GETARG_C(i))
}

/** Sets field C of *i to v's low 8 bits. */
SETARG_C :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_C, SIZE_C)
}

/** Sets field vC of *i to v's low 10 bits. */
SETARG_vC :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_vC, SIZE_vC)
}

/** Bit k of i in place: 0 when it's clear, 1 << POS_k (not 1) when it's set. */
TESTARG_k :: fn(i : Instruction) -> i32 {
    return cast[i32](i & (cast[u32](1) << POS_k))
}

/** Bit k of i: 0 or 1. */
GETARG_k :: fn(i : Instruction) -> i32 {
    return cast[i32](getarg(i, POS_k, 1))
}

/** Sets bit k of *i to v's low bit. */
SETARG_k :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_k, 1)
}

/** Field Bx of i, whose format must be iABx: at most MAXARG_Bx (2^17 - 1). */
GETARG_Bx :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .iABx))
    return cast[i32](getarg(i, POS_Bx, SIZE_Bx))
}

/** Sets field Bx of *i to v's low 17 bits. */
SETARG_Bx :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_Bx, SIZE_Bx)
}

/** Field Ax of i, whose format must be iAx: at most MAXARG_Ax (2^25 - 1). */
GETARG_Ax :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .iAx))
    return cast[i32](getarg(i, POS_Ax, SIZE_Ax))
}

/** Sets field Ax of *i to v's low 25 bits. */
SETARG_Ax :: fn(i : ptr[mut Instruction], v : i32) {
    setarg(i, v, POS_Ax, SIZE_Ax)
}

/** Field sBx of i, whose format must be iAsBx: from -OFFSET_sBx to OFFSET_sBx + 1. */
GETARG_sBx :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .iAsBx))
    return cast[i32](getarg(i, POS_Bx, SIZE_Bx)) - OFFSET_sBx
}

/** Sets field sBx of *i to b, which must be in GETARG_sBx's range. */
SETARG_sBx :: fn(i : ptr[mut Instruction], b : i32) {
    SETARG_Bx(i, b + OFFSET_sBx)
}

/** Field sJ of i, whose format must be isJ: from -OFFSET_sJ to OFFSET_sJ + 1. */
GETARG_sJ :: fn(i : Instruction) -> i32 {
    lua_assert(checkopm(i, .isJ))
    return cast[i32](getarg(i, POS_sJ, SIZE_sJ)) - OFFSET_sJ
}

/** Sets field sJ of *i to j, which must be in GETARG_sJ's range. */
SETARG_sJ :: fn(i : ptr[mut Instruction], j : i32) {
    setarg(i, j + OFFSET_sJ, POS_sJ, SIZE_sJ)
}

/**
 * An iABC instruction. Each field must fit its bits (a 8, b 8, c 8, k 1): upstream doesn't mask them, so one too big
 * spills into the next field.
 */
CREATE_ABCk :: fn(o : OpCode, a : i32, b : i32, c : i32, k : i32) -> Instruction {
    return (cast[Instruction](o) << POS_OP)
        | (cast[Instruction](a) << POS_A)
        | (cast[Instruction](b) << POS_B)
        | (cast[Instruction](c) << POS_C)
        | (cast[Instruction](k) << POS_k)
}

/** An ivABC instruction. Each field must fit its bits (a 8, b 6, c 10, k 1), unmasked as in CREATE_ABCk. */
CREATE_vABCk :: fn(o : OpCode, a : i32, b : i32, c : i32, k : i32) -> Instruction {
    return (cast[Instruction](o) << POS_OP)
        | (cast[Instruction](a) << POS_A)
        | (cast[Instruction](b) << POS_vB)
        | (cast[Instruction](c) << POS_vC)
        | (cast[Instruction](k) << POS_k)
}

/** An iABx instruction (or iAsBx, bc already in excess K). a must fit 8 bits and bc 17, unmasked. */
CREATE_ABx :: fn(o : OpCode, a : i32, bc : i32) -> Instruction {
    return (cast[Instruction](o) << POS_OP) | (cast[Instruction](a) << POS_A) | (cast[Instruction](bc) << POS_Bx)
}

/** An iAx instruction. a must fit 25 bits, unmasked. */
CREATE_Ax :: fn(o : OpCode, a : i32) -> Instruction {
    return (cast[Instruction](o) << POS_OP) | (cast[Instruction](a) << POS_Ax)
}

/** An isJ instruction, j already in excess K and k in bit POS_k; j must fit 25 bits, unmasked, so k lands inside it. */
CREATE_sJ :: fn(o : OpCode, j : i32, k : i32) -> Instruction {
    return (cast[Instruction](o) << POS_OP) | (cast[Instruction](j) << POS_sJ) | (cast[Instruction](k) << POS_k)
}

/** The largest index of a constant an RK operand can name (for debugging, upstream lets it be set lower). */
// ltests.h makes it 1, to give some bugs a chance (and the code generated differs: README, Tests)
MAXINDEXRK : i32 : #run (if LUA_TESTS { 1 } else { MAXARG_B })

/*
 * Maximum size for the stack of a Lua function. It must fit in 8 bits.
 * The highest valid register is one less than this value.
 */
MAX_FSTACK :: MAXARG_A

/*
 * Invalid register (one more than last valid register).
 */
NO_REG :: MAX_FSTACK

/*
 * ===========================================================================
 *   Notes:
 *
 *   (*) Opcode OP_LFALSESKIP is used to convert a condition to a boolean
 *   value, in a code equivalent to (not cond ? false : true).  (It
 *   produces false and skips the next instruction producing true.)
 *
 *   (*) Opcodes OP_MMBIN and variants follow each arithmetic and
 *   bitwise opcode. If the operation succeeds, it skips this next
 *   opcode. Otherwise, this opcode calls the corresponding metamethod.
 *
 *   (*) Opcode OP_TESTSET is used in short-circuit expressions that need
 *   both to jump and to produce a value, such as (a = b or c).
 *
 *   (*) In OP_CALL, if (B == 0) then B = top - A. If (C == 0), then
 *   'top' is set to last_result+1, so next open instruction (OP_CALL,
 *   OP_RETURN*, OP_SETLIST) may use 'top'.
 *
 *   (*) In OP_VARARG, if (C == 0) then use actual number of varargs and
 *   set top (like in OP_CALL with C == 0). 'k' means function has a
 *   vararg table, which is in R[B].
 *
 *   (*) In OP_RETURN, if (B == 0) then return up to 'top'.
 *
 *   (*) In OP_LOADKX and OP_NEWTABLE, the next instruction is always
 *   OP_EXTRAARG.
 *
 *   (*) In OP_SETLIST, if (B == 0) then real B = 'top'; if k, then
 *   real C = EXTRAARG _ C (the bits of EXTRAARG concatenated with the
 *   bits of C).
 *
 *   (*) In OP_NEWTABLE, vB is log2 of the hash size (which is always a
 *   power of 2) plus 1, or zero for size zero. If not k, the array size
 *   is vC. Otherwise, the array size is EXTRAARG _ vC.
 *
 *   (*) In OP_ERRNNIL, (Bx == 0) means index of global name doesn't
 *   fit in Bx. (So, that name is not available for the error message.)
 *
 *   (*) For comparisons, k specifies what condition the test should accept
 *   (true or false).
 *
 *   (*) In OP_MMBINI/OP_MMBINK, k means the arguments were flipped
 *   (the constant is the first operand).
 *
 *   (*) All comparison and test instructions assume that the instruction
 *   being skipped (pc++) is a jump.
 *
 *   (*) In instructions OP_RETURN/OP_TAILCALL, 'k' specifies that the
 *   function builds upvalues, which may need to be closed. C > 0 means
 *   the function has hidden vararg arguments, so that its 'func' must be
 *   corrected before returning; in this case, (C - 1) is its number of
 *   fixed parameters.
 *
 *   (*) In comparisons with an immediate operand, C signals whether the
 *   original operand was a float. (It must be corrected in case of
 *   metamethods.)
 *
 * ===========================================================================
 */

/*
 * masks for instruction properties. The format is:
 * bits 0-2: op mode
 * bit 3: instruction set register A
 * bit 4: operator is a test (next instruction must be a jump)
 * bit 5: used by 'luaP_isIT'
 * bit 6: used by 'luaP_isOT'
 * bit 7: instruction is an MM instruction (call a metamethod)
 */

/** An opcode's properties, as luaP_opmodes keeps them: each flag 0 or 1, and its format. */
opmode :: fn(mm : i32, ot : i32, it : i32, t : i32, a : i32, m : OpMode) -> lu_byte {
    return cast[lu_byte]((mm << 7) | (ot << 6) | (it << 5) | (t << 4) | (a << 3) | cast[i32](m))
}

/* ORDER OP */

/** Each opcode's properties, by opcode: its format in bits 0-2 and the flags above. */
luaP_opmodes : lu_byte[NUM_OPCODES] : lu_byte.[
    //     MM OT IT T  A  mode         opcode
    opmode(0, 0, 0, 0, 1, .iABC), // OP_MOVE
    opmode(0, 0, 0, 0, 1, .iAsBx), // OP_LOADI
    opmode(0, 0, 0, 0, 1, .iAsBx), // OP_LOADF
    opmode(0, 0, 0, 0, 1, .iABx), // OP_LOADK
    opmode(0, 0, 0, 0, 1, .iABx), // OP_LOADKX
    opmode(0, 0, 0, 0, 1, .iABC), // OP_LOADFALSE
    opmode(0, 0, 0, 0, 1, .iABC), // OP_LFALSESKIP
    opmode(0, 0, 0, 0, 1, .iABC), // OP_LOADTRUE
    opmode(0, 0, 0, 0, 1, .iABC), // OP_LOADNIL
    opmode(0, 0, 0, 0, 1, .iABC), // OP_GETUPVAL
    opmode(0, 0, 0, 0, 0, .iABC), // OP_SETUPVAL
    opmode(0, 0, 0, 0, 1, .iABC), // OP_GETTABUP
    opmode(0, 0, 0, 0, 1, .iABC), // OP_GETTABLE
    opmode(0, 0, 0, 0, 1, .iABC), // OP_GETI
    opmode(0, 0, 0, 0, 1, .iABC), // OP_GETFIELD
    opmode(0, 0, 0, 0, 0, .iABC), // OP_SETTABUP
    opmode(0, 0, 0, 0, 0, .iABC), // OP_SETTABLE
    opmode(0, 0, 0, 0, 0, .iABC), // OP_SETI
    opmode(0, 0, 0, 0, 0, .iABC), // OP_SETFIELD
    opmode(0, 0, 0, 0, 1, .ivABC), // OP_NEWTABLE
    opmode(0, 0, 0, 0, 1, .iABC), // OP_SELF
    opmode(0, 0, 0, 0, 1, .iABC), // OP_ADDI
    opmode(0, 0, 0, 0, 1, .iABC), // OP_ADDK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_SUBK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_MULK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_MODK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_POWK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_DIVK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_IDIVK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_BANDK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_BORK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_BXORK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_SHLI
    opmode(0, 0, 0, 0, 1, .iABC), // OP_SHRI
    opmode(0, 0, 0, 0, 1, .iABC), // OP_ADD
    opmode(0, 0, 0, 0, 1, .iABC), // OP_SUB
    opmode(0, 0, 0, 0, 1, .iABC), // OP_MUL
    opmode(0, 0, 0, 0, 1, .iABC), // OP_MOD
    opmode(0, 0, 0, 0, 1, .iABC), // OP_POW
    opmode(0, 0, 0, 0, 1, .iABC), // OP_DIV
    opmode(0, 0, 0, 0, 1, .iABC), // OP_IDIV
    opmode(0, 0, 0, 0, 1, .iABC), // OP_BAND
    opmode(0, 0, 0, 0, 1, .iABC), // OP_BOR
    opmode(0, 0, 0, 0, 1, .iABC), // OP_BXOR
    opmode(0, 0, 0, 0, 1, .iABC), // OP_SHL
    opmode(0, 0, 0, 0, 1, .iABC), // OP_SHR
    opmode(1, 0, 0, 0, 0, .iABC), // OP_MMBIN
    opmode(1, 0, 0, 0, 0, .iABC), // OP_MMBINI
    opmode(1, 0, 0, 0, 0, .iABC), // OP_MMBINK
    opmode(0, 0, 0, 0, 1, .iABC), // OP_UNM
    opmode(0, 0, 0, 0, 1, .iABC), // OP_BNOT
    opmode(0, 0, 0, 0, 1, .iABC), // OP_NOT
    opmode(0, 0, 0, 0, 1, .iABC), // OP_LEN
    opmode(0, 0, 0, 0, 1, .iABC), // OP_CONCAT
    opmode(0, 0, 0, 0, 0, .iABC), // OP_CLOSE
    opmode(0, 0, 0, 0, 0, .iABC), // OP_TBC
    opmode(0, 0, 0, 0, 0, .isJ), // OP_JMP
    opmode(0, 0, 0, 1, 0, .iABC), // OP_EQ
    opmode(0, 0, 0, 1, 0, .iABC), // OP_LT
    opmode(0, 0, 0, 1, 0, .iABC), // OP_LE
    opmode(0, 0, 0, 1, 0, .iABC), // OP_EQK
    opmode(0, 0, 0, 1, 0, .iABC), // OP_EQI
    opmode(0, 0, 0, 1, 0, .iABC), // OP_LTI
    opmode(0, 0, 0, 1, 0, .iABC), // OP_LEI
    opmode(0, 0, 0, 1, 0, .iABC), // OP_GTI
    opmode(0, 0, 0, 1, 0, .iABC), // OP_GEI
    opmode(0, 0, 0, 1, 0, .iABC), // OP_TEST
    opmode(0, 0, 0, 1, 1, .iABC), // OP_TESTSET
    opmode(0, 1, 1, 0, 1, .iABC), // OP_CALL
    opmode(0, 1, 1, 0, 1, .iABC), // OP_TAILCALL
    opmode(0, 0, 1, 0, 0, .iABC), // OP_RETURN
    opmode(0, 0, 0, 0, 0, .iABC), // OP_RETURN0
    opmode(0, 0, 0, 0, 0, .iABC), // OP_RETURN1
    opmode(0, 0, 0, 0, 1, .iABx), // OP_FORLOOP
    opmode(0, 0, 0, 0, 1, .iABx), // OP_FORPREP
    opmode(0, 0, 0, 0, 0, .iABx), // OP_TFORPREP
    opmode(0, 0, 0, 0, 0, .iABC), // OP_TFORCALL
    opmode(0, 0, 0, 0, 1, .iABx), // OP_TFORLOOP
    opmode(0, 0, 1, 0, 0, .ivABC), // OP_SETLIST
    opmode(0, 0, 0, 0, 1, .iABx), // OP_CLOSURE
    opmode(0, 1, 0, 0, 1, .iABC), // OP_VARARG
    opmode(0, 0, 0, 0, 1, .iABC), // OP_GETVARG
    opmode(0, 0, 0, 0, 0, .iABx), // OP_ERRNNIL
    opmode(0, 0, 0, 0, 0, .iABC), // OP_VARARGPREP
    opmode(0, 0, 0, 0, 0, .iAx) // OP_EXTRAARG
]

/** Opcode m's format. */
getOpMode :: fn(m : OpCode) -> OpMode {
    return cast[OpMode](luaP_opmodes[cast[usize](m)] & 7)
}

/** Whether opcode m sets register A. */
testAMode :: fn(m : OpCode) -> bool {
    return (luaP_opmodes[cast[usize](m)] & (1 << 3)) != 0
}

/** Whether opcode m is a test: the next instruction must be a jump. */
testTMode :: fn(m : OpCode) -> bool {
    return (luaP_opmodes[cast[usize](m)] & (1 << 4)) != 0
}

/** Whether opcode m may use the top its previous instruction set (lopcodes.c's testITMode, for luaP_isIT). */
testITMode :: fn(m : OpCode) -> bool {
    return (luaP_opmodes[cast[usize](m)] & (1 << 5)) != 0
}

/** Whether opcode m may set top for the next instruction (upstream reads the bit inline, in luaP_isOT). */
testOTMode :: fn(m : OpCode) -> bool {
    return (luaP_opmodes[cast[usize](m)] & (1 << 6)) != 0
}

/** Whether opcode m calls a metamethod (an MM instruction). */
testMMMode :: fn(m : OpCode) -> bool {
    return (luaP_opmodes[cast[usize](m)] & (1 << 7)) != 0
}

/*
 * Check whether instruction sets top for next instruction, that is,
 * it results in multiple values. Used only for tests.
 */

/** Whether instruction i sets top for the next one: a tail call, or an OT opcode with C 0 (multiple results). */
luaP_isOT :: fn(i : Instruction) -> bool {
    return GET_OPCODE(i) == .OP_TAILCALL || (testOTMode(GET_OPCODE(i)) && GETARG_C(i) == 0)
}

/*
 * Check whether instruction uses top. That happens for OP_VARARGPREP
 * and for instructions that use multiple values set by the previous
 * instruction.
 */

/**
 * Whether instruction i uses the top the previous one set: OP_VARARGPREP, OP_SETLIST with vB 0, and an IT opcode
 * (call, tail call, return) with B 0.
 *
 * @return true if it does.
 */
luaP_isIT :: fn(i : Instruction) -> bool {
    // Upstream: returns int (1 or 0); bool here, like luaP_isOT, so luaK_finish's luaP_isOT(...) == luaP_isIT(...)
    op := GET_OPCODE(i)
    switch op {
        case .OP_SETLIST: return GETARG_vB(i) == 0
        case .OP_VARARGPREP: return true
        case _: return testITMode(GET_OPCODE(i)) && GETARG_B(i) == 0
    }
}

/*
 * lopnames.h: Opcode names
 */

/* ORDER OP */

/**
 * Each opcode's name, by opcode, without its OP_ prefix. Upstream ends the array with NULL, which the count replaces.
 */
opnames : string[NUM_OPCODES] : string.[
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
