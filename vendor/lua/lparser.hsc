package lua

/*
 * lparser.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua Parser
 */

/** Whether all of lparser.c is ported. */
LPARSER_PORTED :: false

/*
 * Expression and variable descriptor.
 * Code generation for variables and expressions can be delayed to allow
 * optimizations; An 'expdesc' structure describes a potentially-delayed
 * variable/expression. It has a description of its "main" value plus a
 * list of conditional jumps that can also produce its value (generated
 * by short-circuit operators 'and'/'or').
 */

/** For indexed variables. */
expdesc_u_ind :: struct {
    idx    : i16, // index (R or "long" K)
    t      : lu_byte, // table (register or upvalue)
    ro     : lu_byte, // true if variable is read-only
    keystr : i32, // index in 'k' of string key, or -1 if not a string
}

/** For local variables. */
expdesc_u_var :: struct {
    ridx : lu_byte, // register holding the variable
    vidx : i16, // index in 'actvar.arr'
}

expdesc_u :: struct #union {
    ival   : lua_Integer, // for VKINT
    nval   : lua_Number, // for VKFLT
    strval : ptr[mut TString]?, // for VKSTR
    info   : i32, // for generic use
    ind    : expdesc_u_ind,
    var    : expdesc_u_var,
}

expdesc :: struct {
    k : expkind,
    u : expdesc_u,
    t : i32, // patch list of 'exit when true'
    f : i32, // patch list of 'exit when false'
}

/** Description of an active variable. */
Vardesc_vd :: struct {
    value_ : Value, // constant value (if it is a compile-time constant): TValuefields
    tt_    : lu_byte,
    kind   : lu_byte,
    ridx   : lu_byte, // register holding the variable
    pidx   : i16, // index of the variable in the Proto's 'locvars' array
    name   : ptr[mut TString]?, // variable name
}

Vardesc :: struct #union {
    vd : Vardesc_vd,
    k : TValue, // constant value (if any)
}

/** Description of pending goto statements and label statements. */
Labeldesc :: struct {
    name    : ptr[mut TString]?, // label identifier
    pc      : i32, // position in code
    line    : i32, // line where it appeared
    nactvar : i16, // number of active variables in that position
    close   : lu_byte, // true for goto that escapes upvalues
}

/** List of labels or gotos. */
Labellist :: struct {
    // Upstream: Labeldesc *arr; a view here, size elements, which luaM_growvector grows (README, Types)
    arr : mut Labeldesc[], // array
    n : i32, // number of entries in use
    size : i32, // array size
}

/** List of all active local variables. */
Dyndata_actvar :: struct {
    // Upstream: Vardesc *arr; a view here, size elements
    arr : mut Vardesc[],
    n : i32,
    size : i32,
}

/** Dynamic structures used by the parser. */
Dyndata :: struct {
    actvar : Dyndata_actvar,
    gt : Labellist, // list of pending gotos
    label : Labellist, // list of active labels
    /*
     * Upstream: an addition. FuncStates and BlockCnts live on the C stack upstream, each linked from the one before
     * it, which no stack value may be here (README, Parser Frames): they're on the heap, taken from these lists of
     * ones given back (newfuncstate, newblockcnt) and given back by a defer where upstream's go out of scope. f_parser
     * frees the lists, with the arrays above.
     */
    freefs : ptr[mut FuncState]?,
    freebl : ptr[mut BlockCnt]?,
}

/** A LexState known to be on the heap, as every one is (luaY_parser): what a FuncState keeps of it (lexstate_of). */
LexStateHandle :: distinct alias ptr[mut LexState] #unrestricted

