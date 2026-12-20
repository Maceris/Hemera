package lua

/*
 * lcode.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Code generator for Lua
 */

/** Whether all of lcode.c is ported. */
LCODE_PORTED :: false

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

/*
 * lcode.h's macros, to port as functions or constants (README, Names):
 *
 * #define foldbinop(op) ((op) <= OPR_SHR)
 * #define luaK_codeABC(fs,o,a,b,c) luaK_codeABCk(fs,o,a,b,c,0)
 * #define getinstruction(fs,e) ((fs)->f->code[(e)->u.info])
 * #define luaK_setmultret(fs,e) luaK_setreturns(fs, e, LUA_MULTRET)
 * #define luaK_jumpto(fs,t) luaK_patchlist(fs, luaK_jump(fs), t)
 */

/* semantic error */
luaK_semerror :: fn(ls : ptr[mut LexState], fmt : string, args : any...) -> Thrown {
    not_ported("lcode.c's luaK_semerror isn't ported")
}

/*
 ** If expression is a numeric constant, fills 'v' with its value
 ** and returns 1. Otherwise, returns 0.
 */
tonumeral :: fn(e : ptr[expdesc], v : ptr[mut TValue]) -> i32 {
    not_ported("lcode.c's tonumeral isn't ported")
}

/*
 ** Get the constant value from a constant expression
 */
const2val :: fn(fs : ptr[mut FuncState], e : ptr[expdesc]) -> ptr[mut TValue] {
    not_ported("lcode.c's const2val isn't ported")
}

/*
 ** If expression is a constant, fills 'v' with its value
 ** and returns 1. Otherwise, returns 0.
 */
luaK_exp2const :: fn(fs : ptr[mut FuncState], e : ptr[expdesc], v : ptr[mut TValue]) -> i32 {
    not_ported("lcode.c's luaK_exp2const isn't ported")
}

/*
 ** Return the previous instruction of the current code. If there
 ** may be a jump target between the current instruction and the
 ** previous one, return an invalid instruction (to avoid wrong
 ** optimizations).
 */
previousinstruction :: fn(fs : ptr[mut FuncState]) -> ptr[mut Instruction] {
    not_ported("lcode.c's previousinstruction isn't ported")
}

/*
 ** Create a OP_LOADNIL instruction, but try to optimize: if the previous
 ** instruction is also OP_LOADNIL and ranges are compatible, adjust
 ** range of previous instruction instead of emitting a new one. (For
 ** instance, 'local a; local b' will generate a single opcode.)
 */
luaK_nil :: fn(fs : ptr[mut FuncState], from : i32, n : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_nil isn't ported")
}

/*
 ** Gets the destination address of a jump instruction. Used to traverse
 ** a list of jumps.
 */
getjump :: fn(fs : ptr[mut FuncState], pc : i32) -> i32 {
    not_ported("lcode.c's getjump isn't ported")
}

/*
 ** Fix jump instruction at position 'pc' to jump to 'dest'.
 ** (Jump addresses are relative in Lua)
 */
fixjump :: fn(fs : ptr[mut FuncState], pc : i32, dest : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's fixjump isn't ported")
}

/*
 ** Concatenate jump-list 'l2' into jump-list 'l1'
 */
luaK_concat :: fn(fs : ptr[mut FuncState], l1 : ptr[mut i32], l2 : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_concat isn't ported")
}

/*
 ** Create a jump instruction and return its position, so its destination
 ** can be fixed later (with 'fixjump').
 */
luaK_jump :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_jump isn't ported")
}

/*
 ** Code a 'return' instruction
 */
luaK_ret :: fn(fs : ptr[mut FuncState], first : i32, nret : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_ret isn't ported")
}

/*
 ** Code a "conditional jump", that is, a test or comparison opcode
 ** followed by a jump. Return jump position.
 */
condjump :: fn(fs : ptr[mut FuncState], op : OpCode, A : i32, B : i32, C : i32, k : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's condjump isn't ported")
}

/*
 ** returns current 'pc' and marks it as a jump target (to avoid wrong
 ** optimizations with consecutive instructions not in the same basic block).
 */
luaK_getlabel :: fn(fs : ptr[mut FuncState]) -> i32 {
    not_ported("lcode.c's luaK_getlabel isn't ported")
}

/*
 ** Returns the position of the instruction "controlling" a given
 ** jump (that is, its condition), or the jump itself if it is
 ** unconditional.
 */
