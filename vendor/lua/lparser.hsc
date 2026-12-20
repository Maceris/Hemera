package lua

/*
 * lparser.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua Parser
 */

/** Whether all of lparser.c is ported. */
LPARSER_PORTED :: true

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
 *
 * Upstream: expdesc v; a pointer here, to an expdesc beside cc in constructor's frame. What's loaded from a #scoped
 * struct is local (memory.md, Deep Pointers), so an expdesc in one could never be pointed at, as lcode's functions
 * need it to be.
 */
ConsControl :: struct #scoped {
    v          : ptr[mut expdesc], // last list item read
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
 * Upstream: expdesc v; a pointer here, to an expdesc beside it in its maker's frame, as ConsControl's v.
 */
LHS_assign :: struct #scoped {
    prev : ptr[mut LHS_assign]?,
    v : ptr[mut expdesc], // variable (global, local, upvalue, or indexed)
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
VDKREG     :: 0 // regular local
RDKCONST   :: 1 // local constant
RDKVAVAR   :: 2 // vararg parameter
RDKTOCLOSE :: 3 // to-be-closed
RDKCTC     :: 4 // local compile-time constant
GDKREG     :: 5 // regular global
GDKCONST   :: 6 // global constant

/** Whether k is a variable's kind: a local, vararg parameter, global, upvalue, constant or indexed one. */
vkisvar :: fn(k : expkind) -> bool {
    return cast[u8](expkind.VLOCAL) <= cast[u8](k) && cast[u8](k) <= cast[u8](expkind.VINDEXSTR)
}

/** Whether k is an indexed variable's kind: VINDEXED to VINDEXSTR. */
vkisindexed :: fn(k : expkind) -> bool {
    return cast[u8](expkind.VINDEXED) <= cast[u8](k) && cast[u8](k) <= cast[u8](expkind.VINDEXSTR)
}

/**
 * Whether variable v lives in a register: a regular local, a local constant, the vararg parameter or a to-be-closed.
 */
varinreg :: fn(v : ptr[Vardesc]) -> bool {
    return v.vd.kind <= RDKTOCLOSE
}

/** Whether v is a global declaration (GDKREG or GDKCONST), named or collective. */
varglobal :: fn(v : ptr[Vardesc]) -> bool {
    return v.vd.kind >= GDKREG
}

/*
 * maximum number of variable declarations per function (must be
 * smaller than 250, due to the bytecode format)
 */
MAXVARS :: 200

/** Whether k is an expression with multiple results: a call or a vararg. */
hasmultret :: fn(k : expkind) -> bool {
    return k == .VCALL || k == .VVARARG
}

/*
 * because all strings are unified by the scanner, the parser
 * can use pointer equality for string equality
 */
/** Whether a and b are the same string, both null counting as the same: the scanner interns every name. */
eqstr :: fn(a : ptr[TString]?, b : ptr[TString]?) -> bool {
    return a == b
}

/**
 * &v[i]: an element of one of the parser's arrays (Dyndata's, a prototype's), at an index upstream's counts keep inside
 * it. Ends the program for one outside it.
 */
// Bounds: the parser indexes its arrays by the counts it keeps beside them (n, nups, pc), which the prover can't see
parser_elem :: fn[T](v : mut T[], i : i32) -> ptr[mut T] {
    if i < 0 || cast[usize](i) >= v.count {
        abort_state("lparser: an index outside its array")
    }
    return &v[cast[usize](i)]
}

/** The thread ls parses on (upstream's ls->L), which luaY_parser sets before anything reads it. */
lsL :: fn(ls : ptr[LexState]) -> ptr[mut lua_State] {
    return bit_cast[ptr[mut lua_State]](ls.L)
}

/** The function ls is compiling (upstream's ls->fs): set while a function is open (open_func to close_func). */
lsfs :: fn(ls : ptr[LexState]) -> ptr[mut FuncState] {
    return bit_cast[ptr[mut FuncState]](ls.fs)
}

/** ls's Dyndata (upstream's ls->dyd), which luaY_parser sets. */
lsdyd :: fn(ls : ptr[LexState]) -> ptr[mut Dyndata] {
    return bit_cast[ptr[mut Dyndata]](ls.dyd)
}

/**
 * Raises a syntax error, "<token> expected", near the current token.
 *
 * @param token The token wanted: a character or a TK_ constant.
 * @return The raise: LUA_ERRSYNTAX, or a memory error making the message.
 */
error_expected :: fn(ls : ptr[mut LexState], token : i32) -> Thrown {
    tokstr := ""
    match luaX_token2str(ls, token) {
        case Ok(s) => tokstr = s
        case Error(thrown) => return thrown
    }
    match luaO_pushfstring(lsL(ls), "%s expected", tokstr) {
        case Ok(msg) => return luaX_syntaxerror(ls, msg)
        case Error(thrown) => return thrown
    }
}

/**
 * Raises a syntax error, "too many <what> (limit is <limit>) in <function>", the function being the main one or the
 * one defined at its line.
 *
 * @return The raise: LUA_ERRSYNTAX, or a memory error making the message.
 */
errorlimit :: fn(fs : ptr[mut FuncState], limit : i32, what : string) -> Thrown {
    L := lsL(fsls(fs))
    line := fsproto(fs).linedefined
    where := "main function"
    if line != 0 {
        match luaO_pushfstring(L, "function at line %d", line) {
            case Ok(s) => where = s
            case Error(thrown) => return thrown
        }
    }
    match luaO_pushfstring(L, "too many %s (limit is %d) in %s", what, limit, where) {
        case Ok(msg) => return luaX_syntaxerror(fsls(fs), msg)
        case Error(thrown) => return thrown
    }
}

/**
 * Raises errorlimit's error when v is over the limit l.
 *
 * @param what What's counted, plural, for the message ("upvalues").
 */
luaY_checklimit :: fn(fs : ptr[mut FuncState], v : i32, l : i32, what : string) -> Result[void, Thrown] {
    if v > l {
        return .Error(errorlimit(fs, l, what))
    }
    return .Ok
}

/*
 ** Test whether next token is 'c'; if so, skip it.
 */
/** 1 when the current token is c, which is then skipped, else 0; raises what reading the next token raises. */
testnext :: fn(ls : ptr[mut LexState], c : i32) -> Result[i32, Thrown] {
    if ls.t.token == c {
        luaX_next(ls)?
        return .Ok(1)
    }
    else {
        return .Ok(0)
    }
}

/*
 ** Check that next token is 'c'.
 */
/** Raises "<c> expected" unless the current token is c, which is left current. */
check :: fn(ls : ptr[mut LexState], c : i32) -> Result[void, Thrown] {
    if ls.t.token != c {
        return .Error(error_expected(ls, c))
    }
    return .Ok
}

/*
 ** Check that next token is 'c' and skip it.
 */
/** As check, then skips c. */
checknext :: fn(ls : ptr[mut LexState], c : i32) -> Result[void, Thrown] {
    check(ls, c)?
    luaX_next(ls)?
    return .Ok
}

/** Raises msg as a syntax error unless c holds (upstream's check_condition). */
check_condition :: fn(ls : ptr[mut LexState], c : bool, msg : string) -> Result[void, Thrown] {
    if !c {
        return .Error(luaX_syntaxerror(ls, msg))
    }
    return .Ok
}

/*
 ** Check that next token is 'what' and skip it. In case of error,
 ** raise an error that the expected 'what' should match a 'who'
 ** in line 'where' (if that is not the current line).
 */
/**
 * Skips what, the token closing who opened at line where; raises "<what> expected" without it, with "(to close <who>
 * at line <where>)" when where isn't the current line.
 */
check_match :: fn(ls : ptr[mut LexState], what : i32, who : i32, where : i32) -> Result[void, Thrown] {
    if testnext(ls, what)? == 0 {
        if where == ls.linenumber {
            // all in the same line?
            return .Error(error_expected(ls, what)) // do not need a complex message
        }
        else {
            whatstr := luaX_token2str(ls, what)?
            whostr := luaX_token2str(ls, who)?
            msg := luaO_pushfstring(lsL(ls), "%s expected (to close %s at line %d)", whatstr, whostr, where)?
            return .Error(luaX_syntaxerror(ls, msg))
        }
    }
    return .Ok
}

/** The current token's name, which is skipped; raises "<name> expected" when it isn't a name. */
str_checkname :: fn(ls : ptr[mut LexState]) -> Result[ptr[mut TString], Thrown] {
    check(ls, TK_NAME)?
    ts := bit_cast[ptr[mut TString]](ls.t.seminfo.ts)
    luaX_next(ls)?
    return .Ok(ts)
}

/** Sets e to kind k with info i, and no jumps. */
init_exp :: fn(e : ptr[mut expdesc], k : expkind, i : i32) {
    e.f = NO_JUMP
    e.t = NO_JUMP
    e.k = k
    e.u.info = i
}

/** Sets e to the string constant s (VKSTR), with no jumps. */
codestring :: fn(e : ptr[mut expdesc], s #escaping : ptr[mut TString]) {
    e.f = NO_JUMP
    e.t = NO_JUMP
    e.k = .VKSTR
    e.u.strval = s
}