/** State needed to generate code for a given function. */
FuncState :: struct {
    f : ptr[mut Proto]?, // current function header
    prev : ptr[mut FuncState]?, // enclosing function
    // Upstream: struct LexState *ls; a handle here, read with fsls (README, Parser Frames)
    ls           : LexStateHandle?, // lexical state
    bl           : ptr[mut BlockCnt]?, // chain of current blocks
    kcache       : ptr[mut Table]?, // cache for reusing constants
    pc           : i32, // next position to code (equivalent to 'ncode')
    lasttarget   : i32, // 'label' of last 'jump label'
    previousline : i32, // last line that was saved in 'lineinfo'
    nk           : i32, // number of elements in 'k'
    np           : i32, // number of elements in 'p'
    nabslineinfo : i32, // number of elements in 'abslineinfo'
    firstlocal   : i32, // index of first local var (in Dyndata array)
    firstlabel   : i32, // index of first label (in 'dyd->label->arr')
    ndebugvars   : i16, // number of elements in 'f->locvars'
    nactvar      : i16, // number of active variable declarations
    nups         : lu_byte, // number of upvalues
    freereg      : lu_byte, // first free register
    iwthabs      : lu_byte, // instructions issued since last absolute line info
    needclose    : lu_byte, // function needs to close upvalues when returning
}

/** Nodes for block list (list of active blocks). */
BlockCnt :: struct {
    previous   : ptr[mut BlockCnt]?, // chain
    firstlabel : i32, // index of first label in this block
    firstgoto  : i32, // index of first pending goto in this block
    nactvar    : i16, // # active locals outside the block
    upval      : lu_byte, // true if some variable in the block is an upvalue
    isloop     : lu_byte, // 1 if 'block' is a loop; 2 if it has pending breaks
    insidetbc  : lu_byte, // true if inside the scope of a to-be-closed var.
}

/**
 * Upstream: on the stack as upstream's, #scoped since t points at the caller's expdesc: set where it's made, never
 * stored through a pointer (README, Parser Frames).
 */
ConsControl :: struct #scoped {
    v          : expdesc, // last list item read
    t          : ptr[mut expdesc], // table descriptor
    nh         : i32, // total number of 'record' elements
    na         : i32, // number of array elements already stored
    tostore    : i32, // number of array elements pending to be stored
    maxtostore : i32, // maximum number of pending elements
}

/**
 * Structure to chain all variables in the left-hand side of an
 * assignment
 *
 * Upstream: on the stack as upstream's, #scoped since prev points at the caller's: set where it's made.
 */
LHS_assign :: struct #scoped {
    prev : ptr[mut LHS_assign]?,
    v : expdesc, // variable (global, local, upvalue, or indexed)
}

/** kinds of variables/expressions */
expkind :: enum #backed_by(u8) {
    VVOID,
    VNIL,
    VTRUE,
    VFALSE,
    VK,
    VKFLT,
    VKINT,
    VKSTR,
    VNONRELOC,
    VLOCAL,
    VVARGVAR,
    VGLOBAL,
    VUPVAL,
    VCONST,
    VINDEXED,
    VVARGIND,
    VINDEXUP,
    VINDEXI,
    VINDEXSTR,
    VJMP,
    VRELOC,
    VCALL,
    VVARARG,
}

/*
 * Parser frames (README, Parser Frames). Upstream keeps each FuncState and BlockCnt on the C stack, linked from the
 * one before it (ls->fs, fs->bl), which no value on the stack may be here: they're on the heap, taken from the lists
 * in Dyndata and given back where upstream's would go out of scope, by a defer, so a raise gives them back too.
 */

/**
 * A FuncState for a function about to be opened (open_func), zeroed as a new one, from those given back or newly
 * allocated; raises LUA_ERRMEM when there's no memory.
 *
 * @param ls The parse's LexState, whose dyd keeps the ones given back.
 * @return The FuncState, on the heap: give it back with releasefuncstate where upstream's local would go out of scope.
 */
newfuncstate :: fn(ls : ptr[mut LexState]) -> Result[ptr[mut FuncState], Thrown] {
    dyd := bit_cast[ptr[mut Dyndata]](ls.dyd)
    if dyd.freefs is_some {
        given := bit_cast[ptr[mut FuncState]](dyd.freefs)
        dyd.freefs = given.prev
        given^ = FuncState.{}
        return .Ok(given)
    }
    return luaM_new(bit_cast[ptr[mut lua_State]](ls.L), FuncState)
}

/**
 * Gives fs back for a later newfuncstate; f_parser frees it with the rest. fs must be closed (close_func) or the
 * parse ending in a raise, as upstream's goes out of scope either way.
 */