getjumpcontrol :: fn(fs : ptr[mut FuncState], pc : i32) -> ptr[mut Instruction] {
    not_ported("lcode.c's getjumpcontrol isn't ported")
}

/*
 ** Patch destination register for a TESTSET instruction.
 ** If instruction in position 'node' is not a TESTSET, return 0 ("fails").
 ** Otherwise, if 'reg' is not 'NO_REG', set it as the destination
 ** register. Otherwise, change instruction to a simple 'TEST' (produces
 ** no register value)
 */
patchtestreg :: fn(fs : ptr[mut FuncState], node : i32, reg : i32) -> i32 {
    not_ported("lcode.c's patchtestreg isn't ported")
}

/*
 ** Traverse a list of tests ensuring no one produces a value
 */
removevalues :: fn(fs : ptr[mut FuncState], list : i32) {
    not_ported("lcode.c's removevalues isn't ported")
}

/*
 ** Traverse a list of tests, patching their destination address and
 ** registers: tests producing values jump to 'vtarget' (and put their
 ** values in 'reg'), other tests jump to 'dtarget'.
 */
patchlistaux :: fn(
    fs : ptr[mut FuncState],
    list : i32,
    vtarget : i32,
    reg : i32,
    dtarget : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's patchlistaux isn't ported")
}

/*
 ** Path all jumps in 'list' to jump to 'target'.
 ** (The assert means that we cannot fix a jump to a forward address
 ** because we only know addresses once code is generated.)
 */
luaK_patchlist :: fn(fs : ptr[mut FuncState], list : i32, target : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_patchlist isn't ported")
}

luaK_patchtohere :: fn(fs : ptr[mut FuncState], list : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_patchtohere isn't ported")
}

/*
 ** Save line info for a new instruction. If difference from last line
 ** does not fit in a byte, of after that many instructions, save a new
 ** absolute line info; (in that case, the special value 'ABSLINEINFO'
 ** in 'lineinfo' signals the existence of this absolute information.)
 ** Otherwise, store the difference from last line in 'lineinfo'.
 */
savelineinfo :: fn(fs : ptr[mut FuncState], f : ptr[mut Proto], line : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's savelineinfo isn't ported")
}

/*
 ** Remove line information from the last instruction.
 ** If line information for that instruction is absolute, set 'iwthabs'
 ** above its max to force the new (replacing) instruction to have
 ** absolute line info, too.
 */
removelastlineinfo :: fn(fs : ptr[mut FuncState]) {
    not_ported("lcode.c's removelastlineinfo isn't ported")
}

/*
 ** Remove the last instruction created, correcting line information
 ** accordingly.
 */
removelastinstruction :: fn(fs : ptr[mut FuncState]) {
    not_ported("lcode.c's removelastinstruction isn't ported")
}

/*
 ** Emit instruction 'i', checking for array sizes and saving also its
 ** line information. Return 'i' position.
 */
luaK_code :: fn(fs : ptr[mut FuncState], i : Instruction) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_code isn't ported")
}

/*
 ** Format and emit an 'iABC' instruction. (Assertions check consistency
 ** of parameters versus opcode.)
 */
luaK_codeABCk :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, B : i32, C : i32, k : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_codeABCk isn't ported")
}

luaK_codevABCk :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, B : i32, C : i32, k : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_codevABCk isn't ported")
}

/*
 ** Format and emit an 'iABx' instruction.
 */
luaK_codeABx :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, Bc : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_codeABx isn't ported")
}

/*
 ** Format and emit an 'iAsBx' instruction.
 */
codeAsBx :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, Bc : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's codeAsBx isn't ported")
}

/*
 ** Format and emit an 'isJ' instruction.
 */
codesJ :: fn(fs : ptr[mut FuncState], o : OpCode, sj : i32, k : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's codesJ isn't ported")
}

/*
 ** Emit an "extra argument" instruction (format 'iAx')
 */
codeextraarg :: fn(fs : ptr[mut FuncState], A : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's codeextraarg isn't ported")
}

/*
 ** Emit a "load constant" instruction, using either 'OP_LOADK'
 ** (if constant index 'k' fits in 18 bits) or an 'OP_LOADKX'
 ** instruction with "extra argument".
 */
luaK_codek :: fn(fs : ptr[mut FuncState], reg : i32, k : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_codek isn't ported")
}

/*
 ** Check register-stack level, keeping track of its maximum size
 ** in field 'maxstacksize'
 */
luaK_checkstack :: fn(fs : ptr[mut FuncState], n : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_checkstack isn't ported")
}