/** Sets e to the name that's the current token, as a string constant, and skips it; raises without a name. */
codename :: fn(ls : ptr[mut LexState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    codestring(e, str_checkname(ls)?)
    return .Ok
}

/*
 ** Register a new local variable in the active 'Proto' (for debug
 ** information).
 */
/**
 * Adds varname to fs's prototype's locvars, starting at the current pc.
 *
 * @return Its index in locvars. Raises "too many local variables" past SHRT_MAX, or a memory error.
 */
registerlocalvar :: fn(
    ls : ptr[mut LexState],
    fs : ptr[mut FuncState],
    varname #escaping : ptr[mut TString]
) -> Result[i16, Thrown] {
    f := fsproto(fs)
    oldsize := f.sizelocvars
    luaM_growvector(lsL(ls), &f.locvars, cast[i32](fs.ndebugvars), &f.sizelocvars, 0x7FFF, "local variables")? // SHRT_MAX
    loop {
        parser_elem(f.locvars, oldsize).varname = null
        oldsize += 1
    }
    while oldsize < f.sizelocvars
    locvar := parser_elem(f.locvars, cast[i32](fs.ndebugvars))
    locvar.varname = varname
    locvar.startpc = fs.pc
    luaC_objbarrier(lsL(ls), obj2gco(f), obj2gco(varname))
    idx := fs.ndebugvars
    fs.ndebugvars += 1
    return .Ok(idx)
}

/*
 ** Create a new variable with the given 'name' and given 'kind'.
 ** Return its index in the function.
 */
/**
 * Adds a variable declaration to Dyndata's actvar, not yet active (adjustlocalvars activates it).
 *
 * @param name The variable's name; null for a collective global declaration ('global *').
 * @param kind VDKREG to GDKCONST.
 * @return Its compiler index in the current function. Raises past SHRT_MAX declarations, or a memory error.
 */
// Upstream: name may be NULL; an optional here
new_varkind :: fn(ls : ptr[mut LexState], name #escaping : ptr[mut TString]?, kind : lu_byte) -> Result[i32, Thrown] {
    L := lsL(ls)
    fs := lsfs(ls)
    dyd := lsdyd(ls)
    luaM_growvector(L, &dyd.actvar.arr, dyd.actvar.n + 1, &dyd.actvar.size, 0x7FFF, "variable declarations")? // SHRT_MAX
    var := parser_elem(dyd.actvar.arr, dyd.actvar.n)
    dyd.actvar.n += 1
    var.vd.kind = kind // default
    var.vd.name = name
    return .Ok(dyd.actvar.n - 1 - fs.firstlocal)
}

/*
 ** Create a new local variable with the given 'name' and regular kind.
 */
/** new_varkind with VDKREG. */
new_localvar :: fn(ls : ptr[mut LexState], name #escaping : ptr[mut TString]) -> Result[i32, Thrown] {
    return new_varkind(ls, name, VDKREG)
}

/** new_localvar with a name given as text, interned (upstream's new_localvarliteral). */
new_localvarliteral :: fn(ls : ptr[mut LexState], v : string) -> Result[i32, Thrown] {
    return new_localvar(ls, luaX_newstring(ls, v, v.count)?)
}

/*
 ** Return the "variable description" (Vardesc) of a given variable.
 ** (Unless noted otherwise, all variables are referred to by their
 ** compiler indices.)
 */
/** The Vardesc of fs's variable vidx (a compiler index, from 0), in Dyndata's actvar. */
getlocalvardesc :: fn(fs : ptr[mut FuncState], vidx : i32) -> ptr[mut Vardesc] {
    return parser_elem(lsdyd(fsls(fs)).actvar.arr, fs.firstlocal + vidx)
}

/*
 ** Convert 'nvar', a compiler index level, to its corresponding
 ** register. For that, search for the highest variable below that level
 ** that is in a register and uses its register index ('ridx') plus one.
 */
/** The register level of compiler level nvar: one past the register of the highest variable below it in one, or 0. */
reglevel :: fn(fs : ptr[mut FuncState], nvar : i32) -> lu_byte {
    n := nvar
    loop {
        n -= 1
        vd := getlocalvardesc(fs, n) // get previous variable
        if varinreg(vd) {
            // is in a register?
            return cast[lu_byte](cast[i32](vd.vd.ridx) + 1)
        }
    }
    while n > 0
    return 0 // no variables in registers
}

/*
 ** Return the number of variables in the register stack for the given
 ** function.
 */
/** The number of registers fs's active variables take: the first free register past them. */
luaY_nvarstack :: fn(fs : ptr[mut FuncState]) -> lu_byte {
    return reglevel(fs, cast[i32](fs.nactvar))
}

/*
 ** Get the debug-information entry for current variable 'vidx'.
 */
/** The LocVar of fs's variable vidx; null for one with no debug information, a constant or global. */
// Upstream: returns NULL for no entry; an optional here
localdebuginfo :: fn(fs : ptr[mut FuncState], vidx : i32) -> ptr[mut LocVar]? {
    vd := getlocalvardesc(fs, vidx)
    if !varinreg(vd) {
        return null // no debug info. for constants
    }
    else {
        idx := cast[i32](vd.vd.pidx)
        lua_assert(idx < cast[i32](fs.ndebugvars))
        return parser_elem(fsproto(fs).locvars, idx)
    }
}

/*
 ** Create an expression representing variable 'vidx'
 */
/** Sets e to fs's local variable vidx (VLOCAL), in its register. */
init_var :: fn(fs : ptr[mut FuncState], e : ptr[mut expdesc], vidx : i32) {
    e.f = NO_JUMP
    e.t = NO_JUMP
    e.k = .VLOCAL
    e.u.var.vidx = cast[i16](vidx)
    e.u.var.ridx = getlocalvardesc(fs, vidx).vd.ridx
}

/*
 ** Raises an error if variable described by 'e' is read only; moreover,
 ** if 'e' is t[exp] where t is the vararg parameter, change it to index
 ** a real table. (Virtual vararg tables cannot be changed.)
 */
/**
 * Raises "attempt to assign to const variable '<name>'" when e, a variable, is read-only: a <const>, <close> or
 * compile-time constant local or upvalue, the vararg parameter, or a global declared <const>. An index of the vararg
 * parameter becomes VINDEXED, its function needing a real vararg table.
 */
check_readonly :: fn(ls : ptr[mut LexState], e : ptr[mut expdesc]) -> Result[void, Thrown] {
    fs := lsfs(ls)
    varname : ptr[mut TString]? = null // to be set if variable is const
    switch e.k {
        case .VCONST: varname = parser_elem(lsdyd(ls).actvar.arr, e.u.info).vd.name
        case .VLOCAL, .VVARGVAR:
            vardesc := getlocalvardesc(fs, cast[i32](e.u.var.vidx))
            if vardesc.vd.kind != VDKREG {
                // not a regular variable?
                varname = vardesc.vd.name
            }
        case .VUPVAL:
            up := parser_elem(fsproto(fs).upvalues, e.u.info)
            if up.kind != VDKREG {
                varname = up.name
            }
        case .VVARGIND:
            needvatab(fsproto(fs)) // function will need a vararg table
            e.k = .VINDEXED
        #fall_through
        case .VINDEXUP, .VINDEXSTR, .VINDEXED:
            // global variable
            if e.u.ind.ro != 0 {
                // read-only?
                varname = tsvalue(parser_elem(fsproto(fs).k, e.u.ind.keystr))
            }
        case _:
            lua_assert(e.k == .VINDEXI) // this one doesn't need any check
            return .Ok // integer index cannot be read-only
    }
    if varname is_some {
        return .Error(
            luaK_semerror(
                ls,
                "attempt to assign to const variable '%s'",
                getstring(bit_cast[ptr[mut TString]](varname))
            )
        )
    }
    return .Ok
}

/*
 ** Start the scope for the last 'nvars' created variables.
 */
/** Activates the last nvars declared variables, each in the next register, with debug information from here. */
adjustlocalvars :: fn(ls : ptr[mut LexState], nvars : i32) -> Result[void, Thrown] {
    fs := lsfs(ls)
    level := cast[i32](luaY_nvarstack(fs)) // Upstream: reglevel, the name of the function here
    for i in 0..<nvars {
        vidx := cast[i32](fs.nactvar)
        fs.nactvar += 1
        var := getlocalvardesc(fs, vidx)
        var.vd.ridx = cast[lu_byte](level)
        level += 1
        var.vd.pidx = registerlocalvar(ls, fs, bit_cast[ptr[mut TString]](var.vd.name))?
        luaY_checklimit(fs, level, MAXVARS, "local variables")?
    }
    return .Ok
}

/*
 ** Close the scope for all variables up to level 'tolevel'.
 ** (debug info.)
 */
/** Ends the scope of fs's variables from compiler level tolevel up, at the current pc. */
removevars :: fn(fs : ptr[mut FuncState], tolevel : i32) {
    lsdyd(fsls(fs)).actvar.n -= cast[i32](fs.nactvar) - tolevel
    loop {
        fs.nactvar -= 1
        var := localdebuginfo(fs, cast[i32](fs.nactvar))
        if var is_some {
            // does it have debug information?
            bit_cast[ptr[mut LocVar]](var).endpc = fs.pc
        }
    }
    while cast[i32](fs.nactvar) > tolevel
}

/*
 ** Search the upvalues of the function 'fs' for one
 ** with the given 'name'.
 */
/** The index of fs's upvalue named name, or -1. */
searchupvalue :: fn(fs : ptr[mut FuncState], name : ptr[mut TString]) -> i32 {
    up := fsproto(fs).upvalues
    for i in 0..<cast[i32](fs.nups) {
        if eqstr(parser_elem(up, i).name, name) {
            return i
        }
    }
    return -1 // not found
}

/**
 * A new upvalue for fs, its name unset.
 *
 * @return The upvalue, in fs's prototype's upvalues (valid till they grow). Raises "too many upvalues" past
 *     MAXUPVAL, or a memory error.
 */
allocupvalue :: fn(fs : ptr[mut FuncState]) -> Result[ptr[mut Upvaldesc], Thrown] {
    f := fsproto(fs)
    oldsize := f.sizeupvalues
    luaY_checklimit(fs, cast[i32](fs.nups) + 1, MAXUPVAL, "upvalues")?
    luaM_growvector(lsL(fsls(fs)), &f.upvalues, cast[i32](fs.nups), &f.sizeupvalues, MAXUPVAL, "upvalues")?
    loop {
        parser_elem(f.upvalues, oldsize).name = null
        oldsize += 1
    }
    while oldsize < f.sizeupvalues
    up := parser_elem(f.upvalues, cast[i32](fs.nups))
    fs.nups += 1
    return .Ok(up)
}

/**
 * Adds to fs an upvalue named name for v, a variable of the enclosing function: a local (VLOCAL) or one of its
 * upvalues (VUPVAL).
 *
 * @return The new upvalue's index. Raises as allocupvalue.
 */
newupvalue :: fn(
    fs : ptr[mut FuncState],
    name #escaping : ptr[mut TString],
    v : ptr[mut expdesc]
) -> Result[i32, Thrown] {
    up := allocupvalue(fs)?
    prev := bit_cast[ptr[mut FuncState]](fs.prev)
    if v.k == .VLOCAL {
        up.instack = 1
        up.idx = v.u.var.ridx
        up.kind = getlocalvardesc(prev, cast[i32](v.u.var.vidx)).vd.kind
        lua_assert(eqstr(name, getlocalvardesc(prev, cast[i32](v.u.var.vidx)).vd.name))
    }
    else {
        up.instack = 0
        up.idx = cast[lu_byte](v.u.info)
        up.kind = parser_elem(fsproto(prev).upvalues, v.u.info).kind
        lua_assert(eqstr(name, parser_elem(fsproto(prev).upvalues, v.u.info).name))
    }
    up.name = name
    luaC_objbarrier(lsL(fsls(fs)), obj2gco(fsproto(fs)), obj2gco(name))
    return .Ok(cast[i32](fs.nups) - 1)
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
/**
 * Looks for n among fs's active variables, innermost first, and its global declarations.
 *
 * @param var In: u.info -1 (the preambular declaration active; singlevar and buildglobal start it so), -2 (another
 *     global declaration seen, no collective one) or a collective declaration's index (one found already, in an inner
 *     function). Out: when n is found, the variable (VLOCAL, VVARGVAR, VCONST or VGLOBAL with its index); else u.info
 *     updated as above for fs's declarations, an inner function's index kept.
 * @return var's kind as an integer when n is found, else -1. Never raises.
 */
searchvar :: fn(fs : ptr[mut FuncState], n : ptr[mut TString], var : ptr[mut expdesc]) -> i32 {
    i := cast[i32](fs.nactvar) - 1
    loop {
        vd := getlocalvardesc(fs, i)
        if varglobal(vd) {
            // global declaration?
            if vd.vd.name is_none {
                // collective declaration?
                if var.u.info < 0 {
                    // no previous collective declaration?
                    var.u.info = fs.firstlocal + i // this is the first one
                }
            }
            else {
                // global name
                if eqstr(n, vd.vd.name) {
                    // found?
                    init_exp(var, .VGLOBAL, fs.firstlocal + i)
                    return cast[i32](expkind.VGLOBAL)
                }
                else if var.u.info == -1 {
                    // active preambular declaration?
                    var.u.info = -2 // invalidate preambular declaration
                }
            }
        }
        else if eqstr(n, vd.vd.name) {
            // found?
            if vd.vd.kind == RDKCTC {
                // compile-time constant?
                init_exp(var, .VCONST, fs.firstlocal + i)
            }
            else {
                // local variable
                init_var(fs, var, i)
                if vd.vd.kind == RDKVAVAR {
                    // vararg parameter?
                    var.k = .VVARGVAR
                }
            }
            return cast[i32](var.k)
        }
        i -= 1
    }
    while i >= 0
    return -1 // not found
}

/*
 ** Mark block where variable at given level was defined
 ** (to emit close instructions later).
 */
/** Marks the block of fs where the variable at compiler level level was declared as having an upvalue. */
markupval :: fn(fs : ptr[mut FuncState], level : i32) {
    bl := bit_cast[ptr[mut BlockCnt]](fs.bl)
    loop {
        bl = bit_cast[ptr[mut BlockCnt]](bl.previous)
    }
    while cast[i32](bl.nactvar) > level
    bl.upval = 1
    fs.needclose = 1
}

/*
 ** Mark that current block has a to-be-closed variable.
 */
/** Marks fs's current block as holding a to-be-closed variable. */
marktobeclosed :: fn(fs : ptr[mut FuncState]) {
    bl := bit_cast[ptr[mut BlockCnt]](fs.bl)
    bl.upval = 1
    bl.insidetbc = 1
    fs.needclose = 1
}

/*
 ** Find a variable with the given name 'n'. If it is an upvalue, add
 ** this upvalue into all intermediate functions. If it is a global, set
 ** 'var' as 'void' as a flag.
 */
/**
 * Resolves n in fs and the functions around it, setting var: a local, constant, global declaration or upvalue, the
 * upvalue added to each function between. Not found anywhere, var is left as the caller set it (VGLOBAL).
 *
 * @param base 1 for the function the name is used in, 0 for one around it, where a local found becomes an upvalue.
 * @return Raises as newupvalue.
 */
singlevaraux :: fn(
    fs : ptr[mut FuncState],
    n #escaping : ptr[mut TString],
    var : ptr[mut expdesc],
    base : i32
) -> Result[void, Thrown] {
    v := searchvar(fs, n, var) // look up variables at current level
    if v >= 0 {
        // found?
        if base == 0 {
            if var.k == .VVARGVAR {
                // vararg parameter?
                luaK_vapar2local(fs, var) // change it to a regular local
            }
            if var.k == .VLOCAL {
                markupval(fs, cast[i32](var.u.var.vidx)) // will be used as an upvalue
            }
        }
        // else nothing else to be done
    }
    else {
        // not found at current level; try upvalues
        idx := searchupvalue(fs, n) // try existing upvalues
        if idx < 0 {
            // not found?
            if fs.prev is_some {
                // more levels?
                singlevaraux(bit_cast[ptr[mut FuncState]](fs.prev), n, var, 0)? // try upper levels
            }
            if var.k == .VLOCAL || var.k == .VUPVAL {
                // local or upvalue?
                idx = newupvalue(fs, n, var)? // will be a new upvalue
            }
            else {
                // it is a global or a constant
                return .Ok // don't need to do anything at this level
            }
        }
        init_exp(var, .VUPVAL, idx) // new or old upvalue
    }
    return .Ok
}

/**
 * Sets var to _ENV[varname], _ENV resolved as a variable; raises "_ENV is global when accessing variable '<name>'"
 * when _ENV is itself a declared global.
 */
buildglobal :: fn(
    ls : ptr[mut LexState],
    varname #escaping : ptr[mut TString],
    var : ptr[mut expdesc]
) -> Result[void, Thrown] {
    fs := lsfs(ls)
    key : expdesc
    init_exp(var, .VGLOBAL, -1) // global by default
    singlevaraux(fs, bit_cast[ptr[mut TString]](ls.envn), var, 1)? // get environment variable
    if var.k == .VGLOBAL {
        return .Error(luaK_semerror(ls, "%s is global when accessing variable '%s'", LUA_ENV, getstring(varname)))
    }
    luaK_exp2anyregup(fs, var)? // _ENV could be a constant
    codestring(&key, varname) // key is variable name
    luaK_indexed(fs, var, &key)? // 'var' represents _ENV[varname]
    return .Ok
}

/*
 ** Find a variable with the given name 'n', handling global variables
 ** too.
 */
/**
 * Sets var to the variable varname names: a local, constant or upvalue, else a global (_ENV[varname]), read-only if
 * declared <const>. Raises "variable '<name>' not declared" for an undeclared global where declarations rule.
 */
buildvar :: fn(
    ls : ptr[mut LexState],
    varname #escaping : ptr[mut TString],
    var : ptr[mut expdesc]
) -> Result[void, Thrown] {
    fs := lsfs(ls)
    init_exp(var, .VGLOBAL, -1) // global by default
    singlevaraux(fs, varname, var, 1)?
    if var.k == .VGLOBAL {
        // global name?
        info := var.u.info
        // global by default in the scope of a global declaration?
        if info == -2 {
            return .Error(luaK_semerror(ls, "variable '%s' not declared", getstring(varname)))
        }
        buildglobal(ls, varname, var)?
        if info != -1 && parser_elem(lsdyd(ls).actvar.arr, info).vd.kind == GDKCONST {
            var.u.ind.ro = 1 // mark variable as read-only
        }
        else {
            // anyway must be a global
            lua_assert(info == -1 || parser_elem(lsdyd(ls).actvar.arr, info).vd.kind == GDKREG)
        }
    }
    return .Ok
}

/** buildvar for the name that's the current token, which is skipped. */
singlevar :: fn(ls : ptr[mut LexState], var : ptr[mut expdesc]) -> Result[void, Thrown] {
    buildvar(ls, str_checkname(ls)?, var)?
    return .Ok
}

/*
 ** Adjust the number of results from an expression list 'e' with 'nexps'
 ** expressions to 'nvars' values.
 */
/** Adjusts the nexps values of a list whose last expression is e (VVOID for none) to nvars, in the next registers. */
adjust_assign :: fn(ls : ptr[mut LexState], nvars : i32, nexps : i32, e : ptr[mut expdesc]) -> Result[void, Thrown] {
    fs := lsfs(ls)
    needed := nvars - nexps // extra values needed
    luaK_checkstack(fs, needed)?
    if hasmultret(e.k) {
        // last expression has multiple returns?
        extra := needed + 1 // discount last expression itself
        if extra < 0 {
            extra = 0
        }
        luaK_setreturns(fs, e, extra)? // last exp. provides the difference
    }
    else {
        if e.k != .VVOID {
            // at least one expression?
            luaK_exp2nextreg(fs, e)? // close last expression
        }
        if needed > 0 {
            // missing values?
            luaK_nil(fs, cast[i32](fs.freereg), needed)? // complete with nils
        }
    }
    if needed > 0 {
        luaK_reserveregs(fs, needed)? // registers for extra values
    }
    else {
        // adding 'needed' is actually a subtraction
        fs.freereg = cast[lu_byte](cast[i32](fs.freereg) + needed) // remove extra values
    }
    return .Ok
}

/** Counts one more level of nesting, raising "C stack overflow" past LUAI_MAXCCALLS (upstream's enterlevel). */
enterlevel :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    return luaE_incCstack(lsL(ls))
}

/** Counts one level of nesting less (upstream's leavelevel). */
leavelevel :: fn(ls : ptr[mut LexState]) {
    lsL(ls).nCcalls -= 1
}

/*
 ** Generates an error that a goto jumps into the scope of some
 ** variable declaration.
 */
/** Raises "<goto NAME> at line N jumps into the scope of '<var>'", var the first variable gt jumps past ("*"). */
jumpscopeerror :: fn(ls : ptr[mut LexState], gt : ptr[mut Labeldesc]) -> Thrown {
    tsname := getlocalvardesc(lsfs(ls), cast[i32](gt.nactvar)).vd.name
    varname := "*"
    if tsname is_some {
        varname = getstring(bit_cast[ptr[mut TString]](tsname))
    }
    return luaK_semerror(
        ls,
        "<goto %s> at line %d jumps into the scope of '%s'",
        getstring(bit_cast[ptr[mut TString]](gt.name)),
        gt.line,
        varname
    ) // raise the error
}

/*
 ** Closes the goto at index 'g' to given 'label' and removes it
 ** from the list of pending gotos.
 ** If it jumps into the scope of some variable, raises an error.
 ** The goto needs a CLOSE if it jumps out of a block with upvalues,
 ** or out of the scope of some variable and the block has upvalues
 ** (signaled by parameter 'bup').
 */
/**
 * Patches pending goto g to jump to label, putting a CLOSE before its jump when it needs one, and removes g from
 * Dyndata's gt list (the gotos after it move down one).
 *
 * @param g The goto's index in Dyndata's gt list; its name is label's.
 * @param label An entry of Dyndata's label list.
 * @param bup Nonzero when the block being left has upvalues to close.
 * @return Raises "<goto NAME> at line N jumps into the scope of '<var>'" (jumpscopeerror) when label has more active
 *     variables than the goto, or "control structure too long" when the jump's offset doesn't fit sJ.
 */
closegoto :: fn(ls : ptr[mut LexState], g : i32, label : ptr[mut Labeldesc], bup : i32) -> Result[void, Thrown] {
    fs := lsfs(ls)
    gl := &lsdyd(ls).gt // list of gotos
    gt := parser_elem(gl.arr, g) // goto to be resolved
    lua_assert(eqstr(gt.name, label.name))
    if gt.nactvar < label.nactvar {
        // enter some scope?
        return .Error(jumpscopeerror(ls, gt))
    }
    if gt.close != 0 || (label.nactvar < gt.nactvar && bup != 0) {
        // needs close?
        stklevel := reglevel(fs, cast[i32](label.nactvar))
        code := fsproto(fs).code
        // move jump to CLOSE position
        parser_elem(code, gt.pc + 1)^ = parser_elem(code, gt.pc)^
        // put CLOSE instruction at original position
        parser_elem(code, gt.pc)^ = CREATE_ABCk(.OP_CLOSE, cast[i32](stklevel), 0, 0, 0)
        gt.pc += 1 // must point to jump instruction
    }
    luaK_patchlist(lsfs(ls), gt.pc, label.pc)? // goto jumps to label
    for i in g..<(gl.n - 1) {
        // remove goto from pending list
        parser_elem(gl.arr, i)^ = parser_elem(gl.arr, i + 1)^
    }
    gl.n -= 1
    return .Ok
}

/*
 ** Search for an active label with the given name, starting at
 ** index 'ilb' (so that it can search for all labels in current block
 ** or all labels in current function).
 */
/** The first label named name at index ilb or after in Dyndata's label list; null when there's none. */
// Upstream: returns NULL for none; an optional here
findlabel :: fn(ls : ptr[mut LexState], name : ptr[mut TString], ilb : i32) -> ptr[mut Labeldesc]? {
    dyd := lsdyd(ls)
    for i in ilb..<dyd.label.n {
        lb := parser_elem(dyd.label.arr, i)
        if eqstr(lb.name, name) {
            // correct label?
            return lb
        }
    }
    return null // label not found
}

/*
 ** Adds a new label/goto in the corresponding list.
 */
/**
 * Appends to l an entry for name at line and pc, at the current number of active variables, not needing a close.
 *
 * @return Its index in l. Raises past SHRT_MAX entries, or a memory error.
 */
newlabelentry :: fn(
    ls : ptr[mut LexState],
    l : ptr[mut Labellist],
    name #escaping : ptr[mut TString],
    line : i32,
    pc : i32
) -> Result[i32, Thrown] {
    n := l.n
    luaM_growvector(lsL(ls), &l.arr, n, &l.size, 0x7FFF, "labels/gotos")? // SHRT_MAX
    entry := parser_elem(l.arr, n)
    entry.name = name
    entry.line = line
    entry.nactvar = lsfs(ls).nactvar
    entry.close = 0
    entry.pc = pc
    l.n = n + 1
    return .Ok(n)
}

/*
 ** Create an entry for the goto and the code for it. As it is not known
 ** at this point whether the goto may need a CLOSE, the code has a jump
 ** followed by an CLOSE. (As the CLOSE comes after the jump, it is a
 ** dead instruction; it works as a placeholder.) When the goto is closed
 ** against a label, if it needs a CLOSE, the two instructions swap
 ** positions, so that the CLOSE comes before the jump.
 */
/**
 * Codes a goto to the label name, used at line: a jump and a dead CLOSE after it, and an entry in Dyndata's gt list,
 * pending until a label solves it.
 *
 * @return The goto's index in Dyndata's gt list. Raises "too many labels/gotos (limit is 32767)" past SHRT_MAX
 *     entries, or a memory error.
 */
newgotoentry :: fn(ls : ptr[mut LexState], name #escaping : ptr[mut TString], line : i32) -> Result[i32, Thrown] {
    fs := lsfs(ls)
    pc := luaK_jump(fs)? // create jump
    luaK_codeABC(fs, .OP_CLOSE, 0, 1, 0)? // spaceholder, marked as dead
    return newlabelentry(ls, &lsdyd(ls).gt, name, line, pc)
}

/*
 ** Create a new label with the given 'name' at the given 'line'.
 ** 'last' tells whether label is the last non-op statement in its
 ** block. Solves all pending gotos to this new label and adds
 ** a close instruction if necessary.
 ** Returns true iff it added a close instruction.
 */
/**
 * Adds the label name, at line, to Dyndata's label list at the current pc. Its gotos are solved when its block is
 * left (solvegotos), not here, and nothing is coded: upstream's comment above is older than its code.
 *
 * @param last Nonzero when the label is its block's last statement but no-ops: its active variables are then taken
 *     as the block's at entry, so a goto past the block's locals may jump to it.
 * @return Raises "too many labels/gotos (limit is 32767)" past SHRT_MAX entries, or a memory error.
 */
createlabel :: fn(
    ls : ptr[mut LexState],
    name #escaping : ptr[mut TString],
    line : i32,
    last : i32
) -> Result[void, Thrown] {
    fs := lsfs(ls)
    ll := &lsdyd(ls).label
    l := newlabelentry(ls, ll, name, line, luaK_getlabel(fs))?
    if last != 0 {
        /*
         * label is last no-op statement in the block?
         * assume that locals are already out of scope
         */
        parser_elem(ll.arr, l).nactvar = bit_cast[ptr[mut BlockCnt]](fs.bl).nactvar
    }
    return .Ok
}

/*
 ** Traverse the pending gotos of the finishing block checking whether
 ** each match some label of that block. Those that do not match are
 ** "exported" to the outer block, to be solved there. In particular,
 ** its 'nactvar' is updated with the level of the inner block,
 ** as the variables of the inner block are now out of scope.
 */
/**
 * Solves bl's pending gotos (those from bl.firstgoto on) against bl's labels as bl is left: each one matched is
 * closed and removed (closegoto); each other one is kept for the enclosing block, at bl's active variables, marked as
 * needing a CLOSE when it leaves a variable of a block with upvalues. Then drops bl's labels.
 *
 * @return Raises as closegoto: a jump into a variable's scope, or "control structure too long".
 */
solvegotos :: fn(fs : ptr[mut FuncState], bl : ptr[mut BlockCnt]) -> Result[void, Thrown] {
    ls := fsls(fs)
    gl := &lsdyd(ls).gt
    outlevel := cast[i32](reglevel(fs, cast[i32](bl.nactvar))) // level outside the block
    igt := bl.firstgoto // first goto in the finishing block
    loop {
        // for each pending goto
        gt := parser_elem(gl.arr, igt)
        // search for a matching label in the current block
        lb := findlabel(ls, bit_cast[ptr[mut TString]](gt.name), bl.firstlabel)
        if lb is_some {
            // found a match?
            closegoto(ls, igt, bit_cast[ptr[mut Labeldesc]](lb), cast[i32](bl.upval))? // close and remove goto
        }
        else {
            // adjust 'goto' for outer block
            /*
             * block has variables to be closed and goto escapes the scope of
             * some variable?
             */
            if bl.upval != 0 && cast[i32](reglevel(fs, cast[i32](gt.nactvar))) > outlevel {
                gt.close = 1 // jump may need a close
            }
            gt.nactvar = bl.nactvar // correct level for outer block
            igt += 1 // go to next goto
        }
    }
    while igt < gl.n
    lsdyd(ls).label.n = bl.firstlabel // remove local labels
    return .Ok
}

/** Opens bl, a new block of fs, inside its current one; isloop 1 for a loop's block. */
enterblock :: fn(fs : ptr[mut FuncState], bl #escaping : ptr[mut BlockCnt], isloop : lu_byte) {
    dyd := lsdyd(fsls(fs))
    bl.isloop = isloop
    bl.nactvar = fs.nactvar
    bl.firstlabel = dyd.label.n
    bl.firstgoto = dyd.gt.n
    bl.upval = 0
    // inherit 'insidetbc' from enclosing block
    bl.insidetbc = 0
    if fs.bl is_some && bit_cast[ptr[mut BlockCnt]](fs.bl).insidetbc != 0 {
        bl.insidetbc = 1
    }
    bl.previous = fs.bl // link block in function's block list
    fs.bl = bl
    lua_assert(fs.freereg == luaY_nvarstack(fs))
}

/*
 ** generates an error for an undefined 'goto'.
 */
/** Raises "no visible label '<name>' for <goto> at line N". */
undefgoto :: fn(ls : ptr[mut LexState], gt : ptr[mut Labeldesc]) -> Thrown {
    // breaks are checked when created, cannot be undefined
    lua_assert(!eqstr(gt.name, ls.brkn))
    return luaK_semerror(
        ls,
        "no visible label '%s' for <goto> at line %d",
        getstring(bit_cast[ptr[mut TString]](gt.name)),
        gt.line
    )
}

/**
 * Closes fs's current block: its variables' scope ends, a CLOSE is coded if they have upvalues, its breaks and gotos
 * are solved or passed out. Raises for a goto with no label once the function's outermost block closes, or as
 * coding raises.
 */
leaveblock :: fn(fs : ptr[mut FuncState]) -> Result[void, Thrown] {
    bl := bit_cast[ptr[mut BlockCnt]](fs.bl)
    ls := fsls(fs)
    stklevel := reglevel(fs, cast[i32](bl.nactvar)) // level outside block
    if bl.previous is_some && bl.upval != 0 {
        // need a 'close'?
        luaK_codeABC(fs, .OP_CLOSE, cast[i32](stklevel), 0, 0)?
    }
    fs.freereg = stklevel // free registers
    removevars(fs, cast[i32](bl.nactvar)) // remove block locals
    lua_assert(bl.nactvar == fs.nactvar) // back to level on entry
    if bl.isloop == 2 {
        // has to fix pending breaks?
        createlabel(ls, bit_cast[ptr[mut TString]](ls.brkn), 0, 0)?
    }
    solvegotos(fs, bl)?
    if bl.previous is_none {
        // was it the last block?
        if bl.firstgoto < lsdyd(ls).gt.n {
            // still pending gotos?
            return .Error(undefgoto(ls, parser_elem(lsdyd(ls).gt.arr, bl.firstgoto))) // error
        }
    }
    fs.bl = bl.previous // current block now is previous one
    return .Ok
}

/*
 ** adds a new prototype into list of prototypes
 */
/** A new prototype in the current function's list. Raises past MAXARG_Bx functions, or a memory error. */
addprototype :: fn(ls : ptr[mut LexState]) -> Result[ptr[mut Proto], Thrown] {
    L := lsL(ls)
    fs := lsfs(ls)
    f := fsproto(fs) // prototype of current function
    if fs.np >= f.sizep {
        oldsize := f.sizep
        luaM_growvector(L, &f.p, fs.np, &f.sizep, MAXARG_Bx, "functions")?
        loop {
            parser_elem(f.p, oldsize)^ = null
            oldsize += 1
        }
        while oldsize < f.sizep
    }
    clp := luaF_newproto(L)?
    parser_elem(f.p, fs.np)^ = clp
    fs.np += 1
    luaC_objbarrier(L, obj2gco(f), obj2gco(clp))
    return .Ok(clp)
}

/*
 ** codes instruction to create new closure in parent function.
 ** The OP_CLOSURE instruction uses the last available register,
 ** so that, if it invokes the GC, the GC knows which registers
 ** are in use at that time.
 *
 */
/** Sets v to a closure of the function just compiled, coded in the enclosing function's next register. */
codeclosure :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    fs := bit_cast[ptr[mut FuncState]](lsfs(ls).prev)
    init_exp(v, .VRELOC, luaK_codeABx(fs, .OP_CLOSURE, 0, fs.np - 1)?)
    luaK_exp2nextreg(fs, v)? // fix it at the last register
    return .Ok
}