releasefuncstate :: fn(ls : ptr[mut LexState], fs #escaping : ptr[mut FuncState]) {
    dyd := bit_cast[ptr[mut Dyndata]](ls.dyd)
    fs.prev = dyd.freefs
    dyd.freefs = fs
}

/**
 * A BlockCnt for a block about to be entered (enterblock), zeroed as a new one; raises LUA_ERRMEM when there's no
 * memory.
 *
 * @return The BlockCnt, on the heap: give it back with releaseblockcnt where upstream's local would go out of scope.
 */
newblockcnt :: fn(ls : ptr[mut LexState]) -> Result[ptr[mut BlockCnt], Thrown] {
    dyd := bit_cast[ptr[mut Dyndata]](ls.dyd)
    if dyd.freebl is_some {
        given := bit_cast[ptr[mut BlockCnt]](dyd.freebl)
        dyd.freebl = given.previous
        given^ = BlockCnt.{}
        return .Ok(given)
    }
    return luaM_new(bit_cast[ptr[mut lua_State]](ls.L), BlockCnt)
}

/** Gives bl back for a later newblockcnt, once it's left (leaveblock) or the parse ends in a raise. */
releaseblockcnt :: fn(ls : ptr[mut LexState], bl #escaping : ptr[mut BlockCnt]) {
    dyd := bit_cast[ptr[mut Dyndata]](ls.dyd)
    bl.previous = dyd.freebl
    dyd.freebl = bl
}

/** Frees the FuncStates and BlockCnts dyd keeps, as f_parser frees its arrays. */
luaY_freeframes :: fn(L : ptr[mut lua_State], dyd : ptr[mut Dyndata]) {
    loop {
        fs := dyd.freefs or_break
        dyd.freefs = fs.prev
        luaM_free(L, fs)
    }
    loop {
        bl := dyd.freebl or_break
        dyd.freebl = bl.previous
        luaM_free(L, bl)
    }
}

/** ls as a FuncState keeps it: every LexState is on the heap (luaY_parser). */
lexstate_handle :: fn(ls : ptr[mut LexState]) -> LexStateHandle {
    return cast[LexStateHandle](ls)
}

/** The LexState fs belongs to (upstream's fs->ls), which open_func set. */
fsls :: fn(fs : ptr[FuncState]) -> ptr[mut LexState] {
    return cast[ptr[mut LexState]](bit_cast[LexStateHandle](fs.ls))
}

// lparser.h's constants
VDKREG     :: 0
RDKCONST   :: 1
RDKVAVAR   :: 2
RDKTOCLOSE :: 3
RDKCTC     :: 4
GDKREG     :: 5
GDKCONST   :: 6

/*
 * lparser.h's macros, to port as functions or constants (README, Names):
 *
 * #define vkisvar(k) (VLOCAL <= (k) && (k) <= VINDEXSTR)
 * #define vkisindexed(k) (VINDEXED <= (k) && (k) <= VINDEXSTR)
 * #define varinreg(v) ((v)->vd.kind <= RDKTOCLOSE)
 * #define varglobal(v) ((v)->vd.kind >= GDKREG)
 */

/*
 * Upstream's priority, to port as a constant (README, Writing the Code):
 *
 * } priority[] = {  / * ORDER OPR * /
 *    {10, 10}, {10, 10},           / * '+' '-' * /
 *    {11, 11}, {11, 11},           / * '*' '%' * /
 *    {14, 13},                  / * '^' (right associative) * /
 *    {11, 11}, {11, 11},           / * '/' '//' * /
 *    {6, 6}, {4, 4}, {5, 5},   / * '&' '|' '~' * /
 *    {7, 7}, {7, 7},           / * '<<' '>>' * /
 *    {9, 8},                   / * '..' (right associative) * /
 *    {3, 3}, {3, 3}, {3, 3},   / * ==, <, <= * /
 *    {3, 3}, {3, 3}, {3, 3},   / * ~=, >, >= * /
 *    {2, 2}, {1, 1}            / * and, or * /
 * };
 */

error_expected :: fn(ls : ptr[mut LexState], token : i32) -> Thrown {
    not_ported("lparser.c's error_expected isn't ported")
}