/*
 ** Reserve 'n' registers in register stack
 */
luaK_reserveregs :: fn(fs : ptr[mut FuncState], n : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_reserveregs isn't ported")
}

/*
 ** Free register 'reg', if it is neither a constant index nor
 ** a local variable.
 * )
 */
freereg :: fn(fs : ptr[mut FuncState], reg : i32) {
    not_ported("lcode.c's freereg isn't ported")
}

/*
 ** Free two registers in proper order
 */
freeregs :: fn(fs : ptr[mut FuncState], r1 : i32, r2 : i32) {
    not_ported("lcode.c's freeregs isn't ported")
}

/*
 ** Free register used by expression 'e' (if any)
 */
freeexp :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) {
    not_ported("lcode.c's freeexp isn't ported")
}

/*
 ** Free registers used by expressions 'e1' and 'e2' (if any) in proper
 ** order.
 */
freeexps :: fn(fs : ptr[mut FuncState], e1 : ptr[mut expdesc], e2 : ptr[mut expdesc]) {
    not_ported("lcode.c's freeexps isn't ported")
}

/*
 ** Add constant 'v' to prototype's list of constants (field 'k').
 */
addk :: fn(fs : ptr[mut FuncState], f : ptr[mut Proto], v : ptr[mut TValue]) -> Result[i32, Thrown] {
    not_ported("lcode.c's addk isn't ported")
}

/*
 ** Use scanner's table to cache position of constants in constant list
 ** and try to reuse constants. Because some values should not be used
 ** as keys (nil cannot be a key, integer keys can collapse with float
 ** keys), the caller must provide a useful 'key' for indexing the cache.
 */
k2proto :: fn(fs : ptr[mut FuncState], key : ptr[mut TValue], v : ptr[mut TValue]) -> Result[i32, Thrown] {
    not_ported("lcode.c's k2proto isn't ported")
}

/*
 ** Add a string to list of constants and return its index.
 */
stringK :: fn(fs : ptr[mut FuncState], s : ptr[mut TString]) -> Result[i32, Thrown] {
    not_ported("lcode.c's stringK isn't ported")
}

/*
 ** Add an integer to list of constants and return its index.
 */
luaK_intK :: fn(fs : ptr[mut FuncState], n : lua_Integer) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_intK isn't ported")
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
luaK_numberK :: fn(fs : ptr[mut FuncState], r : lua_Number) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_numberK isn't ported")
}

/*
 ** Add a false to list of constants and return its index.
 */
boolF :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    not_ported("lcode.c's boolF isn't ported")
}

/*
 ** Add a true to list of constants and return its index.
 */
boolT :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    not_ported("lcode.c's boolT isn't ported")
}

/*
 ** Add nil to list of constants and return its index.
 */
nilK :: fn(fs : ptr[mut FuncState]) -> Result[i32, Thrown] {
    not_ported("lcode.c's nilK isn't ported")
}

/*
 ** Check whether 'i' can be stored in an 'sC' operand. Equivalent to
 ** (0 <= int2sC(i) && int2sC(i) <= MAXARG_C) but without risk of
 ** overflows in the hidden addition inside 'int2sC'.
 */
fitsC :: fn(i : lua_Integer) -> i32 {
    not_ported("lcode.c's fitsC isn't ported")
}

/*
 ** Check whether 'i' can be stored in an 'sBx' operand.
 */
fitsBx :: fn(i : lua_Integer) -> i32 {
    not_ported("lcode.c's fitsBx isn't ported")
}

luaK_int :: fn(fs : ptr[mut FuncState], reg : i32, i : lua_Integer) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_int isn't ported")
}

luaK_float :: fn(fs : ptr[mut FuncState], reg : i32, f : lua_Number) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_float isn't ported")
}

/*
 ** Get the value of 'var' in a register and generate an opcode to check
 ** whether that register is nil. 'k' is the index of the variable name
 ** in the list of constants. If its value cannot be encoded in Bx, a 0
 ** will use '?' for the name.
 */
luaK_codecheckglobal :: fn(
    fs : ptr[mut FuncState],
    var : ptr[mut expdesc],
    k : i32,
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_codecheckglobal isn't ported")
}

/*
 ** Convert a constant in 'v' into an expression description 'e'
 */
const2exp :: fn(v : ptr[mut TValue], e : ptr[mut expdesc]) {
    not_ported("lcode.c's const2exp isn't ported")
}