/**
 * Opens fs, whose f is set, as the function ls now compiles, inside the current one, with bl its outermost block.
 * Raises a memory error making its constants' cache.
 */
open_func :: fn(
    ls : ptr[mut LexState],
    fs #escaping : ptr[mut FuncState],
    bl #escaping : ptr[mut BlockCnt]
) -> Result[void, Thrown] {
    L := lsL(ls)
    f := fsproto(fs)
    fs.prev = ls.fs // linked list of funcstates
    fs.ls = lexstate_handle(ls) // Upstream: fs->ls = ls (README, Parser Frames)
    ls.fs = fs
    fs.pc = 0
    fs.previousline = f.linedefined
    fs.iwthabs = 0
    fs.lasttarget = 0
    fs.freereg = 0
    fs.nk = 0
    fs.nabslineinfo = 0
    fs.np = 0
    fs.nups = 0
    fs.ndebugvars = 0
    fs.nactvar = 0
    fs.needclose = 0
    fs.firstlocal = lsdyd(ls).actvar.n
    fs.firstlabel = lsdyd(ls).label.n
    fs.bl = null
    f.source = ls.source
    luaC_objbarrier(L, obj2gco(f), obj2gco(bit_cast[ptr[mut TString]](f.source)))
    f.maxstacksize = 2 // registers 0/1 are always valid
    kcache := luaH_new(L)? // create table for function
    fs.kcache = kcache
    luaD_anchorobj(L, bit_cast[ptr[mut Table]](ls.h), obj2gco(kcache))? // anchor it
    enterblock(fs, bl, 0)
    return .Ok
}