errorlimit :: fn(fs : ptr[mut FuncState], limit : i32, what : string) -> Thrown {
    not_ported("lparser.c's errorlimit isn't ported")
}

luaY_checklimit :: fn(fs : ptr[mut FuncState], v : i32, l : i32, what : string) -> Result[void, Thrown] {
    not_ported("lparser.c's luaY_checklimit isn't ported")
}

/*
 ** Test whether next token is 'c'; if so, skip it.
 */
testnext :: fn(ls : ptr[mut LexState], c : i32) -> Result[i32, Thrown] {
    not_ported("lparser.c's testnext isn't ported")
}

/*
 ** Check that next token is 'c'.
 */
check :: fn(ls : ptr[mut LexState], c : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's check isn't ported")
}

/*
 ** Check that next token is 'c' and skip it.
 */
checknext :: fn(ls : ptr[mut LexState], c : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's checknext isn't ported")
}

/*
 ** Check that next token is 'what' and skip it. In case of error,
 ** raise an error that the expected 'what' should match a 'who'
 ** in line 'where' (if that is not the current line).
 */
check_match :: fn(ls : ptr[mut LexState], what : i32, who : i32, where : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's check_match isn't ported")
}

str_checkname :: fn(ls : ptr[mut LexState]) -> Result[ptr[mut TString], Thrown] {
    not_ported("lparser.c's str_checkname isn't ported")
}

init_exp :: fn(e : ptr[mut expdesc], k : expkind, i : i32) {
    not_ported("lparser.c's init_exp isn't ported")
}

codestring :: fn(e : ptr[mut expdesc], s : ptr[mut TString]) {
    not_ported("lparser.c's codestring isn't ported")
}

codename :: fn(ls : ptr[mut LexState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's codename isn't ported")
}

/*
 ** Register a new local variable in the active 'Proto' (for debug
 ** information).
 */
registerlocalvar :: fn(
    ls : ptr[mut LexState],
    fs : ptr[mut FuncState],
    varname : ptr[mut TString]
) -> Result[i16, Thrown] {
    not_ported("lparser.c's registerlocalvar isn't ported")
}

/*
 ** Create a new variable with the given 'name' and given 'kind'.
 ** Return its index in the function.
 */
new_varkind :: fn(ls : ptr[mut LexState], name : ptr[mut TString], kind : lu_byte) -> Result[i32, Thrown] {
    not_ported("lparser.c's new_varkind isn't ported")
}

/*
 ** Create a new local variable with the given 'name' and regular kind.
 */
new_localvar :: fn(ls : ptr[mut LexState], name : ptr[mut TString]) -> Result[i32, Thrown] {
    not_ported("lparser.c's new_localvar isn't ported")
}

/*
 ** Return the "variable description" (Vardesc) of a given variable.
 ** (Unless noted otherwise, all variables are referred to by their
 ** compiler indices.)
 */
getlocalvardesc :: fn(fs : ptr[mut FuncState], vidx : i32) -> ptr[mut Vardesc] {
    not_ported("lparser.c's getlocalvardesc isn't ported")
}

/*
 ** Convert 'nvar', a compiler index level, to its corresponding
 ** register. For that, search for the highest variable below that level
 ** that is in a register and uses its register index ('ridx') plus one.
 */
reglevel :: fn(fs : ptr[mut FuncState], nvar : i32) -> lu_byte {
    not_ported("lparser.c's reglevel isn't ported")
}

/*
 ** Return the number of variables in the register stack for the given
 ** function.
 */
luaY_nvarstack :: fn(fs : ptr[mut FuncState]) -> lu_byte {
    not_ported("lparser.c's luaY_nvarstack isn't ported")
}

/*
 ** Get the debug-information entry for current variable 'vidx'.
 */
localdebuginfo :: fn(fs : ptr[mut FuncState], vidx : i32) -> ptr[mut LocVar] {
    not_ported("lparser.c's localdebuginfo isn't ported")
}

/*
 ** Create an expression representing variable 'vidx'
 */
init_var :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], vidx : i32) {
    not_ported("lparser.c's init_var isn't ported")
}