/*
 ** Fix an expression to return the number of results 'nresults'.
 ** 'e' must be a multi-ret expression (function call or vararg).
 */
luaK_setreturns :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], nresults : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_setreturns isn't ported")
}

/*
 ** Convert a VKSTR to a VK
 */
str2K :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    not_ported("lcode.c's str2K isn't ported")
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
luaK_setoneret :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) {
    not_ported("lcode.c's luaK_setoneret isn't ported")
}

/*
 ** Change a vararg parameter into a regular local variable
 */
luaK_vapar2local :: fn(fs : ptr[mut FuncState], var : ptr[mut expdesc]) {
    not_ported("lcode.c's luaK_vapar2local isn't ported")
}

/*
 ** Ensure that expression 'e' is not a variable (nor a <const>).
 ** (Expression still may have jump lists.)
 */
luaK_dischargevars :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_dischargevars isn't ported")
}

/*
 ** Ensure expression value is in register 'reg', making 'e' a
 ** non-relocatable expression.
 ** (Expression still may have jump lists.)
 */
discharge2reg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], reg : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's discharge2reg isn't ported")
}

/*
 ** Ensure expression value is in a register, making 'e' a
 ** non-relocatable expression.
 ** (Expression still may have jump lists.)
 */
discharge2anyreg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's discharge2anyreg isn't ported")
}

code_loadbool :: fn(fs : ptr[mut FuncState], A : i32, op : OpCode) -> Result[i32, Thrown] {
    not_ported("lcode.c's code_loadbool isn't ported")
}

/*
 ** check whether list has any jump that do not produce a value
 ** or produce an inverted value
 */
need_value :: fn(fs : ptr[mut FuncState], list : i32) -> i32 {
    not_ported("lcode.c's need_value isn't ported")
}

/*
 ** Ensures final expression result (which includes results from its
 ** jump lists) is in register 'reg'.
 ** If expression has jumps, need to patch these jumps either to
 ** its final position or to "load" instructions (for those tests
 ** that do not produce values).
 */
exp2reg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], reg : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's exp2reg isn't ported")
}

/*
 ** Ensures final expression result is in next available register.
 */
luaK_exp2nextreg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_exp2nextreg isn't ported")
}

/*
 ** Ensures final expression result is in some (any) register
 ** and return that register.
 */
luaK_exp2anyreg :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_exp2anyreg isn't ported")
}

/*
 ** Ensures final expression result is either in a register,
 ** in an upvalue, or it is the vararg parameter.
 */
luaK_exp2anyregup :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_exp2anyregup isn't ported")
}

/*
 ** Ensures final expression result is either in a register
 ** or it is a constant.
 */
luaK_exp2val :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_exp2val isn't ported")
}

/*
 ** Try to make 'e' a K expression with an index in the range of R/K
 ** indices. Return true iff succeeded.
 */
luaK_exp2K :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    not_ported("lcode.c's luaK_exp2K isn't ported")
}

/*
 ** Ensures final expression result is in a valid R/K index
 ** (that is, it is either in a register or in 'k' with an index
 ** in the range of R/K indices).
 ** Returns 1 iff expression is K.
 */
exp2RK :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[i32, Thrown] {
    not_ported("lcode.c's exp2RK isn't ported")
}

codeABRK :: fn(fs : ptr[mut FuncState], o : OpCode, A : i32, B : i32, ec : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's codeABRK isn't ported")
}

/*
 ** Generate code to store result of expression 'ex' into variable 'var'.
 */
luaK_storevar :: fn(fs : ptr[mut FuncState], var : ptr[mut expdesc], ex : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_storevar isn't ported")
}

/*
 ** Negate condition 'e' (where 'e' is a comparison).
 */
negatecondition :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) {
    not_ported("lcode.c's negatecondition isn't ported")
}

/*
 ** Emit instruction to jump if 'e' is 'cond' (that is, if 'cond'
 ** is true, code will jump if 'e' is true.) Return jump position.
 ** Optimize when 'e' is 'not' something, inverting the condition
 ** and removing the 'not'.
 */
jumponcond :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], cond : i32) -> Result[i32, Thrown] {
    not_ported("lcode.c's jumponcond isn't ported")
}

/*
 ** Emit code to go through if 'e' is true, jump otherwise.
 */
luaK_goiftrue :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_goiftrue isn't ported")
}

/*
 ** Emit code to go through if 'e' is false, jump otherwise.
 */
luaK_goiffalse :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_goiffalse isn't ported")
}

/*
 ** Code 'not e', doing constant folding.
 */