/**
 * Closes the function ls compiles: codes its final return, closes its outermost block, finishes its code and fits
 * its prototype's arrays; the enclosing function is current again. Raises for an undefined goto, or a memory error.
 */
close_func :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    L := lsL(ls)
    fs := lsfs(ls)
    f := fsproto(fs)
    temp : TValue
    luaK_ret(fs, cast[i32](luaY_nvarstack(fs)), 0)? // final return
    leaveblock(fs)?
    lua_assert(fs.bl is_none)
    luaK_finish(fs)?
    luaM_shrinkvector(L, &f.code, &f.sizecode, fs.pc)?
    luaM_shrinkvector(L, &f.lineinfo, &f.sizelineinfo, fs.pc)?
    luaM_shrinkvector(L, &f.abslineinfo, &f.sizeabslineinfo, fs.nabslineinfo)?
    luaM_shrinkvector(L, &f.k, &f.sizek, fs.nk)?
    luaM_shrinkvector(L, &f.p, &f.sizep, fs.np)?
    luaM_shrinkvector(L, &f.locvars, &f.sizelocvars, cast[i32](fs.ndebugvars))?
    luaM_shrinkvector(L, &f.upvalues, &f.sizeupvalues, cast[i32](fs.nups))?
    // remove kcache table from scanner table ("weigh" its anchor)
    sethvalue(L, &temp, bit_cast[ptr[mut Table]](fs.kcache)) // key to be set to nil
    luaH_set(L, bit_cast[ptr[mut Table]](ls.h), &temp, &G(L).nilvalue)?
    ls.fs = fs.prev
    luaC_checkGC(L)?
    return .Ok
}

/*
 ** {======================================================================
 ** GRAMMAR RULES
 ** =======================================================================
 */

/*
 ** check whether current token is in the follow set of a block.
 ** 'until' closes syntactical blocks, but do not close scope,
 ** so it is handled in separate.
 */
/** 1 when the current token ends a block (else, elseif, end, the end of the stream; until when withuntil), else 0. */
block_follow :: fn(ls : ptr[mut LexState], withuntil : i32) -> i32 {
    // Upstream: a switch on TK_ constants; an if chain here
    token := ls.t.token
    if token == TK_ELSE || token == TK_ELSEIF || token == TK_END || token == TK_EOS {
        return 1
    }
    else if token == TK_UNTIL {
        return withuntil
    }
    else {
        return 0
    }
}

/** Compiles statements up to the end of a block, a return being the last. */
statlist :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    // statlist -> { stat [';'] }
    loop {
        if ls.t.token == TK_RETURN {
            statement(ls)?
            return .Ok // 'return' must be last statement
        }
        statement(ls)?
    }
    while block_follow(ls, 1) == 0
    return .Ok
}

/** Indexes v by the name after the current '.' or ':', which are skipped. */
fieldsel :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    // fieldsel -> ['.' | ':'] NAME
    fs := lsfs(ls)
    key : expdesc
    luaK_exp2anyregup(fs, v)?
    luaX_next(ls)? // skip the dot or colon
    codename(ls, &key)?
    luaK_indexed(fs, v, &key)?
    return .Ok
}

/** Sets v to the expression in the brackets at the current '[', skipping through the ']'. */
yindex :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    // index -> '[' expr ']'
    luaX_next(ls)? // skip the '['
    expr(ls, v)?
    luaK_exp2val(lsfs(ls), v)?
    checknext(ls, cast[i32](']'))?
    return .Ok
}

/*
 ** {======================================================================
 ** Rules for Constructors
 ** =======================================================================
 */

/*
 * Maximum number of elements in a constructor, to control the following:
 * * counter overflows;
 * * overflows in 'extra' for OP_NEWTABLE and OP_SETLIST;
 * * overflows when adding multiple returns in OP_SETLIST.
 */
// Upstream: an #if picks MAXARG_Ax * (MAXARG_vC + 1) when that is smaller; it is not (2^35 against 2^30)
MAX_CNST : i32 : 0x7FFF_FFFF / 2 // INT_MAX/2
#run assert(0x7FFF_FFFF / 2 / (MAXARG_vC + 1) <= MAXARG_Ax, "MAX_CNST needs the smaller limit")

/** Compiles a record field, NAME = exp or [exp] = exp, storing it in cc's table. */
recfield :: fn(ls : ptr[mut LexState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    // recfield -> (NAME | '['exp']') = exp
    fs := lsfs(ls)
    reg := lsfs(ls).freereg
    tab : expdesc
    key : expdesc
    val : expdesc
    if ls.t.token == TK_NAME {
        codename(ls, &key)?
    }
    else {
        // ls->t.token == '['
        yindex(ls, &key)?
    }
    cc.nh += 1
    checknext(ls, cast[i32]('='))?
    tab = cc.t^
    luaK_indexed(fs, &tab, &key)?
    expr(ls, &val)?
    luaK_storevar(fs, &tab, &val)?
    fs.freereg = reg // free registers
    return .Ok
}

/** Puts cc's last list item in the next register, flushing the pending items with a SETLIST at maxtostore. */
closelistfield :: fn(fs : ptr[mut FuncState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    lua_assert(cc.tostore > 0)
    luaK_exp2nextreg(fs, cc.v)?
    cc.v.k = .VVOID
    if cc.tostore >= cc.maxtostore {
        luaK_setlist(fs, cc.t.u.info, cc.na, cc.tostore)? // flush
        cc.na += cc.tostore
        cc.tostore = 0 // no more items pending
    }
    return .Ok
}

/** Stores cc's pending list items, all the results of a last call or vararg. */
lastlistfield :: fn(fs : ptr[mut FuncState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    if cc.tostore == 0 {
        return .Ok
    }
    if hasmultret(cc.v.k) {
        luaK_setmultret(fs, cc.v)?
        luaK_setlist(fs, cc.t.u.info, cc.na, LUA_MULTRET)?
        cc.na -= 1 // do not count last expression (unknown number of elements)
    }
    else {
        if cc.v.k != .VVOID {
            luaK_exp2nextreg(fs, cc.v)?
        }
        luaK_setlist(fs, cc.t.u.info, cc.na, cc.tostore)?
    }
    cc.na += cc.tostore
    return .Ok
}

/** Reads a list item into cc's v, pending. */
listfield :: fn(ls : ptr[mut LexState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    // listfield -> exp
    expr(ls, cc.v)?
    cc.tostore += 1
    return .Ok
}

/** Compiles a constructor's field, list item or record field. */
field :: fn(ls : ptr[mut LexState], cc : ptr[mut ConsControl]) -> Result[void, Thrown] {
    /*
     * field -> listfield | recfield
     * Upstream: a switch with a TK_ constant; an if chain here
     */
    if ls.t.token == TK_NAME {
        // may be 'listfield' or 'recfield'
        if luaX_lookahead(ls)? != cast[i32]('=') {
            // expression?
            listfield(ls, cc)?
        }
        else {
            recfield(ls, cc)?
        }
    }
    else if ls.t.token == cast[i32]('[') {
        recfield(ls, cc)?
    }
    else {
        listfield(ls, cc)?
    }
    return .Ok
}

/*
 ** Compute a limit for how many registers a constructor can use before
 ** emitting a 'SETLIST' instruction, based on how many registers are
 ** available.
 */
/**
 * How many of a constructor's list items fs may hold in registers before a SETLIST: a fifth of the free registers
 * when 160 or more are free, 10 when 80 or more, else 1. Never raises.
 */
maxtostore :: fn(fs : ptr[mut FuncState]) -> i32 {
    numfreeregs := MAX_FSTACK - cast[i32](fs.freereg)
    if numfreeregs >= 160 {
        // "lots" of registers?
        return numfreeregs / 5 // use up to 1/5 of them
    }
    else if numfreeregs >= 80 {
        // still "enough" registers?
        return 10 // one 'SETLIST' instruction for each 10 values
    }
    else {
        // save registers for potential more nesting
        return 1
    }
}

/** Compiles the table constructor at the current '{' into t, a new table in the next register. */
constructor :: fn(ls : ptr[mut LexState], t : ptr[mut expdesc]) -> Result[void, Thrown] {
    /*
     * constructor -> '{' [ field { sep field } [sep] ] '}'
     * sep -> ',' | ';'
     */
    fs := lsfs(ls)
    line := ls.linenumber
    pc := luaK_codevABCk(fs, .OP_NEWTABLE, 0, 0, 0, 0)?
    ccv : expdesc // Upstream: cc.v, beside cc here (ConsControl)
    cc := ConsControl.{v = &ccv, t = t}
    luaK_code(fs, 0)? // space for extra arg.
    cc.na = 0
    cc.nh = 0
    cc.tostore = 0
    init_exp(t, .VNONRELOC, cast[i32](fs.freereg)) // table will be at stack top
    luaK_reserveregs(fs, 1)?
    init_exp(cc.v, .VVOID, 0) // no value (yet)
    checknext(ls, cast[i32]('{'))?
    cc.maxtostore = maxtostore(fs)
    loop #at_least_once {
        if ls.t.token == cast[i32]('}') {
            break
        }
        if cc.v.k != .VVOID {
            // is there a previous list item?
            closelistfield(fs, &cc)? // close it
        }
        field(ls, &cc)?
        luaY_checklimit(fs, cc.tostore + cc.na + cc.nh, MAX_CNST, "items in a constructor")?
    }
    while testnext(ls, cast[i32](','))? != 0 || testnext(ls, cast[i32](';'))? != 0
    check_match(ls, cast[i32]('}'), cast[i32]('{'), line)?
    lastlistfield(fs, &cc)?
    luaK_settablesize(fs, pc, t.u.info, cc.na, cc.nh)
    return .Ok
}

/* }====================================================================== */

/** Makes fs's function vararg, its varargs hidden by default, coding its VARARGPREP. */
setvararg :: fn(fs : ptr[mut FuncState]) -> Result[void, Thrown] {
    fsproto(fs).flag |= PF_VAHID // by default, use hidden vararg arguments
    luaK_codeABC(fs, .OP_VARARGPREP, 0, 0, 0)?
    return .Ok
}

/** Compiles a function's parameter list, up to its ')', reserving the parameters' registers. */
parlist :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    // parlist -> [ {NAME ','} (NAME | '...') ]
    fs := lsfs(ls)
    f := fsproto(fs)
    nparams : i32 = 0
    varargk : i32 = 0
    if ls.t.token != cast[i32](')') {
        // is 'parlist' not empty?
        loop #at_least_once {
            // Upstream: a switch on TK_ constants; an if chain here
            if ls.t.token == TK_NAME {
                new_localvar(ls, str_checkname(ls)?)?
                nparams += 1
            }
            else if ls.t.token == TK_DOTS {
                varargk = 1
                luaX_next(ls)? // skip '...'
                if ls.t.token == TK_NAME {
                    new_varkind(ls, str_checkname(ls)?, RDKVAVAR)?
                }
                else {
                    new_localvarliteral(ls, "(vararg table)")?
                }
            }
            else {
                return .Error(luaX_syntaxerror(ls, "<name> or '...' expected"))
            }
        }
        while varargk == 0 && testnext(ls, cast[i32](','))? != 0
    }
    adjustlocalvars(ls, nparams)?
    f.numparams = cast[lu_byte](fs.nactvar)
    if varargk != 0 {
        setvararg(fs)? // declared vararg
        adjustlocalvars(ls, 1)? // vararg parameter
    }
    // reserve registers for parameters (plus vararg parameter, if present)
    luaK_reserveregs(fs, cast[i32](fs.nactvar))?
    return .Ok
}

/**
 * Compiles a function's body, from its '(' to its end, as a new prototype of the current function, and sets e to its
 * closure.
 *
 * @param ismethod 1 for a method, which gets a first parameter "self".
 * @param line The line the function starts at.
 */
body :: fn(ls : ptr[mut LexState], e : ptr[mut expdesc], ismethod : i32, line : i32) -> Result[void, Thrown] {
    // body ->  '(' parlist ')' block END
    new_fs := newfuncstate(ls)?
    defer releasefuncstate(ls, new_fs)
    bl := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl)
    f := addprototype(ls)?
    new_fs.f = f
    f.linedefined = line
    open_func(ls, new_fs, bl)?
    checknext(ls, cast[i32]('('))?
    if ismethod != 0 {
        new_localvarliteral(ls, "self")? // create 'self' parameter
        adjustlocalvars(ls, 1)?
    }
    parlist(ls)?
    checknext(ls, cast[i32](')'))?
    statlist(ls)?
    f.lastlinedefined = ls.linenumber
    check_match(ls, TK_END, TK_FUNCTION, line)?
    codeclosure(ls, e)?
    close_func(ls)?
    return .Ok
}