/*
 ** Raises an error if variable described by 'e' is read only; moreover,
 ** if 'e' is t[exp] where t is the vararg parameter, change it to index
 ** a real table. (Virtual vararg tables cannot be changed.)
 */
check_readonly :: fn(ls : ptr[mut LexState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's check_readonly isn't ported")
}

/*
 ** Start the scope for the last 'nvars' created variables.
 */
adjustlocalvars :: fn(ls : ptr[mut LexState], nvars : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's adjustlocalvars isn't ported")
}

/*
 ** Close the scope for all variables up to level 'tolevel'.
 ** (debug info.)
 */
removevars :: fn(fs : ptr[mut FuncState], tolevel : i32) {
    not_ported("lparser.c's removevars isn't ported")
}

/*
 ** Search the upvalues of the function 'fs' for one
 ** with the given 'name'.
 */
searchupvalue :: fn(fs : ptr[mut FuncState], name : ptr[mut TString]) -> i32 {
    not_ported("lparser.c's searchupvalue isn't ported")
}

allocupvalue :: fn(fs : ptr[mut FuncState]) -> Result[ptr[mut Upvaldesc], Thrown] {
    not_ported("lparser.c's allocupvalue isn't ported")
}

newupvalue :: fn(fs : ptr[mut FuncState], name : ptr[mut TString], v : ptr[mut expdesc]) -> Result[i32, Thrown] {
    not_ported("lparser.c's newupvalue isn't ported")
}

/*
 ** Look for an active variable with the name 'n' in the
 ** function 'fs'. If found, initialize 'var' with it and return
 ** its expression kind; otherwise return -1. While searching,
 ** var->u.info==-1 means that the preambular global declaration is
 ** active (the default while there is no other global declaration);
 ** var->u.info==-2 means there is no active collective declaration
 ** (some previous global declaration but no collective declaration);
 ** and var->u.info>=0 points to the inner-most (the first one found)
 ** collective declaration, if there is one.
 */
searchvar :: fn(fs : ptr[mut FuncState], n : ptr[mut TString], var : ptr[mut expdesc]) -> i32 {
    not_ported("lparser.c's searchvar isn't ported")
}

/*
 ** Mark block where variable at given level was defined
 ** (to emit close instructions later).
 */
markupval :: fn(fs : ptr[mut FuncState], level : i32) {
    not_ported("lparser.c's markupval isn't ported")
}

/*
 ** Mark that current block has a to-be-closed variable.
 */
marktobeclosed :: fn(fs : ptr[mut FuncState]) {
    not_ported("lparser.c's marktobeclosed isn't ported")
}

/*
 ** Find a variable with the given name 'n'. If it is an upvalue, add
 ** this upvalue into all intermediate functions. If it is a global, set
 ** 'var' as 'void' as a flag.
 */
singlevaraux :: fn(
    fs : ptr[mut FuncState],
    n : ptr[mut TString],
    var : ptr[mut expdesc],
    base : i32
) -> Result[void, Thrown] {
    not_ported("lparser.c's singlevaraux isn't ported")
}

buildglobal :: fn(ls : ptr[mut LexState], varname : ptr[mut TString], var : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's buildglobal isn't ported")
}

/*
 ** Find a variable with the given name 'n', handling global variables
 ** too.
 */
buildvar :: fn(ls : ptr[mut LexState], varname : ptr[mut TString], var : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's buildvar isn't ported")
}

singlevar :: fn(ls : ptr[mut LexState], var : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's singlevar isn't ported")
}

/*
 ** Adjust the number of results from an expression list 'e' with 'nexps'
 ** expressions to 'nvars' values.
 */
adjust_assign :: fn(ls : ptr[mut LexState], nvars : i32, nexps : i32, e : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's adjust_assign isn't ported")
}

/*
 ** Generates an error that a goto jumps into the scope of some
 ** variable declaration.
 */
jumpscopeerror :: fn(ls : ptr[mut LexState], gt : ptr[mut Labeldesc]) -> Thrown {
    not_ported("lparser.c's jumpscopeerror isn't ported")
}

/*
 ** Closes the goto at index 'g' to given 'label' and removes it
 ** from the list of pending gotos.
 ** If it jumps into the scope of some variable, raises an error.
 ** The goto needs a CLOSE if it jumps out of a block with upvalues,
 ** or out of the scope of some variable and the block has upvalues
 ** (signaled by parameter 'bup').
 */
closegoto :: fn(ls : ptr[mut LexState], g : i32, label : ptr[mut Labeldesc], bup : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's closegoto isn't ported")
}

/*
 ** Search for an active label with the given name, starting at
 ** index 'ilb' (so that it can search for all labels in current block
 ** or all labels in current function).
 */
findlabel :: fn(ls : ptr[mut LexState], name : ptr[mut TString], ilb : i32) -> ptr[mut Labeldesc] {
    not_ported("lparser.c's findlabel isn't ported")
}

/*
 ** Adds a new label/goto in the corresponding list.
 */
newlabelentry :: fn(
    ls : ptr[mut LexState],
    l : ptr[mut Labellist],
    name : ptr[mut TString],
    line : i32,
    pc : i32
) -> Result[i32, Thrown] {
    not_ported("lparser.c's newlabelentry isn't ported")
}

/*
 ** Create an entry for the goto and the code for it. As it is not known
 ** at this point whether the goto may need a CLOSE, the code has a jump
 ** followed by an CLOSE. (As the CLOSE comes after the jump, it is a
 ** dead instruction; it works as a placeholder.) When the goto is closed
 ** against a label, if it needs a CLOSE, the two instructions swap
 ** positions, so that the CLOSE comes before the jump.
 */
newgotoentry :: fn(ls : ptr[mut LexState], name : ptr[mut TString], line : i32) -> Result[i32, Thrown] {
    not_ported("lparser.c's newgotoentry isn't ported")
}

/*
 ** Create a new label with the given 'name' at the given 'line'.
 ** 'last' tells whether label is the last non-op statement in its
 ** block. Solves all pending gotos to this new label and adds
 ** a close instruction if necessary.
 ** Returns true iff it added a close instruction.
 */
createlabel :: fn(ls : ptr[mut LexState], name : ptr[mut TString], line : i32, last : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's createlabel isn't ported")
}

/*
 ** Traverse the pending gotos of the finishing block checking whether
 ** each match some label of that block. Those that do not match are
 ** "exported" to the outer block, to be solved there. In particular,
 ** its 'nactvar' is updated with the level of the inner block,
 ** as the variables of the inner block are now out of scope.
 */
solvegotos :: fn(fs : ptr[mut FuncState], bl : ptr[mut BlockCnt]) -> Result[void, Thrown] {
    not_ported("lparser.c's solvegotos isn't ported")
}

enterblock :: fn(fs : ptr[mut FuncState], bl : ptr[mut BlockCnt], isloop : lu_byte) {
    not_ported("lparser.c's enterblock isn't ported")
}

/*
 ** generates an error for an undefined 'goto'.
 */
undefgoto :: fn(ls : ptr[mut LexState], gt : ptr[mut Labeldesc]) -> Thrown {
    not_ported("lparser.c's undefgoto isn't ported")
}

leaveblock :: fn(fs : ptr[mut FuncState]) -> Result[void, Thrown] {
    not_ported("lparser.c's leaveblock isn't ported")
}

/*
 ** adds a new prototype into list of prototypes
 */
addprototype :: fn(ls : ptr[mut LexState]) -> Result[ptr[mut Proto], Thrown] {
    not_ported("lparser.c's addprototype isn't ported")
}

/*
 ** codes instruction to create new closure in parent function.
 ** The OP_CLOSURE instruction uses the last available register,
 ** so that, if it invokes the GC, the GC knows which registers
 ** are in use at that time.
 *
 */
codeclosure :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's codeclosure isn't ported")
}