codenot :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's codenot isn't ported")
}

/*
 ** Check whether expression 'e' is a short literal string
 */
isKstr :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc]) -> i32 {
    not_ported("lcode.c's isKstr isn't ported")
}

/*
 ** Check whether expression 'e' is a literal integer.
 */
isKint :: fn(e : ptr[mut expdesc]) -> i32 {
    not_ported("lcode.c's isKint isn't ported")
}

/*
 ** Check whether expression 'e' is a literal integer in
 ** proper range to fit in register C
 */
isCint :: fn(e : ptr[mut expdesc]) -> i32 {
    not_ported("lcode.c's isCint isn't ported")
}

/*
 ** Check whether expression 'e' is a literal integer in
 ** proper range to fit in register sC
 */
isSCint :: fn(e : ptr[mut expdesc]) -> i32 {
    not_ported("lcode.c's isSCint isn't ported")
}

/*
 ** Check whether expression 'e' is a literal integer or float in
 ** proper range to fit in a register (sB or sC).
 */
isSCnumber :: fn(e : ptr[mut expdesc], pi : ptr[mut i32], isfloat : ptr[mut i32]) -> i32 {
    not_ported("lcode.c's isSCnumber isn't ported")
}

/*
 ** Emit SELF instruction or equivalent: the code will convert
 ** expression 'e' into 'e.key(e,'.
 */
luaK_self :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], key : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_self isn't ported")
}

/* auxiliary function to define indexing expressions */
fillidxk :: fn(t : ptr[mut expdesc], idx : i32, k : expkind) {
    not_ported("lcode.c's fillidxk isn't ported")
}

/*
 ** Create expression 't[k]'. 't' must have its final result already in a
 ** register or upvalue. Upvalues can only be indexed by literal strings.
 ** Keys can be literal strings in the constant table or arbitrary
 ** values in registers.
 */
luaK_indexed :: fn(fs : ptr[mut FuncState], t : ptr[mut expdesc], k : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_indexed isn't ported")
}

/*
 ** Return false if folding can raise an error.
 ** Bitwise operations need operands convertible to integers; division
 ** operations cannot have 0 as divisor.
 */
validop :: fn(op : i32, v1 : ptr[mut TValue], v2 : ptr[mut TValue]) -> i32 {
    not_ported("lcode.c's validop isn't ported")
}

/*
 ** Try to "constant-fold" an operation; return 1 iff successful.
 ** (In this case, 'e1' has the final result.)
 */
constfolding :: fn(fs : ptr[mut FuncState], op : i32, e1 : ptr[mut expdesc], e2 : ptr[expdesc]) -> Result[i32, Thrown] {
    not_ported("lcode.c's constfolding isn't ported")
}

/*
 ** Convert a BinOpr to an OpCode  (ORDER OPR - ORDER OP)
 */
binopr2op :: fn(opr : BinOpr, baser : BinOpr, base : OpCode) -> OpCode {
    not_ported("lcode.c's binopr2op isn't ported")
}

/*
 ** Convert a UnOpr to an OpCode  (ORDER OPR - ORDER OP)
 */
unopr2op :: fn(opr : UnOpr) -> OpCode {
    not_ported("lcode.c's unopr2op isn't ported")
}

/*
 ** Convert a BinOpr to a tag method  (ORDER OPR - ORDER TM)
 */
binopr2TM :: fn(opr : BinOpr) -> TMS {
    not_ported("lcode.c's binopr2TM isn't ported")
}

/*
 ** Emit code for unary expressions that "produce values"
 ** (everything but 'not').
 ** Expression to produce final result will be encoded in 'e'.
 */
codeunexpval :: fn(fs : ptr[mut FuncState], op : OpCode, e : ptr[mut expdesc], line : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's codeunexpval isn't ported")
}

/*
 ** Emit code for binary expressions that "produce values"
 ** (everything but logical operators 'and'/'or' and comparison
 ** operators).
 ** Expression to produce final result will be encoded in 'e1'.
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
    not_ported("lcode.c's finishbinexpval isn't ported")
}

/*
 ** Emit code for binary expressions that "produce values" over
 ** two registers.
 */
codebinexpval :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's codebinexpval isn't ported")
}

/*
 ** Code binary operators with immediate operands.
 */
codebini :: fn(
    fs : ptr[mut FuncState],
    op : OpCode,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32,
    event : TMS
) -> Result[void, Thrown] {
    not_ported("lcode.c's codebini isn't ported")
}