/** Compiles a list of expressions, all but the last in the next registers, the last left in v. @return How many. */
explist :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[i32, Thrown] {
    // explist -> expr { ',' expr }
    n : i32 = 1 // at least one expression
    expr(ls, v)?
    loop {
        luaK_exp2nextreg(lsfs(ls), v)?
        expr(ls, v)?
        n += 1
    }
    while testnext(ls, cast[i32](','))? != 0
    return .Ok(n)
}

/** Compiles a call's arguments ('(' list ')', a constructor or a string) and the call of f, in its register. */
funcargs :: fn(ls : ptr[mut LexState], f : ptr[mut expdesc]) -> Result[void, Thrown] {
    fs := lsfs(ls)
    args : expdesc
    base : i32
    nparams : i32
    line := ls.linenumber
    // Upstream: a switch with a TK_ constant; an if chain here
    if ls.t.token == cast[i32]('(') {
        // funcargs -> '(' [ explist ] ')'
        luaX_next(ls)?
        if ls.t.token == cast[i32](')') {
            // arg list is empty?
            args.k = .VVOID
        }
        else {
            explist(ls, &args)?
            if hasmultret(args.k) {
                luaK_setmultret(fs, &args)?
            }
        }
        check_match(ls, cast[i32](')'), cast[i32]('('), line)?
    }
    else if ls.t.token == cast[i32]('{') {
        // funcargs -> constructor
        constructor(ls, &args)?
    }
    else if ls.t.token == TK_STRING {
        // funcargs -> STRING
        codestring(&args, bit_cast[ptr[mut TString]](ls.t.seminfo.ts))
        luaX_next(ls)? // must use 'seminfo' before 'next'
    }
    else {
        return .Error(luaX_syntaxerror(ls, "function arguments expected"))
    }
    lua_assert(f.k == .VNONRELOC)
    base = f.u.info // base register for call
    if hasmultret(args.k) {
        nparams = LUA_MULTRET // open call
    }
    else {
        if args.k != .VVOID {
            luaK_exp2nextreg(fs, &args)? // close last argument
        }
        nparams = cast[i32](fs.freereg) - (base + 1)
    }
    init_exp(f, .VCALL, luaK_codeABC(fs, .OP_CALL, base, nparams + 1, 2)?)
    luaK_fixline(fs, line)?
    /*
     * call removes function and arguments and leaves one result (unless
     * changed later)
     */
    fs.freereg = cast[lu_byte](base + 1)
    return .Ok
}

/*
 ** {======================================================================
 ** Expression parsing
 ** =======================================================================
 */

/** Compiles a name or a parenthesized expression into v. */
primaryexp :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    /*
     * primaryexp -> NAME | '(' expr ')'
     * Upstream: a switch with a TK_ constant; an if chain here
     */
    if ls.t.token == cast[i32]('(') {
        line := ls.linenumber
        luaX_next(ls)?
        expr(ls, v)?
        check_match(ls, cast[i32](')'), cast[i32]('('), line)?
        luaK_dischargevars(lsfs(ls), v)?
        return .Ok
    }
    else if ls.t.token == TK_NAME {
        singlevar(ls, v)?
        return .Ok
    }
    else {
        return .Error(luaX_syntaxerror(ls, "unexpected symbol"))
    }
}

/** Compiles a primary expression and its fields, indexes, method calls and calls into v. */
suffixedexp :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    /*
     * suffixedexp ->
     * primaryexp { '.' NAME | '[' exp ']' | ':' NAME funcargs | funcargs }
     */
    fs := lsfs(ls)
    primaryexp(ls, v)?
    loop {
        // Upstream: a switch with a TK_ constant; an if chain here
        token := ls.t.token
        if token == cast[i32]('.') {
            // fieldsel
            fieldsel(ls, v)?
        }
        else if token == cast[i32]('[') {
            // '[' exp ']'
            key : expdesc
            luaK_exp2anyregup(fs, v)?
            yindex(ls, &key)?
            luaK_indexed(fs, v, &key)?
        }
        else if token == cast[i32](':') {
            // ':' NAME funcargs
            key : expdesc
            luaX_next(ls)?
            codename(ls, &key)?
            luaK_self(fs, v, &key)?
            funcargs(ls, v)?
        }
        else if token == cast[i32]('(') || token == TK_STRING || token == cast[i32]('{') {
            // funcargs
            luaK_exp2nextreg(fs, v)?
            funcargs(ls, v)?
        }
        else {
            return .Ok
        }
    }
}

/** Compiles a simple expression into v: a constant, '...', a constructor, a function or a suffixed expression. */
simpleexp :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    /*
     * simpleexp -> FLT | INT | STRING | NIL | TRUE | FALSE | ... |
     * constructor | FUNCTION body | suffixedexp
     */
    // Upstream: a switch on TK_ constants; an if chain here
    token := ls.t.token
    if token == TK_FLT {
        init_exp(v, .VKFLT, 0)
        v.u.nval = ls.t.seminfo.r
    }
    else if token == TK_INT {
        init_exp(v, .VKINT, 0)
        v.u.ival = ls.t.seminfo.i
    }
    else if token == TK_STRING {
        codestring(v, bit_cast[ptr[mut TString]](ls.t.seminfo.ts))
    }
    else if token == TK_NIL {
        init_exp(v, .VNIL, 0)
    }
    else if token == TK_TRUE {
        init_exp(v, .VTRUE, 0)
    }
    else if token == TK_FALSE {
        init_exp(v, .VFALSE, 0)
    }
    else if token == TK_DOTS {
        // vararg
        fs := lsfs(ls)
        check_condition(ls, isvararg(fsproto(fs)), "cannot use '...' outside a vararg function")?
        init_exp(v, .VVARARG, luaK_codeABC(fs, .OP_VARARG, 0, cast[i32](fsproto(fs).numparams), 1)?)
    }
    else if token == cast[i32]('{') {
        // constructor
        constructor(ls, v)?
        return .Ok
    }
    else if token == TK_FUNCTION {
        luaX_next(ls)?
        body(ls, v, 0, ls.linenumber)?
        return .Ok
    }
    else {
        suffixedexp(ls, v)?
        return .Ok
    }
    luaX_next(ls)?
    return .Ok
}

/** The unary operator token op is, or OPR_NOUNOPR. */
getunopr :: fn(op : i32) -> UnOpr {
    // Upstream: a switch with a TK_ constant; an if chain here
    if op == TK_NOT {
        return .OPR_NOT
    }
    else if op == cast[i32]('-') {
        return .OPR_MINUS
    }
    else if op == cast[i32]('~') {
        return .OPR_BNOT
    }
    else if op == cast[i32]('#') {
        return .OPR_LEN
    }
    else {
        return .OPR_NOUNOPR
    }
}

/** The binary operator token op is, or OPR_NOBINOPR. */
getbinopr :: fn(op : i32) -> BinOpr {
    // Upstream: a switch on TK_ constants; an if chain here
    if op == cast[i32]('+') {
        return .OPR_ADD
    }
    else if op == cast[i32]('-') {
        return .OPR_SUB
    }
    else if op == cast[i32]('*') {
        return .OPR_MUL
    }
    else if op == cast[i32]('%') {
        return .OPR_MOD
    }
    else if op == cast[i32]('^') {
        return .OPR_POW
    }
    else if op == cast[i32]('/') {
        return .OPR_DIV
    }
    else if op == TK_IDIV {
        return .OPR_IDIV
    }
    else if op == cast[i32]('&') {
        return .OPR_BAND
    }
    else if op == cast[i32]('|') {
        return .OPR_BOR
    }
    else if op == cast[i32]('~') {
        return .OPR_BXOR
    }
    else if op == TK_SHL {
        return .OPR_SHL
    }
    else if op == TK_SHR {
        return .OPR_SHR
    }
    else if op == TK_CONCAT {
        return .OPR_CONCAT
    }
    else if op == TK_NE {
        return .OPR_NE
    }
    else if op == TK_EQ {
        return .OPR_EQ
    }
    else if op == cast[i32]('<') {
        return .OPR_LT
    }
    else if op == TK_LE {
        return .OPR_LE
    }
    else if op == cast[i32]('>') {
        return .OPR_GT
    }
    else if op == TK_GE {
        return .OPR_GE
    }
    else if op == TK_AND {
        return .OPR_AND
    }
    else if op == TK_OR {
        return .OPR_OR
    }
    else {
        return .OPR_NOBINOPR
    }
}

/** A binary operator's priorities (upstream's anonymous struct of priority). */
OprPriority :: struct {
    left : lu_byte, // left priority for each binary operator
    right : lu_byte, // right priority
}

/*
 ** Priority table for binary operators.
 */
/** Each binary operator's priorities, in BinOpr's order (ORDER OPR). */
priority :: OprPriority.[
    .{left = 10, right = 10}, .{left = 10, right = 10}, // '+' '-'
    .{left = 11, right = 11}, .{left = 11, right = 11}, // '*' '%'
    .{left = 14, right = 13}, // '^' (right associative)
    .{left = 11, right = 11}, .{left = 11, right = 11}, // '/' '//'
    .{left = 6, right = 6}, .{left = 4, right = 4}, .{left = 5, right = 5}, // '&' '|' '~'
    .{left = 7, right = 7}, .{left = 7, right = 7}, // '<<' '>>'
    .{left = 9, right = 8}, // '..' (right associative)
    .{left = 3, right = 3}, .{left = 3, right = 3}, .{left = 3, right = 3}, // ==, <, <=
    .{left = 3, right = 3}, .{left = 3, right = 3}, .{left = 3, right = 3}, // ~=, >, >=
    .{left = 2, right = 2}, .{left = 1, right = 1} // and, or
]