open_func :: fn(ls : ptr[mut LexState], fs : ptr[mut FuncState], bl : ptr[mut BlockCnt]) -> Result[void, Thrown] {
    not_ported("lparser.c's open_func isn't ported")
}

close_func :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's close_func isn't ported")
}

/*
 ** check whether current token is in the follow set of a block.
 ** 'until' closes syntactical blocks, but do not close scope,
 ** so it is handled in separate.
 */
block_follow :: fn(ls : ptr[mut LexState], withuntil : i32) -> i32 {
    not_ported("lparser.c's block_follow isn't ported")
}

statlist :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's statlist isn't ported")
}

fieldsel :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's fieldsel isn't ported")
}

yindex :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's yindex isn't ported")
}

recfield :: fn(ls : ptr[mut LexState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    not_ported("lparser.c's recfield isn't ported")
}

closelistfield :: fn(fs : ptr[mut FuncState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    not_ported("lparser.c's closelistfield isn't ported")
}

lastlistfield :: fn(fs : ptr[mut FuncState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    not_ported("lparser.c's lastlistfield isn't ported")
}

listfield :: fn(ls : ptr[mut LexState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    not_ported("lparser.c's listfield isn't ported")
}

field :: fn(ls : ptr[mut LexState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    not_ported("lparser.c's field isn't ported")
}

/*
 ** Compute a limit for how many registers a constructor can use before
 ** emitting a 'SETLIST' instruction, based on how many registers are
 ** available.
 */
maxtostore :: fn(fs : ptr[mut FuncState]) -> i32 {
    not_ported("lparser.c's maxtostore isn't ported")
}

constructor :: fn(ls : ptr[mut LexState], t : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's constructor isn't ported")
}

setvararg :: fn(fs : ptr[mut FuncState]) -> Result[void, Thrown] {
    not_ported("lparser.c's setvararg isn't ported")
}

parlist :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's parlist isn't ported")
}

body :: fn(ls : ptr[mut LexState], e : ptr[mut expdesc], ismethod : i32, line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's body isn't ported")
}

explist :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[i32, Thrown] {
    not_ported("lparser.c's explist isn't ported")
}

funcargs :: fn(ls : ptr[mut LexState], f : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's funcargs isn't ported")
}

primaryexp :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's primaryexp isn't ported")
}

suffixedexp :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's suffixedexp isn't ported")
}

simpleexp :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's simpleexp isn't ported")
}

getunopr :: fn(op : i32) -> UnOpr {
    not_ported("lparser.c's getunopr isn't ported")
}

getbinopr :: fn(op : i32) -> BinOpr {
    not_ported("lparser.c's getbinopr isn't ported")
}

/*
 ** subexpr -> (simpleexp | unop subexpr) { binop subexpr }
 ** where 'binop' is any binary operator with a priority higher than 'limit'
 */
subexpr :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc], limit : i32) -> Result[BinOpr, Thrown] {
    not_ported("lparser.c's subexpr isn't ported")
}