/*
 ** Code binary operators with K operand.
 */
codebinK :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's codebinK isn't ported")
}

/*
 * Try to code a binary operator negating its second operand.
 ** For the metamethod, 2nd operand must keep its original value.
 */
finishbinexpneg :: fn(
    fs : ptr[mut FuncState],
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    op : OpCode,
    line : i32,
    event : TMS
) -> Result[i32, Thrown] {
    not_ported("lcode.c's finishbinexpneg isn't ported")
}

swapexps :: fn(e1 : ptr[mut expdesc], e2 : ptr[mut expdesc]) {
    not_ported("lcode.c's swapexps isn't ported")
}

/*
 ** Code binary operators with no constant operand.
 */
codebinNoK :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's codebinNoK isn't ported")
}

/*
 ** Code arithmetic operators ('+', '-', ...). If second operand is a
 ** constant in the proper range, use variant opcodes with K operands.
 */
codearith :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    flip : i32,
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's codearith isn't ported")
}

/*
 ** Code commutative operators ('+', '*'). If first operand is a
 ** numeric constant, change order of operands to try to use an
 ** immediate or K operator.
 */
codecommutative :: fn(
    fs : ptr[mut FuncState],
    op : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's codecommutative isn't ported")
}

/*
 ** Code bitwise operations; they are all commutative, so the function
 ** tries to put an integer constant as the 2nd operand (a K operand).
 */
codebitwise :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's codebitwise isn't ported")
}

/*
 ** Emit code for order comparisons. When using an immediate operand,
 ** 'isfloat' tells whether the original value was a float.
 */
codeorder :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc]
) -> Result[void, Thrown] {
    not_ported("lcode.c's codeorder isn't ported")
}

/*
 ** Emit code for equality comparisons ('==', '~=').
 ** 'e1' was already put as RK by 'luaK_infix'.
 */
codeeq :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc]
) -> Result[void, Thrown] {
    not_ported("lcode.c's codeeq isn't ported")
}

/*
 ** Apply prefix operation 'op' to expression 'e'.
 */
luaK_prefix :: fn(fs : ptr[mut FuncState], opr : UnOpr, e : ptr[mut expdesc], line : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_prefix isn't ported")
}

/*
 ** Process 1st operand 'v' of binary operation 'op' before reading
 ** 2nd operand.
 */
luaK_infix :: fn(fs : ptr[mut FuncState], op : BinOpr, v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_infix isn't ported")
}

/*
 ** Create code for '(e1 .. e2)'.
 ** For '(e1 .. e2.1 .. e2.2)' (which is '(e1 .. (e2.1 .. e2.2))',
 ** because concatenation is right associative), merge both CONCATs.
 */
codeconcat :: fn(
    fs : ptr[mut FuncState],
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's codeconcat isn't ported")
}

/*
 ** Finalize code for binary operation, after reading 2nd operand.
 */
luaK_posfix :: fn(
    fs : ptr[mut FuncState],
    opr : BinOpr,
    e1 : ptr[mut expdesc],
    e2 : ptr[mut expdesc],
    line : i32
) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_posfix isn't ported")
}

/*
 ** Change line information associated with current position, by removing
 ** previous info and adding it again with new line.
 */
luaK_fixline :: fn(fs : ptr[mut FuncState], line : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_fixline isn't ported")
}

luaK_settablesize :: fn(fs : ptr[mut FuncState], pc : i32, ra : i32, asize : i32, hsize : i32) {
    not_ported("lcode.c's luaK_settablesize isn't ported")
}

/*
 ** Emit a SETLIST instruction.
 ** 'base' is register that keeps table;
 ** 'nelems' is #table plus those to be stored now;
 ** 'tostore' is number of values (in registers 'base + 1',...) to add to
 ** table (or LUA_MULTRET to add up to stack top).
 */
luaK_setlist :: fn(fs : ptr[mut FuncState], base : i32, nelems : i32, tostore : i32) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_setlist isn't ported")
}

/*
 ** return the final target of a jump (skipping jumps to jumps)
 */
finaltarget :: fn(code : ptr[mut Instruction], i : i32) -> i32 {
    not_ported("lcode.c's finaltarget isn't ported")
}

/*
 ** Do a final pass over the code of a function, doing small peephole
 ** optimizations and adjustments.
 */
luaK_finish :: fn(fs : ptr[mut FuncState]) -> Result[void, Thrown] {
    not_ported("lcode.c's luaK_finish isn't ported")
}