/** priority[op]: op's priorities; op is a binary operator, not OPR_NOBINOPR. */
oprpriority :: fn(op : BinOpr) -> OprPriority {
    i := cast[usize](op)
    if i >= priority.count {
        abort_state("oprpriority: OPR_NOBINOPR has no priority") // Bounds: subexpr asks only of an operator
    }
    return priority[i]
}

UNARY_PRIORITY :: 12 // priority for unary operators

/*
 ** subexpr -> (simpleexp | unop subexpr) { binop subexpr }
 ** where 'binop' is any binary operator with a priority higher than 'limit'
 */
/**
 * Compiles into v an expression of operators with priorities over limit.
 *
 * @return The first binary operator left untreated, or OPR_NOBINOPR. Raises "C stack overflow" nested too deep.
 */
subexpr :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc], limit : i32) -> Result[BinOpr, Thrown] {
    enterlevel(ls)?
    uop := getunopr(ls.t.token)
    if uop != .OPR_NOUNOPR {
        // prefix (unary) operator?
        line := ls.linenumber
        luaX_next(ls)? // skip operator
        subexpr(ls, v, UNARY_PRIORITY)?
        luaK_prefix(lsfs(ls), uop, v, line)?
    }
    else {
        simpleexp(ls, v)?
    }
    // expand while operators have priorities higher than 'limit'
    op := getbinopr(ls.t.token)
    loop {
        v2 : expdesc
        line := ls.linenumber
        luaX_next(ls)? // skip operator
        luaK_infix(lsfs(ls), op, v)?
        // read sub-expression with higher priority
        nextop := subexpr(ls, &v2, cast[i32](oprpriority(op).right))?
        luaK_posfix(lsfs(ls), op, v, &v2, line)?
        op = nextop
    }
    while op != .OPR_NOBINOPR && cast[i32](oprpriority(op).left) > limit
    leavelevel(ls)
    return .Ok(op) // return first untreated operator
}

/** Compiles an expression into v. */
expr :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    subexpr(ls, v, 0)?
    return .Ok
}

/* }==================================================================== */

/*
 ** {======================================================================
 ** Rules for Statements
 ** =======================================================================
 */

/** Compiles a block's statements, in a block of their own. */
block :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    // block -> statlist
    fs := lsfs(ls)
    bl := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl)
    enterblock(fs, bl, 0)
    statlist(ls)?
    leaveblock(fs)?
    return .Ok
}

/*
 ** check whether, in an assignment to an upvalue/local variable, the
 ** upvalue/local variable is begin used in a previous assignment to a
 ** table. If so, save original upvalue/local value in a safe place and
 ** use this safe copy in the previous assignment.
 */
/**
 * In a multiple assignment, makes each earlier target that indexes with v (as its table or its key) use a copy of v
 * instead, coding the copy (MOVE or GETUPVAL) into the next free register, which it reserves.
 *
 * @param lh The earlier targets, the last read first, linked by prev; non-empty.
 * @param v The target read now, a VLOCAL or VUPVAL (the caller skips indexed ones); other kinds conflict with nothing.
 * @return Raises "too many registers (limit is 255) in ..." when the copy's register doesn't fit, or a memory error.
 */
check_conflict :: fn(ls : ptr[mut LexState], lh : ptr[mut LHS_assign], v : ptr[mut expdesc]) -> Result[void, Thrown] {
    fs := lsfs(ls)
    extra := fs.freereg // eventual position to save local variable
    conflict : i32 = 0
    cur : ptr[mut LHS_assign]? = lh
    loop {
        // check all previous assignments
        l := bit_cast[ptr[mut LHS_assign]](cur)
        if vkisindexed(l.v.k) {
            // assignment to table field?
            if l.v.k == .VINDEXUP {
                // is table an upvalue?
                if v.k == .VUPVAL && cast[i32](l.v.u.ind.t) == v.u.info {
                    conflict = 1 // table is the upvalue being assigned now
                    l.v.k = .VINDEXSTR
                    l.v.u.ind.t = extra // assignment will use safe copy
                }
            }
            else {
                // table is a register
                if v.k == .VLOCAL && l.v.u.ind.t == v.u.var.ridx {
                    conflict = 1 // table is the local being assigned now
                    l.v.u.ind.t = extra // assignment will use safe copy
                }
                // is index the local being assigned?
                if l.v.k == .VINDEXED && v.k == .VLOCAL && cast[i32](l.v.u.ind.idx) == cast[i32](v.u.var.ridx) {
                    conflict = 1
                    l.v.u.ind.idx = cast[i16](extra) // previous assignment will use safe copy
                }
            }
        }
        cur = l.prev
    }
    while cur is_some
    if conflict != 0 {
        // copy upvalue/local value to a temporary (in position 'extra')
        if v.k == .VLOCAL {
            luaK_codeABC(fs, .OP_MOVE, cast[i32](extra), cast[i32](v.u.var.ridx), 0)?
        }
        else {
            luaK_codeABC(fs, .OP_GETUPVAL, cast[i32](extra), v.u.info, 0)?
        }
        luaK_reserveregs(fs, 1)?
    }
    return .Ok
}

/* Create code to store the "top" register in 'var' */
/** Stores the value in fs's top register in var, freeing the register. */
storevartop :: fn(fs : ptr[mut FuncState], var : ptr[mut expdesc]) -> Result[void, Thrown] {
    e : expdesc
    init_exp(&e, .VNONRELOC, cast[i32](fs.freereg) - 1)
    luaK_storevar(fs, var, &e)? // will also free the top register
    return .Ok
}

/*
 ** Parse and compile a multiple assignment. The first "variable"
 ** (a 'suffixedexp') was already read by the caller.
 **
 ** assignment -> suffixedexp restassign
 ** restassign -> ',' suffixedexp restassign | '=' explist
 */
/**
 * Compiles the rest of a multiple assignment, from after its target lh: the targets left (recursively, one level of
 * nesting each), then '=' and the values, stored in the targets last to first.
 *
 * @param lh The target read last, linked to those before it by prev.
 * @param nvars How many targets there are so far, lh's included (1 or more).
 * @return Raises "syntax error" when lh isn't a variable, "attempt to assign to const variable '<name>'" for a
 *     read-only one, "C stack overflow" for too many targets, the expressions' syntax errors, or a memory error.
 */
restassign :: fn(ls : ptr[mut LexState], lh : ptr[mut LHS_assign], nvars : i32) -> Result[void, Thrown] {
    e : expdesc
    check_condition(ls, vkisvar(lh.v.k), "syntax error")?
    check_readonly(ls, lh.v)?
    if testnext(ls, cast[i32](','))? != 0 {
        // restassign -> ',' suffixedexp restassign
        nvv : expdesc // Upstream: nv.v, beside nv here (LHS_assign)
        nv := LHS_assign.{prev = lh, v = &nvv}
        suffixedexp(ls, nv.v)?
        if !vkisindexed(nv.v.k) {
            check_conflict(ls, lh, nv.v)?
        }
        enterlevel(ls)? // control recursion depth
        restassign(ls, &nv, nvars + 1)?
        leavelevel(ls)
    }
    else {
        // restassign -> '=' explist
        checknext(ls, cast[i32]('='))?
        nexps := explist(ls, &e)?
        if nexps != nvars {
            adjust_assign(ls, nvars, nexps, &e)?
        }
        else {
            luaK_setoneret(lsfs(ls), &e) // close last expression
            luaK_storevar(lsfs(ls), lh.v, &e)?
            return .Ok // avoid default
        }
    }
    storevartop(lsfs(ls), lh.v)? // default assignment
    return .Ok
}

/** Compiles a condition. @return Its false list: the jumps taken when it's false. */
cond :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    // cond -> exp
    v : expdesc
    expr(ls, &v)? // read condition
    if v.k == .VNIL {
        v.k = .VFALSE // 'falses' are all equal here
    }
    luaK_goiftrue(lsfs(ls), &v)?
    return .Ok(v.f)
}

/** Compiles a goto to the label named next, at line. */
gotostat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    name := str_checkname(ls)? // label's name
    newgotoentry(ls, name, line)?
    return .Ok
}

/*
 ** Break statement. Semantically equivalent to "goto break".
 */
/**
 * Compiles a break, its 'break' the current token at line: a goto to the innermost loop's "break" label, the loop's
 * block marked (isloop 2) to make one when it's left.
 *
 * @return Raises "break outside loop" (near 'break') when no block of the function is a loop, "too many labels/gotos
 *     (limit is 32767)", or a memory error.
 */
breakstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // to look for an enclosing loop
    found : ptr[mut BlockCnt]? = null
    cur := lsfs(ls).bl
    loop {
        bl := bit_cast[ptr[mut BlockCnt]](cur)
        if bl.isloop != 0 {
            // found one?
            found = bl
            break // Upstream: goto ok
        }
        cur = bl.previous
    }
    while cur is_some
    bl := found or_else {
        return .Error(luaX_syntaxerror(ls, "break outside loop"))
    }
    // ok:
    bl.isloop = 2 // signal that block has pending breaks
    luaX_next(ls)? // skip break
    newgotoentry(ls, bit_cast[ptr[mut TString]](ls.brkn), line)?
    return .Ok
}

/*
 ** Check whether there is already a label with the given 'name' at
 ** current function.
 */
/**
 * Checks no label of the current function's visible blocks is named name already.
 *
 * @return Raises "label '<name>' already defined on line N", N the earlier label's line, when one is.
 */
checkrepeated :: fn(ls : ptr[mut LexState], name : ptr[mut TString]) -> Result[void, Thrown] {
    lb := findlabel(ls, name, lsfs(ls).firstlabel)
    if lb is_some {
        // already defined?
        return .Error(
            luaK_semerror(
                ls,
                "label '%s' already defined on line %d",
                getstring(name),
                bit_cast[ptr[mut Labeldesc]](lb).line
            )
        ) // error
    }
    return .Ok
}

/** Compiles the label name, at line, whose '::' before it and name are read. */
labelstat :: fn(ls : ptr[mut LexState], name #escaping : ptr[mut TString], line : i32) -> Result[void, Thrown] {
    // label -> '::' NAME '::'
    checknext(ls, TK_DBCOLON)? // skip double colon
    loop {
        statement(ls)? // skip other no-op statements
    }
    while ls.t.token == cast[i32](';') || ls.t.token == TK_DBCOLON
    checkrepeated(ls, name)? // check for repeated labels
    createlabel(ls, name, line, block_follow(ls, 0))?
    return .Ok
}

/** Compiles a while loop, from its 'while' at line. */
whilestat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // whilestat -> WHILE cond DO block END
    fs := lsfs(ls)
    bl := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl)
    luaX_next(ls)? // skip WHILE
    whileinit := luaK_getlabel(fs)
    condexit := cond(ls)?
    enterblock(fs, bl, 1)
    checknext(ls, TK_DO)?
    block(ls)?
    luaK_jumpto(fs, whileinit)?
    check_match(ls, TK_END, TK_WHILE, line)?
    leaveblock(fs)?
    luaK_patchtohere(fs, condexit)? // false conditions finish the loop
    return .Ok
}

/** Compiles a repeat loop, from its 'repeat' at line. */
repeatstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // repeatstat -> REPEAT block UNTIL cond
    fs := lsfs(ls)
    repeat_init := luaK_getlabel(fs)
    bl1 := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl1)
    bl2 := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl2)
    enterblock(fs, bl1, 1) // loop block
    enterblock(fs, bl2, 0) // scope block
    luaX_next(ls)? // skip REPEAT
    statlist(ls)?
    check_match(ls, TK_UNTIL, TK_REPEAT, line)?
    condexit := cond(ls)? // read condition (inside scope block)
    if bl2.upval != 0 {
        // upvalues?
        exit := luaK_jump(fs)? // normal exit must jump over fix
        luaK_patchtohere(fs, condexit)? // repetition must close upvalues
        luaK_codeABC(fs, .OP_CLOSE, cast[i32](reglevel(fs, cast[i32](bl2.nactvar))), 0, 0)?
        condexit = luaK_jump(fs)? // repeat after closing upvalues
        luaK_patchtohere(fs, exit)? // normal exit comes to here
    }
    luaK_patchlist(fs, condexit, repeat_init)? // close the loop
    leaveblock(fs)? // finish scope
    leaveblock(fs)? // finish loop
    return .Ok
}

/*
 ** Read an expression and generate code to put its results in next
 ** stack slot.
 **
 */
/**
 * Compiles one expression into the next free register, which it reserves (a for loop's initial value, limit or
 * step).
 *
 * @return Raises the expression's syntax errors, "too many registers (limit is 255) in ...", or a memory error.
 */
exp1 :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    e : expdesc
    expr(ls, &e)?
    luaK_exp2nextreg(lsfs(ls), &e)?
    lua_assert(e.k == .VNONRELOC)
    return .Ok
}

/*
 ** Fix for instruction at position 'pc' to jump to 'dest'.
 ** (Jump addresses are relative in Lua). 'back' true means
 ** a back jump.
 */
/**
 * Sets the Bx of the for-loop instruction at pc (FORPREP, TFORPREP, FORLOOP or TFORLOOP) to its jump's distance to
 * dest, in instructions from pc + 1, made positive for a backward jump.
 *
 * @param back Nonzero for a backward jump (dest at or before pc + 1), 0 for a forward one.
 * @return Raises "control structure too long" (near the current token) when the distance is past MAXARG_Bx.
 */