expr :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's expr isn't ported")
}

block :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's block isn't ported")
}

/*
 ** check whether, in an assignment to an upvalue/local variable, the
 ** upvalue/local variable is begin used in a previous assignment to a
 ** table. If so, save original upvalue/local value in a safe place and
 ** use this safe copy in the previous assignment.
 */
check_conflict :: fn(ls : ptr[mut LexState], lh : ptr[mut LHS_assign], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's check_conflict isn't ported")
}

/* Create code to store the "top" register in 'var' */
storevartop :: fn(fs : ptr[mut FuncState], var : ptr[mut expdesc]) -> Result[void, Thrown] {
    not_ported("lparser.c's storevartop isn't ported")
}

/*
 ** Parse and compile a multiple assignment. The first "variable"
 ** (a 'suffixedexp') was already read by the caller.
 **
 ** assignment -> suffixedexp restassign
 ** restassign -> ',' suffixedexp restassign | '=' explist
 */
restassign :: fn(ls : ptr[mut LexState], lh : ptr[mut LHS_assign], nvars : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's restassign isn't ported")
}

cond :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    not_ported("lparser.c's cond isn't ported")
}

gotostat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's gotostat isn't ported")
}

/*
 ** Break statement. Semantically equivalent to "goto break".
 */
breakstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's breakstat isn't ported")
}

/*
 ** Check whether there is already a label with the given 'name' at
 ** current function.
 */
checkrepeated :: fn(ls : ptr[mut LexState], name : ptr[mut TString]) -> Result[void, Thrown] {
    not_ported("lparser.c's checkrepeated isn't ported")
}