fixforjump :: fn(fs : ptr[mut FuncState], pc : i32, dest : i32, back : i32) -> Result[void, Thrown] {
    jmp := parser_elem(fsproto(fs).code, pc)
    offset := dest - (pc + 1)
    if back != 0 {
        offset = -offset
    }
    if offset > MAXARG_Bx {
        return .Error(luaX_syntaxerror(fsls(fs), "control structure too long"))
    }
    SETARG_Bx(jmp, offset)
    return .Ok
}

/*
 ** Generate code for a 'for' loop.
 */
/**
 * Compiles a for loop's body, from its 'do', and the loop around it.
 *
 * @param base The loop's first internal register.
 * @param nvars How many variables the loop declares.
 * @param isgen 1 for a generic for, 0 for a numeric one.
 */
forbody :: fn(ls : ptr[mut LexState], base : i32, line : i32, nvars : i32, isgen : i32) -> Result[void, Thrown] {
    // forbody -> DO block
    forprep :: OpCode.[.OP_FORPREP, .OP_TFORPREP]
    forloop :: OpCode.[.OP_FORLOOP, .OP_TFORLOOP]
    if isgen < 0 || isgen > 1 {
        abort_state("forbody: isgen isn't 0 or 1") // Bounds: callers pass 0 or 1
    }
    fs := lsfs(ls)
    bl := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl)
    checknext(ls, TK_DO)?
    prep := luaK_codeABx(fs, forprep[isgen], base, 0)?
    fs.freereg -= 1 // both 'forprep' remove one register from the stack
    enterblock(fs, bl, 0) // scope for declared variables
    adjustlocalvars(ls, nvars)?
    luaK_reserveregs(fs, nvars)?
    block(ls)?
    leaveblock(fs)? // end of scope for declared variables
    fixforjump(fs, prep, luaK_getlabel(fs), 0)?
    if isgen != 0 {
        // generic for?
        luaK_codeABC(fs, .OP_TFORCALL, base, 0, nvars)?
        luaK_fixline(fs, line)?
    }
    endfor := luaK_codeABx(fs, forloop[isgen], base, 0)?
    fixforjump(fs, endfor, prep + 1, 1)?
    luaK_fixline(fs, line)?
    return .Ok
}

/** Compiles a numeric for, its control variable varname read, from its '='. */
fornum :: fn(ls : ptr[mut LexState], varname #escaping : ptr[mut TString], line : i32) -> Result[void, Thrown] {
    // fornum -> NAME = exp,exp[,exp] forbody
    fs := lsfs(ls)
    base := cast[i32](fs.freereg)
    new_localvarliteral(ls, "(for state)")?
    new_localvarliteral(ls, "(for state)")?
    new_varkind(ls, varname, RDKCONST)? // control variable
    checknext(ls, cast[i32]('='))?
    exp1(ls)? // initial value
    checknext(ls, cast[i32](','))?
    exp1(ls)? // limit
    if testnext(ls, cast[i32](','))? != 0 {
        exp1(ls)? // optional step
    }
    else {
        // default step = 1
        luaK_int(fs, cast[i32](fs.freereg), 1)?
        luaK_reserveregs(fs, 1)?
    }
    adjustlocalvars(ls, 2)? // start scope for internal variables
    forbody(ls, base, line, 1, 0)?
    return .Ok
}

/** Compiles a generic for, its first variable indexname read. */
forlist :: fn(ls : ptr[mut LexState], indexname #escaping : ptr[mut TString]) -> Result[void, Thrown] {
    // forlist -> NAME {,NAME} IN explist forbody
    fs := lsfs(ls)
    e : expdesc
    nvars : i32 = 4 // function, state, closing, control
    base := cast[i32](fs.freereg)
    // create internal variables
    new_localvarliteral(ls, "(for state)")? // iterator function
    new_localvarliteral(ls, "(for state)")? // state
    new_localvarliteral(ls, "(for state)")? // closing var. (after swap)
    new_varkind(ls, indexname, RDKCONST)? // control variable
    // other declared variables
    loop {
        new_localvar(ls, str_checkname(ls)?)?
        nvars += 1
    }
    while testnext(ls, cast[i32](','))? != 0
    checknext(ls, TK_IN)?
    line := ls.linenumber
    adjust_assign(ls, 4, explist(ls, &e)?, &e)?
    adjustlocalvars(ls, 3)? // start scope for internal variables
    marktobeclosed(fs) // last internal var. must be closed
    luaK_checkstack(fs, 2)? // extra space to call iterator
    forbody(ls, base, line, nvars - 3, 1)?
    return .Ok
}

/** Compiles a for loop, from its 'for' at line. */
forstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // forstat -> FOR (fornum | forlist) END
    fs := lsfs(ls)
    bl := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl)
    enterblock(fs, bl, 1) // scope for loop and control variables
    luaX_next(ls)? // skip 'for'
    varname := str_checkname(ls)? // first variable name
    // Upstream: a switch with a TK_ constant; an if chain here
    if ls.t.token == cast[i32]('=') {
        fornum(ls, varname, line)?
    }
    else if ls.t.token == cast[i32](',') || ls.t.token == TK_IN {
        forlist(ls, varname)?
    }
    else {
        return .Error(luaX_syntaxerror(ls, "'=' or 'in' expected"))
    }
    check_match(ls, TK_END, TK_FOR, line)?
    leaveblock(fs)? // loop scope ('break' jumps to this point)
    return .Ok
}

/** Compiles an if's or elseif's condition and block, adding the jump past the rest to escapelist. */
test_then_block :: fn(ls : ptr[mut LexState], escapelist : ptr[mut i32]) -> Result[void, Thrown] {
    // test_then_block -> [IF | ELSEIF] cond THEN block
    fs := lsfs(ls)
    luaX_next(ls)? // skip IF or ELSEIF
    condtrue := cond(ls)? // read condition
    checknext(ls, TK_THEN)?
    block(ls)? // 'then' part
    if ls.t.token == TK_ELSE || ls.t.token == TK_ELSEIF {
        // followed by 'else'/'elseif'?
        luaK_concat(fs, escapelist, luaK_jump(fs)?)? // must jump over it
    }
    luaK_patchtohere(fs, condtrue)?
    return .Ok
}

/** Compiles an if statement, from its 'if' at line. */
ifstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // ifstat -> IF cond THEN block {ELSEIF cond THEN block} [ELSE block] END
    fs := lsfs(ls)
    escapelist : i32 = NO_JUMP // exit list for finished parts
    test_then_block(ls, &escapelist)? // IF cond THEN block
    loop {
        test_then_block(ls, &escapelist)? // ELSEIF cond THEN block
    }
    while ls.t.token == TK_ELSEIF
    if testnext(ls, TK_ELSE)? != 0 {
        block(ls)? // 'else' part
    }
    check_match(ls, TK_END, TK_IF, line)?
    luaK_patchtohere(fs, escapelist)? // patch escape list to 'if' end
    return .Ok
}

/** Compiles a local function, after its 'local function'. */
localfunc :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    b : expdesc
    fs := lsfs(ls)
    fvar := cast[i32](fs.nactvar) // function's variable index
    new_localvar(ls, str_checkname(ls)?)? // new local variable
    adjustlocalvars(ls, 1)? // enter its scope
    body(ls, &b, 0, ls.linenumber)? // function created in next register
    // debug information will only see the variable after this point!
    bit_cast[ptr[mut LocVar]](localdebuginfo(fs, fvar)).startpc = fs.pc
    return .Ok
}

/**
 * Reads an attribute, '<const>' or '<close>', if there is one.
 *
 * @param df The kind without one.
 * @return RDKCONST, RDKTOCLOSE or df. Raises "unknown attribute '<name>'" for another.
 */
getvarattribute :: fn(ls : ptr[mut LexState], df : lu_byte) -> Result[lu_byte, Thrown] {
    // attrib -> ['<' NAME '>']
    if testnext(ls, cast[i32]('<'))? != 0 {
        ts := str_checkname(ls)?
        attr := getstring(ts)
        checknext(ls, cast[i32]('>'))?
        if attr == "const" {
            return .Ok(RDKCONST) // read-only variable
        }
        else if attr == "close" {
            return .Ok(RDKTOCLOSE) // to-be-closed variable
        }
        else {
            return .Error(luaK_semerror(ls, "unknown attribute '%s'", attr))
        }
    }
    return .Ok(df) // return default value
}

/** Marks the variable at compiler level level, if it isn't -1, to be closed, coding its TBC. */
checktoclose :: fn(fs : ptr[mut FuncState], level : i32) -> Result[void, Thrown] {
    if level != -1 {
        // is there a to-be-closed variable?
        marktobeclosed(fs)
        luaK_codeABC(fs, .OP_TBC, cast[i32](reglevel(fs, level)), 0, 0)?
    }
    return .Ok
}

/** Compiles a local declaration, after its 'local'. */
localstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    // stat -> LOCAL NAME attrib { ',' NAME attrib } ['=' explist]
    fs := lsfs(ls)
    toclose : i32 = -1 // index of to-be-closed variable (if any)
    vidx : i32 // index of last variable
    nvars : i32 = 0
    nexps : i32
    e : expdesc
    // get prefixed attribute (if any); default is regular local variable
    defkind := getvarattribute(ls, VDKREG)?
    loop #at_least_once {
        // for each variable
        vname := str_checkname(ls)? // get its name
        kind := getvarattribute(ls, defkind)? // postfixed attribute
        vidx = new_varkind(ls, vname, kind)? // predeclare it
        if kind == RDKTOCLOSE {
            // to-be-closed?
            if toclose != -1 {
                // one already present?
                return .Error(luaK_semerror(ls, "multiple to-be-closed variables in local list"))
            }
            toclose = cast[i32](fs.nactvar) + nvars
        }
        nvars += 1
    }
    while testnext(ls, cast[i32](','))? != 0
    if testnext(ls, cast[i32]('='))? != 0 {
        // initialization?
        nexps = explist(ls, &e)?
    }
    else {
        e.k = .VVOID
        nexps = 0
    }
    var := getlocalvardesc(fs, vidx) // retrieve last variable
    if nvars == nexps && var.vd.kind == RDKCONST && luaK_exp2const(fs, &e, &var.k) != 0 {
        // no adjustments? last variable is const? compile-time constant?
        var.vd.kind = RDKCTC // variable is a compile-time constant
        adjustlocalvars(ls, nvars - 1)? // exclude last variable
        fs.nactvar += 1 // but count it
    }
    else {
        adjust_assign(ls, nvars, nexps, &e)?
        adjustlocalvars(ls, nvars)?
    }
    checktoclose(fs, toclose)?
    return .Ok
}

/**
 * Reads a global's attribute as getvarattribute: GDKCONST for '<const>', else df. Raises "global variables cannot be
 * to-be-closed" for '<close>'.
 */
getglobalattribute :: fn(ls : ptr[mut LexState], df : lu_byte) -> Result[lu_byte, Thrown] {
    kind := getvarattribute(ls, df)?
    // Upstream: a switch on constants; an if chain here
    if kind == RDKTOCLOSE {
        return .Error(luaK_semerror(ls, "global variables cannot be to-be-closed"))
    }
    else if kind == RDKCONST {
        return .Ok(GDKCONST) // adjust kind for global variable
    }
    else {
        return .Ok(kind)
    }
}

/** Codes the check, at line, that global varname, being declared and set, is nil before. */
checkglobal :: fn(ls : ptr[mut LexState], varname #escaping : ptr[mut TString], line : i32) -> Result[void, Thrown] {
    fs := lsfs(ls)
    var : expdesc
    buildglobal(ls, varname, &var)? // create global variable in 'var'
    k := var.u.ind.keystr // index of global name in 'k'
    luaK_codecheckglobal(fs, &var, k, line)?
    return .Ok
}

/*
 ** Recursively traverse list of globals to be initalized. When
 ** going, generate table description for the global. In the end,
 ** after all indices have been generated, read list of initializing
 ** expressions. When returning, generate the assignment of the value on
 ** the stack to the corresponding table description. 'n' is the variable
 ** being handled, range [0, nvars - 1].
 */
/**
 * Compiles a global declaration's initialization from its variable n on: builds _ENV[name] for variables n to
 * nvars - 1, reads the values after '=', adjusted to nvars, then, last variable first, codes the check that each
 * global is nil before (checkglobal) and its store.
 *
 * @param nvars How many variables the declaration names (1 or more).
 * @param firstidx The first variable's compiler index (getlocalvardesc's).
 * @param n The variable handled, 0 to nvars; nvars reads the values.
 * @param line The declaration's line, given to the checks.
 * @return Raises "_ENV is global when accessing variable '<name>'", "C stack overflow" for too many variables, the
 *     values' syntax errors, "too many registers (limit is 255) in ...", or a memory error.
 */
initglobal :: fn(ls : ptr[mut LexState], nvars : i32, firstidx : i32, n : i32, line : i32) -> Result[void, Thrown] {
    if n == nvars {
        // traversed all variables?
        e : expdesc
        nexps := explist(ls, &e)? // read list of expressions
        adjust_assign(ls, nvars, nexps, &e)?
    }
    else {
        // handle variable 'n'
        fs := lsfs(ls)
        var : expdesc
        varname := bit_cast[ptr[mut TString]](getlocalvardesc(fs, firstidx + n).vd.name)
        buildglobal(ls, varname, &var)? // create global variable in 'var'
        enterlevel(ls)? // control recursion depth
        initglobal(ls, nvars, firstidx, n + 1, line)?
        leavelevel(ls)
        checkglobal(ls, varname, line)?
        storevartop(fs, &var)?
    }
    return .Ok
}

/** Compiles a global declaration's names and their initialization, then activates the declarations. */
globalnames :: fn(ls : ptr[mut LexState], defkind : lu_byte) -> Result[void, Thrown] {
    fs := lsfs(ls)
    nvars : i32 = 0
    lastidx : i32 // index of last registered variable
    loop #at_least_once {
        // for each name
        vname := str_checkname(ls)?
        kind := getglobalattribute(ls, defkind)?
        lastidx = new_varkind(ls, vname, kind)?
        nvars += 1
    }
    while testnext(ls, cast[i32](','))? != 0
    if testnext(ls, cast[i32]('='))? != 0 {
        // initialization?
        initglobal(ls, nvars, lastidx - nvars + 1, 0, ls.linenumber)?
    }
    fs.nactvar = cast[i16](cast[i32](fs.nactvar) + nvars) // activate declaration
    return .Ok
}

/** Compiles a global declaration, after its 'global': names, or '*'. */
globalstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    /*
     * globalstat -> (GLOBAL) attrib '*'
     * globalstat -> (GLOBAL) attrib NAME attrib {',' NAME attrib}
     */
    fs := lsfs(ls)
    // get prefixed attribute (if any); default is regular global variable
    defkind := getglobalattribute(ls, GDKREG)?
    if testnext(ls, cast[i32]('*'))? == 0 {
        globalnames(ls, defkind)?
    }
    else {
        // use NULL as name to represent '*' entries
        new_varkind(ls, null, defkind)?
        fs.nactvar += 1 // activate declaration
    }
    return .Ok
}

/** Compiles a global function, after its 'global function', declared at line. */
globalfunc :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // globalfunc -> (GLOBAL FUNCTION) NAME body
    var : expdesc
    b : expdesc
    fs := lsfs(ls)
    fname := str_checkname(ls)?
    new_varkind(ls, fname, GDKREG)? // declare global variable
    fs.nactvar += 1 // enter its scope
    buildglobal(ls, fname, &var)?
    body(ls, &b, 0, ls.linenumber)? // compile and return closure in 'b'
    checkglobal(ls, fname, line)?
    luaK_storevar(fs, &var, &b)?
    luaK_fixline(fs, line)? // definition "happens" in the first line
    return .Ok
}

/** Compiles a global statement, from its 'global' at line. */
globalstatfunc :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // stat -> GLOBAL globalfunc | GLOBAL globalstat
    luaX_next(ls)? // skip 'global'
    if testnext(ls, TK_FUNCTION)? != 0 {
        globalfunc(ls, line)?
    }
    else {
        globalstat(ls)?
    }
    return .Ok
}

/** Compiles a function statement's name into v. @return 1 for a method (a name after ':'), else 0. */
funcname :: fn(ls : ptr[mut LexState], v : ptr[mut expdesc]) -> Result[i32, Thrown] {
    // funcname -> NAME {fieldsel} [':' NAME]
    ismethod : i32 = 0
    singlevar(ls, v)?
    loop {
        fieldsel(ls, v)?
    }
    while ls.t.token == cast[i32]('.')
    if ls.t.token == cast[i32](':') {
        ismethod = 1
        fieldsel(ls, v)?
    }
    return .Ok(ismethod)
}

/** Compiles a function statement, from its 'function' at line. */
funcstat :: fn(ls : ptr[mut LexState], line : i32) -> Result[void, Thrown] {
    // funcstat -> FUNCTION funcname body
    v : expdesc
    b : expdesc
    luaX_next(ls)? // skip FUNCTION
    ismethod := funcname(ls, &v)?
    check_readonly(ls, &v)?
    body(ls, &b, ismethod, line)?
    luaK_storevar(lsfs(ls), &v, &b)?
    luaK_fixline(lsfs(ls), line)? // definition "happens" in the first line
    return .Ok
}

/** Compiles a call or an assignment statement; raises "syntax error" for another expression. */
exprstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    // stat -> func | assignment
    fs := lsfs(ls)
    vv : expdesc // Upstream: v.v, beside v here (LHS_assign)
    v := LHS_assign.{prev = null, v = &vv}
    suffixedexp(ls, v.v)?
    if ls.t.token == cast[i32]('=') || ls.t.token == cast[i32](',') {
        // stat -> assignment ?
        restassign(ls, &v, 1)?
    }
    else {
        // stat -> func
        check_condition(ls, v.v.k == .VCALL, "syntax error")?
        inst := getinstruction(fs, v.v)
        SETARG_C(inst, 1) // call statement uses no results
    }
    return .Ok
}

/** Compiles a return statement, after its 'return'. */
retstat :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    // stat -> RETURN [explist] [';']
    fs := lsfs(ls)
    e : expdesc
    nret : i32 // number of values being returned
    first := cast[i32](luaY_nvarstack(fs)) // first slot to be returned
    if block_follow(ls, 1) != 0 || ls.t.token == cast[i32](';') {
        nret = 0 // return no values
    }
    else {
        nret = explist(ls, &e)? // optional return values
        if hasmultret(e.k) {
            luaK_setmultret(fs, &e)?
            if e.k == .VCALL && nret == 1 && bit_cast[ptr[mut BlockCnt]](fs.bl).insidetbc == 0 {
                // tail call?
                SET_OPCODE(getinstruction(fs, &e), .OP_TAILCALL)
                lua_assert(GETARG_A(getinstruction(fs, &e)^) == cast[i32](luaY_nvarstack(fs)))
            }
            nret = LUA_MULTRET // return all values
        }
        else {
            if nret == 1 {
                // only one single value?
                first = luaK_exp2anyreg(fs, &e)? // can use original slot
            }
            else {
                // values must go to the top of the stack
                luaK_exp2nextreg(fs, &e)?
                lua_assert(nret == cast[i32](fs.freereg) - first)
            }
        }
    }
    luaK_ret(fs, first, nret)?
    testnext(ls, cast[i32](';'))? // skip optional semicolon
    return .Ok
}

/** Compiles a statement, any of them, and frees the registers it took. */
statement :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    line := ls.linenumber // may be needed for error messages
    enterlevel(ls)?
    // Upstream: a switch on TK_ constants; an if chain here
    token := ls.t.token
    if token == cast[i32](';') {
        // stat -> ';' (empty statement)
        luaX_next(ls)? // skip ';'
    }
    else if token == TK_IF {
        // stat -> ifstat
        ifstat(ls, line)?
    }
    else if token == TK_WHILE {
        // stat -> whilestat
        whilestat(ls, line)?
    }
    else if token == TK_DO {
        // stat -> DO block END
        luaX_next(ls)? // skip DO
        block(ls)?
        check_match(ls, TK_END, TK_DO, line)?
    }
    else if token == TK_FOR {
        // stat -> forstat
        forstat(ls, line)?
    }
    else if token == TK_REPEAT {
        // stat -> repeatstat
        repeatstat(ls, line)?
    }
    else if token == TK_FUNCTION {
        // stat -> funcstat
        funcstat(ls, line)?
    }
    else if token == TK_LOCAL {
        // stat -> localstat
        luaX_next(ls)? // skip LOCAL
        if testnext(ls, TK_FUNCTION)? != 0 {
            // local function?
            localfunc(ls)?
        }
        else {
            localstat(ls)?
        }
    }
    else if token == TK_GLOBAL {
        // stat -> globalstatfunc
        globalstatfunc(ls, line)?
    }
    else if token == TK_DBCOLON {
        // stat -> label
        luaX_next(ls)? // skip double colon
        labelstat(ls, str_checkname(ls)?, line)?
    }
    else if token == TK_RETURN {
        // stat -> retstat
        luaX_next(ls)? // skip RETURN
        retstat(ls)?
    }
    else if token == TK_BREAK {
        // stat -> breakstat
        breakstat(ls, line)?
    }
    else if token == TK_GOTO {
        // stat -> 'goto' NAME
        luaX_next(ls)? // skip 'goto'
        gotostat(ls, line)?
    }
    else {
        isglobal := false
        if LUA_COMPAT_GLOBAL != 0 && token == TK_NAME {
            /*
             * compatibility code to parse global keyword when "global"
             * is not reserved
             */
            if eqstr(ls.t.seminfo.ts, ls.glbn) {
                // current = "global"?
                lk := luaX_lookahead(ls)?
                if lk == cast[i32]('<') || lk == TK_NAME || lk == cast[i32]('*') || lk == TK_FUNCTION {
                    /*
                     * 'global <attrib>' or 'global name' or 'global *' or
                     * 'global function'
                     */
                    globalstatfunc(ls, line)?
                    isglobal = true
                }
            } // else...
        }
        // FALLTHROUGH
        if !isglobal {
            // stat -> func | assignment
            exprstat(ls)?
        }
    }
    fs := lsfs(ls)
    lua_assert(fsproto(fs).maxstacksize >= fs.freereg && fs.freereg >= luaY_nvarstack(fs))
    fs.freereg = luaY_nvarstack(fs) // free registers
    leavelevel(ls)
    return .Ok
}

/* }====================================================================== */

/* }====================================================================== */

/*
 ** compiles the main function, which is a regular vararg function with an
 ** upvalue named LUA_ENV
 */
/**
 * Compiles the whole chunk as the main function: fs, its f set already, is opened as a vararg function with one
 * upvalue, _ENV, in the stack at index 0; the first token is read, then statements up to the end of the text, and the
 * function closed.
 *
 * @return Raises any syntax error of the chunk (LUA_ERRSYNTAX, "<eof> expected" when a statement can't follow), "C
 *     stack overflow", a limit's runtime error, or a memory error.
 */
mainfunc :: fn(ls : ptr[mut LexState], fs #escaping : ptr[mut FuncState]) -> Result[void, Thrown] {
    bl := newblockcnt(ls)?
    defer releaseblockcnt(ls, bl)
    open_func(ls, fs, bl)?
    setvararg(fs)? // main function is always vararg
    env := allocupvalue(fs)? // ...set environment upvalue
    env.instack = 1
    env.idx = 0
    env.kind = VDKREG
    env.name = ls.envn
    luaC_objbarrier(lsL(ls), obj2gco(fsproto(fs)), obj2gco(bit_cast[ptr[mut TString]](env.name)))
    luaX_next(ls)? // read first token
    statlist(ls)? // parse main body
    check(ls, TK_EOS)?
    close_func(ls)?
    return .Ok
}

/**
 * Compiles the text chunk z holds, its first character firstchar read already, into a new closure, anchored in
 * anchor.
 *
 * Upstream: the LexState and the main FuncState are on the heap (README, Parser Frames), and free when it returns.
 *
 * @param buff The parse's token buffer, kept by the caller (f_parser's SParser).
 * @param dyd The parse's Dyndata, kept by the caller too.
 * @param name The chunk's name, made its source whole, a '\0' in it included.
 * @return The main function's closure, with no upvalues set. Raises LUA_ERRSYNTAX with the message on the stack's
 *     top, "C stack overflow" nested too deep, or a memory error.
 */
luaY_parser :: fn(
    L : ptr[mut lua_State],
    z #escaping : ptr[mut ZIO],
    anchor #escaping : ptr[mut Table],
    buff #escaping : ptr[mut Mbuffer],
    dyd #escaping : ptr[mut Dyndata],
    name : string,
    firstchar : i32
) -> Result[ptr[mut LClosure], Thrown] {
    /*
     * Upstream: the LexState and FuncState are locals, so the closure is the first thing made; here they're on the
     * heap and made first, so a memory error can come before any closure exists (nothing to anchor or free then).
     */
    lexstate := luaM_new(L, LexState)?
    defer luaM_free(L, lexstate)
    lexstate.h = anchor // table for scanner
    // Upstream: set here, not only by luaX_setinput, since newfuncstate reads them
    lexstate.L = cast[ptr[mut lua_State]](onheap(L))
    lexstate.buff = buff
    lexstate.dyd = dyd
    funcstate := newfuncstate(lexstate)?
    defer releasefuncstate(lexstate, funcstate)
    cl := luaF_newLclosure(L, 1)? // create main closure
    luaD_anchorobj(L, anchor, obj2gco(cl))? // anchor it in scanner table
    f := luaF_newproto(L)?
    cl.p = f
    funcstate.f = f
    luaC_objbarrier(L, obj2gco(cl), obj2gco(f))
    /*
     * Upstream: name is a C string, so a '\0' in it ends the source; here it's kept whole. lua_load (L3), where the
     * name comes in as a C string, cuts it there (lparser_tests' keeps_a_nul_in_the_chunk_name).
     */
    source := luaS_new(L, name)? // create and anchor TString
    f.source = source
    luaC_objbarrier(L, obj2gco(f), obj2gco(source))
    dyd.actvar.n = 0
    dyd.gt.n = 0
    dyd.label.n = 0
    luaX_setinput(L, lexstate, z, source, firstchar)?
    mainfunc(lexstate, funcstate)?
    lua_assert(funcstate.prev is_none && funcstate.nups == 1 && lexstate.fs is_none)
    // all scopes should be correctly finished
    lua_assert(dyd.actvar.n == 0 && dyd.gt.n == 0 && dyd.label.n == 0)
    return .Ok(cl)
}