labelstat :: fn(ls : ptr[mut LexState], name : ptr[mut TString], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's labelstat isn't ported")
}

whilestat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's whilestat isn't ported")
}

repeatstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's repeatstat isn't ported")
}

/*
 ** Read an expression and generate code to put its results in next
 ** stack slot.
 **
 */
exp1 :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's exp1 isn't ported")
}

/*
 ** Fix for instruction at position 'pc' to jump to 'dest'.
 ** (Jump addresses are relative in Lua). 'back' true means
 ** a back jump.
 */
fixforjump :: fn(fs : ptr[mut FuncState], pc : i32, dest : i32, back : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's fixforjump isn't ported")
}

/*
 ** Generate code for a 'for' loop.
 */
forbody :: fn(ls : ptr[mut LexState], base : i32, line : i32, nvars : i32, isgen : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's forbody isn't ported")
}

fornum :: fn(ls : ptr[mut LexState], varname : ptr[mut TString], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's fornum isn't ported")
}

forlist :: fn(ls : ptr[mut LexState], indexname : ptr[mut TString]) -> Result[void, Thrown] {
    not_ported("lparser.c's forlist isn't ported")
}

forstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's forstat isn't ported")
}

test_then_block :: fn(ls : ptr[mut LexState], escapelist : ptr[mut i32]) -> Result[void, Thrown] {
    not_ported("lparser.c's test_then_block isn't ported")
}

ifstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's ifstat isn't ported")
}

localfunc :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's localfunc isn't ported")
}

getvarattribute :: fn(ls : ptr[mut LexState], df : lu_byte) -> Result[lu_byte, Thrown] {
    not_ported("lparser.c's getvarattribute isn't ported")
}

checktoclose :: fn(fs : ptr[mut FuncState], level : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's checktoclose isn't ported")
}

localstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's localstat isn't ported")
}

getglobalattribute :: fn(ls : ptr[mut LexState], df : lu_byte) -> Result[lu_byte, Thrown] {
    not_ported("lparser.c's getglobalattribute isn't ported")
}

checkglobal :: fn(ls : ptr[mut LexState], varname : ptr[mut TString], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's checkglobal isn't ported")
}

/*
 ** Recursively traverse list of globals to be initalized. When
 ** going, generate table description for the global. In the end,
 ** after all indices have been generated, read list of initializing
 ** expressions. When returning, generate the assignment of the value on
 ** the stack to the corresponding table description. 'n' is the variable
 ** being handled, range [0, nvars - 1].
 */
initglobal :: fn(ls : ptr[mut LexState], nvars : i32, firstidx : i32, n : i32, line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's initglobal isn't ported")
}

globalnames :: fn(ls : ptr[mut LexState], defkind : lu_byte) -> Result[void, Thrown] {
    not_ported("lparser.c's globalnames isn't ported")
}

globalstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's globalstat isn't ported")
}

globalfunc :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's globalfunc isn't ported")
}

globalstatfunc :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's globalstatfunc isn't ported")
}

funcname :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[i32, Thrown] {
    not_ported("lparser.c's funcname isn't ported")
}

funcstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    not_ported("lparser.c's funcstat isn't ported")
}

exprstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's exprstat isn't ported")
}

retstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's retstat isn't ported")
}

statement :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("lparser.c's statement isn't ported")
}

/*
 ** compiles the main function, which is a regular vararg function with an
 ** upvalue named LUA_ENV
 */
mainfunc :: fn(ls : ptr[mut LexState], fs : ptr[mut FuncState]) -> Result[void, Thrown] {
    not_ported("lparser.c's mainfunc isn't ported")
}

luaY_parser :: fn(
    L : ptr[mut lua_State],
    z #escaping : ptr[mut ZIO],
    anchor #escaping : ptr[mut Table],
    buff #escaping : ptr[mut Mbuffer],
    dyd #escaping : ptr[mut Dyndata],
    name : string,
    firstchar : i32
) -> Result[ptr[mut LClosure], Thrown] {
    not_ported("lparser.c's luaY_parser isn't ported")
}
