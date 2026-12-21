package lua

import runtime from "base:runtime"

/*
 * lobject.h, lstate.h and llimits.h's types and macros, which every file uses, from Lua 5.5.1, translated to Hemera
 * (README.md). Under LICENSE.txt, as upstream is.
 *
 * Where the port's types differ from upstream's (README, Types):
 * - A stack slot is an index into L.stack (StkId is a u32), not a pointer, so a reallocation of the stack moves
 *   nothing: savestack, restorestack and the StkIdRel offsets are identities. L.stack is a view of the stack's slots;
 *   upstream's L->stack.p is index 0. s2v takes L.
 * - A saved pc is an index into the proto's code (CallInfo.u.l.savedpc).
 * - A proto's arrays and a table's node array are views, whose count always equals the size field upstream keeps
 *   beside them (sizek, sizecode... and sizenode); luaM_'s vector functions set both.
 * - A string's bytes are TString.contents, a view, for short strings too (upstream keeps those inline, at contents'
 *   own address): it covers the length, without the '\0' after it.
 * - global_State's allocator is a runtime.Allocator, in place of frealloc and ud, and memlimit caps its bytes.
 * - The function values upstream lets be NULL (hook, panic, warnf, a continuation) are optional.
 */

/*
 ** Union of all Lua values
 */
Value :: struct #union {
    gc : ptr[mut GCObject]?, // collectable objects
    p  : rawptr, // light userdata
    f  : lua_CFunction, // light C functions
    i  : lua_Integer, // integer numbers
    n  : lua_Number, // float numbers
    // not used, but may avoid warnings for uninitialized value
    ub : lu_byte,
}

/*
 ** Tagged Values. This is the basic representation of values in Lua:
 ** an actual value plus a tag with its type.
 */
TValue :: struct {
    value_ : Value,
    tt_ : lu_byte,
}

StackValue_tbclist :: struct {
    value_ : Value,
    tt_ : lu_byte,
    delta : u16,
}

/*
 ** Entries in a Lua stack. Field 'tbclist' forms a list of all
 ** to-be-closed variables active in this stack. Dummy entries are
 ** used when the distance between two tbc variables does not fit
 ** in an unsigned short. They are represented by delta==0, and
 ** their real delta is always the maximum value that fits in
 ** that field.
 */
StackValue :: struct #union {
    val : TValue,
    tbclist : StackValue_tbclist,
}

/*
 ** When reallocating the stack, change all pointers to the stack into
 ** proper offsets.
 */

/** Upstream's StkIdRel: a stack slot that survives a reallocation of the stack, which an index always does. */
StkIdRel :: struct {
    // Upstream: StkId p, the actual pointer, or ptrdiff_t offset while the stack is being reallocated; an index here
    p : StkId,
}

/* Common type for all collectable objects */
GCObject :: struct {
    next : ptr[mut GCObject]?,
    tt : lu_byte,
    marked : lu_byte,
}

TString_u :: struct #union {
    lnglen : usize, // length for long strings
    hnext : ptr[mut TString]?, // linked list for hash table
}

/*
 ** Header for a string value.
 */
TString :: struct {
    next   : ptr[mut GCObject]?,
    tt     : lu_byte,
    marked : lu_byte,
    extra  : lu_byte, // reserved words for short strings; "has hash" for longs
    shrlen : ls_byte, // length for short strings, negative for long strings
    hash   : u32,
    u      : TString_u,
    /*
     * pointer to content in long strings
     * Upstream: char *contents, or a short string's bytes inline at its address; a view of the bytes here, always
     */
    contents : mut u8[],
    falloc : lua_Alloc?, // deallocation function for external strings
    ud : rawptr, // user data for external strings
}

/* Ensures that addresses after this type are always fully aligned. */
UValue :: struct #union {
    uv : TValue,
    // Upstream: LUAI_MAXALIGN, which ensures maximum alignment for udata bytes
    u : f64,
    s : rawptr,
    l : i64,
}

/*
 ** Header for userdata with user values;
 ** memory area follows the end of this structure.
 */
Udata :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    nuvalue   : u16, // number of user values
    len       : usize, // number of bytes
    metatable : ptr[mut Table]?,
    gclist    : ptr[mut GCObject]?,
    // Upstream: UValue uv[1], the user values, in the room after the header: udata_uv
}

Udata0_bindata :: struct #union {
    u : f64,
    s : rawptr,
    l : i64,
}

/*
 ** Header for userdata with no user values. These userdata do not need
 ** to be gray during GC, and therefore do not need a 'gclist' field.
 ** To simplify, the code always use 'Udata' for both kinds of userdata,
 ** making sure it never accesses 'gclist' on userdata with no user values.
 ** This structure here is used only to compute the correct size for
 ** this representation. (The 'bindata' field in its end ensures correct
 ** alignment for binary data following this header.)
 */
Udata0 :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    nuvalue   : u16, // number of user values
    len       : usize, // number of bytes
    metatable : ptr[mut Table]?,
    bindata   : Udata0_bindata,
}

/*
 ** Description of an upvalue for function prototypes
 */
Upvaldesc :: struct {
    name    : ptr[mut TString]?, // upvalue name (for debug information)
    instack : lu_byte, // whether it is in stack (register)
    idx     : lu_byte, // index of upvalue (in stack or in outer function's list)
    kind    : lu_byte, // kind of corresponding variable
}

/*
 ** Description of a local variable for function prototypes
 ** (used for debug information)
 */
LocVar :: struct {
    varname : ptr[mut TString]?,
    startpc : i32, // first point where variable is active
    endpc : i32, // first point where variable is dead
}

/*
 ** Associates the absolute line source for a given instruction ('pc').
 ** The array 'lineinfo' gives, for each instruction, the difference in
 ** lines from the previous instruction. When that difference does not
 ** fit into a byte, Lua saves the absolute line for that instruction.
 ** (Lua also saves the absolute line periodically, to speed up the
 ** computation of a line number: we can use binary search in the
 ** absolute-line array, but we must traverse the 'lineinfo' array
 ** linearly to compute a line.)
 */
AbsLineInfo :: struct {
    pc : i32,
    line : i32,
}

/*
 ** Function Prototypes
 */
Proto :: struct {
    next            : ptr[mut GCObject]?,
    tt              : lu_byte,
    marked          : lu_byte,
    numparams       : lu_byte, // number of fixed (named) parameters
    flag            : lu_byte,
    maxstacksize    : lu_byte, // number of registers needed by this function
    sizeupvalues    : i32, // size of 'upvalues'
    sizek           : i32, // size of 'k'
    sizecode        : i32,
    sizelineinfo    : i32,
    sizep           : i32, // size of 'p'
    sizelocvars     : i32,
    sizeabslineinfo : i32, // size of 'abslineinfo'
    linedefined     : i32, // debug information
    lastlinedefined : i32, // debug information
    // Upstream: pointers; views here, each with the count its size field above says
    k           : mut TValue[], // constants used by the function
    code        : mut Instruction[], // opcodes
    p           : mut Optional[ptr[mut Proto]][], // functions defined inside the function
    upvalues    : mut Upvaldesc[], // upvalue information
    lineinfo    : mut ls_byte[], // information about source lines (debug information)
    abslineinfo : mut AbsLineInfo[], // idem
    locvars     : mut LocVar[], // information about local variables (debug information)
    source      : ptr[mut TString]?, // used for debug information
    gclist      : ptr[mut GCObject]?,
}

UpVal_v :: struct #union {
    /*
     * An open upvalue's slot in its thread's stack, or a closed one's own u.value; never null once made. An open one's
     * moves with the stack: luaD_reallocstack sets it again from u.open.level (lfunc.hsc, uplevel)
     */
    p : ptr[mut TValue]?, // points to stack or to its own value
    /*
     * used while the stack is being reallocated
     * Upstream: where relstack keeps p while the stack moves; unused here, u.open.level being kept always
     */
    offset : int,
}

// (when open)
UpVal_u_open :: struct {
    next : ptr[mut UpVal]?, // linked list
    previous : ptr[mut Optional[ptr[mut UpVal]]]?,
    // Upstream: an addition, the stack slot v.p points to while open, which upstream computes from v.p (uplevel)
    level : StkId,
}

UpVal_u :: struct #union {
    open : UpVal_u_open,
    value : TValue, // the value (when closed)
}

/*
 ** Upvalues for Lua closures
 */
// Upstream: u.open.level makes UpVal 48 bytes against upstream's 40; the collector's byte totals differ per upvalue
UpVal :: struct {
    next   : ptr[mut GCObject]?,
    tt     : lu_byte,
    marked : lu_byte,
    v      : UpVal_v,
    u      : UpVal_u,
}

CClosure :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    nupvalues : lu_byte,
    gclist    : ptr[mut GCObject]?,
    f         : lua_CFunction,
    // Upstream: TValue upvalue[1], the list of upvalues, in the room after the header: cclosure_upvalue
}

LClosure :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    nupvalues : lu_byte,
    gclist    : ptr[mut GCObject]?,
    p         : ptr[mut Proto]?,
    // Upstream: UpVal *upvals[1], the list of upvalues, in the room after the header: lclosure_upvals
}

Closure :: struct #union {
    c : CClosure,
    l : LClosure,
}

NodeKey :: struct {
    // fields for value
    value_  : Value,
    tt_     : lu_byte,
    key_tt  : lu_byte, // key type
    next    : i32, // for chaining
    key_val : Value, // key value
}

/*
 ** Nodes for Hash tables: A pack of two TValue's (key-value pairs)
 ** plus a 'next' field to link colliding entries. The distribution
 ** of the key's fields ('key_tt' and 'key_val') not forming a proper
 ** 'TValue' allows for a smaller size for 'Node' both in 4-byte
 ** and 8-byte alignments.
 */
Node :: struct #union {
    u : NodeKey,
    i_val : TValue, // direct access to node's value as a proper 'TValue'
}

Table :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    flags     : lu_byte, // 1<<p means tagmethod(p) is not present
    lsizenode : lu_byte, // log2 of number of slots of 'node' array
    asize     : u32, // number of slots in 'array' array
    /*
     * array part
     * Upstream's Value *array: between the values, laid out backwards before it, and the tags after it (ltable.h)
     */
    array : rawptr,
    // Upstream: Node *node; a view here, sizenode(t) nodes, or global_State's dummynode
    node : mut Node[],
    metatable : ptr[mut Table]?,
    gclist : ptr[mut GCObject]?,
}

stringtable :: struct {
    /*
     * array of buckets (linked lists of strings)
     * Upstream: TString **hash; a view here, of size buckets
     */
    hash : mut Optional[ptr[mut TString]][],
    nuse : i32, // number of elements
    size : i32, // number of buckets
}

// only for Lua functions
CallInfo_u_l :: struct {
    // Upstream: const Instruction *; the index in the proto's code of the next instruction
    savedpc : u32,
    trap : i32, // function is tracing lines/counts
    nextraargs : i32, // # of extra arguments in vararg functions
}

// only for C functions
CallInfo_u_c :: struct {
    k : lua_KFunction?, // continuation in case of yields
    old_errfunc : int,
    ctx : lua_KContext, // context info. in case of yields
}

CallInfo_u :: struct #union {
    l : CallInfo_u_l,
    c : CallInfo_u_c,
}

CallInfo_u2 :: struct #union {
    funcidx : i32, // called-function index
    nyield : i32, // number of values yielded
    nres : i32, // number of values returned
}

/*
 ** Information about a call.
 ** About union 'u':
 ** - field 'l' is used only for Lua functions;
 ** - field 'c' is used only for C functions.
 ** About union 'u2':
 ** - field 'funcidx' is used only by C functions while doing a
 ** protected call;
 ** - field 'nyield' is used only while a function is "doing" an
 ** yield (from the yield until the next resume);
 ** - field 'nres' is used only while closing tbc variables when
 ** returning from a function;
 */
CallInfo :: struct {
    func       : StkIdRel, // function index in the stack
    top        : StkIdRel, // top for this function
    previous   : ptr[mut CallInfo]?, // dynamic call link
    next       : ptr[mut CallInfo]?,
    u          : CallInfo_u,
    u2         : CallInfo_u2,
    callstatus : l_uint32,
}

// info about transferred values (for call/return hooks)
lua_State_transferinfo :: struct {
    ftransfer : i32, // offset of first value transferred
    ntransfer : i32, // number of values transferred
}

/*
 ** 'per thread' state
 */
lua_State :: struct {
    next       : ptr[mut GCObject]?,
    tt         : lu_byte,
    marked     : lu_byte,
    allowhook  : lu_byte,
    status     : TStatus,
    top        : StkIdRel, // first free slot in the stack
    l_G        : ptr[mut global_State]?,
    ci         : ptr[mut CallInfo]?, // call info for current function
    stack_last : StkIdRel, // end of stack (last element + 1)
    /*
     * stack base
     * Upstream: StkIdRel stack, the first slot; the slots themselves here, upstream's stack.p being index 0
     */
    stack     : mut StackValue[],
    openupval : ptr[mut UpVal]?, // list of open upvalues in this stack
    tbclist   : StkIdRel, // list of to-be-closed variables
    gclist    : ptr[mut GCObject]?,
    twups     : ptr[mut lua_State]?, // list of threads with open upvalues
    /*
     * current error recover point
     * Upstream: lua_longjmp *errorJmp, a chain on the C stack; how many protected calls are running, and the status
     * the innermost one reads (luaD_rawrunprotected); throwbase is set while a raise goes to the outermost one
     * (luaD_throwbaselevel), which every inner one passes on
     */
    nerrorJmp     : i32,
    errorstatus   : TStatus,
    throwbase     : bool,
    base_ci       : CallInfo, // CallInfo for first level (C host)
    hook          : lua_Hook?,
    errfunc       : int, // current error handling function (stack index)
    nCcalls       : l_uint32, // number of nested non-yieldable or C calls
    oldpc         : i32, // last pc traced
    nci           : i32, // number of items in 'ci' list
    basehookcount : i32,
    hookcount     : i32,
    hookmask      : i32,
    transferinfo  : lua_State_transferinfo,
}

/*
 ** thread state + extra space
 */
LX :: struct {
    extra_ : lu_byte[LUA_EXTRASPACE],
    l : lua_State,
}

/*
 ** 'global state', shared by all threads of this state
 */
global_State :: struct {
    /*
     * function to reallocate memory; auxiliary data to 'frealloc'
     * Upstream: lua_Alloc frealloc and void *ud
     */
    allocator : runtime.Allocator,
    // Upstream: an addition, the most bytes the state may hold (capbytes), or 0 for no limit (README, Memory)
    memlimit : l_mem,
    /*
     * Upstream: plan 9.5, an addition: the steps whatever runs in this state may still take (lua_setbudget: hooked
     * threads' instructions, library steps, bytes allocated), or LUA_NOBUDGET (negative) for no limit, as every state
     * starts; 0 is exhausted. One count for all the state's threads, so a coroutine's work is charged to the budget of
     * the code that resumed it
     */
    budget : i64,
    /*
     * Upstream: plan 9.5, an addition: the bytes allocated (callfrealloc) since the budget was last charged for them,
     * fewer than LUAI_BUDGETBYTES; counted only while there's a budget
     */
    budgetbytes : usize,
    /*
     * Upstream: plan 9.5, an addition: while the budget is at or under it, every instruction of a thread with a count
     * hook is a count event (luaG_traceexec), so the hook runs on whichever thread is running; negative for none
     * (lua_setbudgetmark)
     */
    budgetmark : i64,
    // Upstream: an addition for lua_host, the host's pointer for the whole state (lua_sethostdata), null at first
    hostdata : rawptr,
    /*
     * Upstream: an addition, the bytes held through l_stateallocf (lauxlib's buffer boxes, and the external strings
     * luaL_pushresult makes of them), which the collector doesn't count; the cap counts them (capbytes), pacing doesn't
     */
    allocfbytes  : l_mem,
    GCtotalbytes : l_mem, // number of bytes currently allocated + debt
    GCdebt       : l_mem, // bytes counted but not yet allocated
    GCmarked     : l_mem, // number of objects marked in a GC cycle
    GCmajorminor : l_mem, // auxiliary counter to control major-minor shifts
    strt         : stringtable, // hash table for strings
    l_registry   : TValue,
    nilvalue     : TValue, // a nil value
    seed         : u32, // randomized seed for hashes
    gcparams     : lu_byte[LUA_GCPN],
    currentwhite : lu_byte,
    gcstate      : lu_byte, // state of garbage collector
    gckind       : lu_byte, // kind of GC running
    gcstopem     : lu_byte, // stops emergency collections
    gcstp        : lu_byte, // control whether GC is running
    gcemergency  : lu_byte, // true if this is an emergency collection
    allgc        : ptr[mut GCObject]?, // list of all collectable objects
    sweepgc      : ptr[mut Optional[ptr[mut GCObject]]]?, // current position of sweep in list
    finobj       : ptr[mut GCObject]?, // list of collectable objects with finalizers
    gray         : ptr[mut GCObject]?, // list of gray objects
    grayagain    : ptr[mut GCObject]?, // list of objects to be traversed atomically
    weak         : ptr[mut GCObject]?, // list of tables with weak values
    ephemeron    : ptr[mut GCObject]?, // list of ephemeron tables (weak keys)
    allweak      : ptr[mut GCObject]?, // list of all-weak tables
    tobefnz      : ptr[mut GCObject]?, // list of userdata to be GC
    fixedgc      : ptr[mut GCObject]?, // list of objects not to be collected
    // fields for generational collector
    survival   : ptr[mut GCObject]?, // start of objects that survived one GC cycle
    old1       : ptr[mut GCObject]?, // start of old1 objects
    reallyold  : ptr[mut GCObject]?, // objects more than one cycle old ("really old")
    firstold1  : ptr[mut GCObject]?, // first OLD1 object in the list (if any)
    finobjsur  : ptr[mut GCObject]?, // list of survival objects with finalizers
    finobjold1 : ptr[mut GCObject]?, // list of old1 objects with finalizers
    finobjrold : ptr[mut GCObject]?, // list of really old objects with finalizers
    twups      : ptr[mut lua_State]?, // list of threads with open upvalues
    panic      : lua_CFunction?, // to be called in unprotected errors
    memerrmsg  : ptr[mut TString]?, // message for memory-allocation errors
    tmname     : Optional[ptr[mut TString]][25], // array with tag-method names; TM_N of them
    mt         : Optional[ptr[mut Table]][LUA_NUMTYPES], // metatables for basic types
    strcache   : Optional[ptr[mut TString]][STRCACHE_N][STRCACHE_M], // cache for strings in API
    warnf      : lua_WarnFunction?, // warning function
    ud_warn    : rawptr, // auxiliary data to 'warnf'
    // Upstream: none; lua_writestring and its kin write through this, where upstream writes to stdout and stderr
    writef : lua_WriteFunction?,
    ud_write : rawptr, // auxiliary data to 'writef'
    // Upstream: none; debug.debug reads its commands through this, where upstream reads stdin
    readf : lua_ReadFunction?,
    ud_read : rawptr, // auxiliary data to 'readf'
    // Upstream: none; package's searchers and paths ask the host through these, where upstream asks the C library
    packagef : lua_PackageFunctions,
    ud_package : rawptr, // auxiliary data to 'packagef'
    // Upstream: none; linit's openers of io and os, which are the host's (luaL_setoslibs)
    openio : lua_CFunction?,
    openos : lua_CFunction?,
    // Upstream: ltable.c's static dummynode_, the node array of every table with no hash part
    dummynode : Node[1],
    mainth : LX, // main thread of this state
}

/*
 ** Union of all collectable objects
 ** ISO C99, 6.5.2.3 p.5:
 ** "if a union contains several structures that share a common initial
 ** sequence [...], and if the union object currently contains one
 ** of these structures, it is permitted to inspect the common initial
 ** part of any of them anywhere that a declaration of the complete type
 ** of the union is visible."
 */
GCUnion :: struct #union {
    gc  : GCObject, // common header
    ts  : TString,
    u   : Udata,
    cl  : Closure,
    h   : Table,
    p   : Proto,
    th  : lua_State, // thread
    upv : UpVal,
}

l_mem :: alias int

lu_mem :: alias usize

lu_byte :: alias u8

ls_byte :: alias i8

TStatus :: alias lu_byte

l_uacNumber :: alias f64

l_uacInt :: alias i64

voidf :: alias fn()

l_uint32 :: alias u32

/** Upstream's StkId, a pointer to a stack slot: the slot's index in L.stack here (README, Types). */
StkId :: alias u32

Instruction :: alias l_uint32

// lobject.h's constants
LSTRREG    :: -1
LSTRFIX    :: -2
LSTRMEM    :: -3
PF_VAHID   :: 1
PF_VATAB   :: 2
PF_FIXED   :: 4
UTF8BUFFSZ :: 8

// lstate.h's constants
EXTRA_STACK :: 5
STRCACHE_N : u32 : #run (if LUA_TESTS { 23 } else { 53 }) // ltests.h: 23
STRCACHE_M : u32 : #run (if LUA_TESTS { 5 } else { 2 }) // ltests.h: 5
KGC_INC       :: 0
KGC_GENMINOR  :: 1
KGC_GENMAJOR  :: 2
MAXRESULTS    :: 250
CIST_NRESULTS :: 0xff
CIST_CCMT     :: 8
CIST_RECST    :: 12

/*
 * -------------------------------------------------------------------------------------------------
 * llimits.h
 */

/*
 * upstream's cast_int, cast_byte, cast_num and the other cast_ macros are written as Hemera casts where they're used.
 * l_likely(c)/l_unlikely(c) are intrinsics.likely(c)/intrinsics.unlikely(c) where they matter, in the VM's dispatch
 * loop, calls and returns, and their condition alone elsewhere. They aren't functions here, as a hint only counts in
 * the function it's written in. check_exp(c, e) is lua_assert(c) before e.
 */

/** The largest l_mem. */
MAX_LMEM : l_mem : 0x7FFF_FFFF_FFFF_FFFF

/** The largest size_t. */
MAX_SIZET : usize : 0xFFFF_FFFF_FFFF_FFFF

/** The largest size an object may have: the smaller of MAX_SIZET and LUA_MAXINTEGER. */
MAX_SIZE : usize : 0x7FFF_FFFF_FFFF_FFFF

/** Whether x is a power of two, or 0. */
ispow2 :: fn(x : usize) -> bool {
    return (x & (x - 1)) == 0
}

/*
 * llimits.h's lua_writestring, lua_writeline and lua_writestringerror write to C's stdout and stderr. The package
 * reaches no files (it is at the Allocating tier), so they write through the state's lua_WriteFunction, which
 * lua_setwritef sets: the standalone interpreter and os_lib give one writing to the process's streams, tests one
 * that keeps what's written. With none set, what's written is dropped.
 */

/** Writes s where print's output goes (lua_writestring): the state's write function, toerror false. */
lua_writestring :: fn(L : ptr[lua_State], s : string) {
    g := G(L)
    wf := g.writef or_return void
    wf(g.ud_write, s, false)
}

/** Ends a line of print's output (lua_writeline); the write function flushes as it sees fit. */
lua_writeline :: fn(L : ptr[lua_State]) {
    lua_writestring(L, "\n")
}

/**
 * Writes s where error messages go (lua_writestringerror): the state's write function, toerror true.
 *
 * Upstream: takes a printf format and one argument; callers here write the pieces in turn.
 */
lua_writestringerror :: fn(L : ptr[lua_State], s : string) {
    g := G(L)
    wf := g.writef or_return void
    wf(g.ud_write, s, true)
}

/** The low 32 bits of an address, for hashing pointers (llimits.h's point2uint). */
point2uint :: fn(p : rawptr) -> u32 {
    return cast[u32](cast[uint](p) & 0xFFFF_FFFF)
}

/**
 * Upstream's internal check: when LUAI_ASSERT is on, ends the program if c is false. Off, it costs nothing.
 *
 * @param c What upstream asserts.
 * @param location Where it's asserted; the caller's location by default.
 */
lua_assert :: fn(c : bool, location := #caller_location) {
    if LUAI_ASSERT {
        runtime.assert(c, "lua_assert", location)
    }
}

/** An integer as an unsigned one, keeping its bits (l_castS2U). */
l_castS2U :: fn(i : lua_Integer) -> lua_Unsigned {
    return cast[lua_Unsigned](i)
}

/** An unsigned integer as a signed one, keeping its bits (l_castU2S). */
l_castU2S :: fn(i : lua_Unsigned) -> lua_Integer {
    return cast[lua_Integer](i)
}

/** a + b on floats (luai_numadd). */
luai_numadd :: fn(L : ptr[mut lua_State], a : lua_Number, b : lua_Number) -> lua_Number {
    return a + b
}

/** a - b on floats (luai_numsub). */
luai_numsub :: fn(L : ptr[mut lua_State], a : lua_Number, b : lua_Number) -> lua_Number {
    return a - b
}

/** a * b on floats (luai_nummul). */
luai_nummul :: fn(L : ptr[mut lua_State], a : lua_Number, b : lua_Number) -> lua_Number {
    return a * b
}

/** a / b on floats, IEEE's: ±inf or NaN for b 0 (luai_numdiv). */
luai_numdiv :: fn(L : ptr[mut lua_State], a : lua_Number, b : lua_Number) -> lua_Number {
    return a / b
}

/** -a on floats (luai_numunm). */
luai_numunm :: fn(L : ptr[mut lua_State], a : lua_Number) -> lua_Number {
    return -a
}

/** a / b, rounded down: Lua's // on floats. */
luai_numidiv :: fn(L : ptr[mut lua_State], a : lua_Number, b : lua_Number) -> lua_Number {
    return l_floor(a / b)
}

/** a % b with the sign of b, as Lua's % on floats (llimits.h's luai_nummod); NaN when b is 0. */
luai_nummod :: fn(L : ptr[mut lua_State], a : lua_Number, b : lua_Number) -> lua_Number {
    m := l_fmod(a, b)
    if (m > 0 && b < 0) || (m < 0 && b > 0) {
        m += b
    }
    return m
}

/** a to the power b; a * a when b is 2, as upstream. */
luai_numpow :: fn(L : ptr[mut lua_State], a : lua_Number, b : lua_Number) -> lua_Number {
    return if b == 2 { a * a } else { l_pow(a, b) }
}

/** A thread status as the API gives it: an int (APIstatus). */
APIstatus :: fn(st : TStatus) -> i32 {
    return cast[i32](st)
}

/** Whether a is NaN. */
luai_numisnan :: fn(a : lua_Number) -> bool {
    return a != a
}

/**
 * n as an integer, when it's within lua_Integer's range: lua_numbertointeger. n must have no fraction (callers floor
 * or check it first).
 *
 * @param n The float.
 * @param p Where the integer goes when it fits; untouched when it doesn't.
 * @return Whether it fit.
 */
lua_numbertointeger :: fn(n : lua_Number, p : ptr[mut lua_Integer]) -> bool {
    if n >= cast[lua_Number](LUA_MININTEGER) && n < -cast[lua_Number](LUA_MININTEGER) {
        p^ = cast[lua_Integer](n)
        return true
    }
    return false
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: tags
 */

LUA_TUPVAL     :: LUA_NUMTYPES
LUA_TPROTO     :: LUA_NUMTYPES + 1
LUA_TDEADKEY   :: LUA_NUMTYPES + 2
LUA_TOTALTYPES :: LUA_TPROTO + 2

/*
 * A tag's bits (lobject.h): 0-3 the type (LUA_TNIL...), 4-5 the variant, 6 whether the value is collectable. These
 * are the variants' tags; makevariant(t, v) is t | (v << 4), and ctb(t) t | BIT_ISCOLLECTABLE.
 */
BIT_ISCOLLECTABLE  : lu_byte : 1 << 6
LUA_VNIL           : lu_byte : LUA_TNIL | (0 << 4)
LUA_VEMPTY         : lu_byte : LUA_TNIL | (1 << 4)
LUA_VABSTKEY       : lu_byte : LUA_TNIL | (2 << 4)
LUA_VNOTABLE       : lu_byte : LUA_TNIL | (3 << 4)
LUA_VFALSE         : lu_byte : LUA_TBOOLEAN | (0 << 4)
LUA_VTRUE          : lu_byte : LUA_TBOOLEAN | (1 << 4)
LUA_VTHREAD        : lu_byte : LUA_TTHREAD | (0 << 4)
LUA_VNUMINT        : lu_byte : LUA_TNUMBER | (0 << 4)
LUA_VNUMFLT        : lu_byte : LUA_TNUMBER | (1 << 4)
LUA_VSHRSTR        : lu_byte : LUA_TSTRING | (0 << 4)
LUA_VLNGSTR        : lu_byte : LUA_TSTRING | (1 << 4)
LUA_VLIGHTUSERDATA : lu_byte : LUA_TLIGHTUSERDATA | (0 << 4)
LUA_VUSERDATA      : lu_byte : LUA_TUSERDATA | (0 << 4)
LUA_VPROTO         : lu_byte : LUA_TPROTO | (0 << 4)
LUA_VUPVAL         : lu_byte : LUA_TUPVAL | (0 << 4)
LUA_VLCL           : lu_byte : LUA_TFUNCTION | (0 << 4)
LUA_VLCF           : lu_byte : LUA_TFUNCTION | (1 << 4)
LUA_VCCL           : lu_byte : LUA_TFUNCTION | (2 << 4)
LUA_VTABLE         : lu_byte : LUA_TTABLE | (0 << 4)

/** t's type, without its variant: a LUA_T constant. */
novariant :: fn(t : i32) -> i32 {
    return t & 0x0F
}

/** t's type and variant, without the collectable bit. */
withvariant :: fn(t : i32) -> i32 {
    return t & 0x3F
}

/** t, marked collectable. */
ctb :: fn(t : lu_byte) -> lu_byte {
    return t | BIT_ISCOLLECTABLE
}

/** t's variant tag: type and variant, from type t and variant v (each must fit its bits). */
makevariant :: fn(t : i32, v : i32) -> lu_byte {
    return cast[lu_byte](t | (v << 4))
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: reading a TValue's tag
 */

/** o's whole tag, collectable bit and all. */
rawtt :: fn(o : ptr[TValue]) -> lu_byte {
    return o.tt_
}

/** o's type and variant. */
ttypetag :: fn(o : ptr[TValue]) -> i32 {
    return withvariant(cast[i32](o.tt_))
}

/** o's type: a LUA_T constant. */
ttype :: fn(o : ptr[TValue]) -> i32 {
    return novariant(cast[i32](o.tt_))
}

/** Whether o's whole tag is t. */
checktag :: fn(o : ptr[TValue], t : lu_byte) -> bool {
    return o.tt_ == t
}

/** Whether o's type is t, a LUA_T constant. */
checktype :: fn(o : ptr[TValue], t : i32) -> bool {
    return ttype(o) == t
}

/** Whether o holds a collectable object. */
iscollectable :: fn(o : ptr[TValue]) -> bool {
    return (o.tt_ & BIT_ISCOLLECTABLE) != 0
}

/** Sets o's tag, leaving its value as it is. */
settt_ :: fn(o : ptr[mut TValue], t : lu_byte) {
    o.tt_ = t
}

/** Whether o's tag matches the object it holds (upstream's righttt, for checkliveness). */
righttt :: fn(o : ptr[TValue]) -> bool {
    return cast[lu_byte](ttypetag(o)) == gcvalue(o).tt
}

/** Upstream's checkliveness: under LUAI_ASSERT, that a collectable o is the right type and not dead. */
checkliveness :: fn(L : ptr[mut lua_State]?, o : ptr[TValue]) {
    if LUAI_ASSERT && iscollectable(o) {
        lua_assert(righttt(o))
        th := L or_return void
        lua_assert(!isdead(G(th), gcvalue(o)))
    }
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: copying values, and the stack
 */

/** Copies obj2 into obj1, tag and value. */
setobj :: fn(L : ptr[mut lua_State]?, obj1 : ptr[mut TValue], obj2 : ptr[TValue]) {
    obj1.value_ = obj2.value_
    obj1.tt_ = obj2.tt_
    checkliveness(L, obj1)
    lua_assert(!isnonstrictnil(obj1))
}

/**
 * The value in stack slot o (s2v). Ends the program if o is past the stack's end, which upstream's checks before each
 * push keep from happening (`// Bounds:`).
 *
 * @param L The thread whose stack it is.
 * @param o The slot's index.
 */
s2v :: fn(L : ptr[mut lua_State], o : StkId) -> ptr[mut TValue] {
    if cast[usize](o) >= L.stack.count {
        stack_overrun()
    }
    return &L.stack[o].val
}

/** Copies stack slot o2 into stack slot o1. */
setobjs2s :: fn(L : ptr[mut lua_State], o1 : StkId, o2 : StkId) {
    setobj(L, s2v(L, o1), s2v(L, o2))
}

/** Copies a value into stack slot o1. */
setobj2s :: fn(L : ptr[mut lua_State], o1 : StkId, o2 : ptr[TValue]) {
    setobj(L, s2v(L, o1), o2)
}

/** Upstream's setobjt2t, setobj2n and setobj2t: copies into a table or a node, as setobj. */
setobjt2t :: fn(L : ptr[mut lua_State]?, obj1 : ptr[mut TValue], obj2 : ptr[TValue]) {
    setobj(L, obj1, obj2)
}

/** Copies a value into a new object (setobj2n), as setobj. */
setobj2n :: fn(L : ptr[mut lua_State]?, obj1 : ptr[mut TValue], obj2 : ptr[TValue]) {
    setobj(L, obj1, obj2)
}

/** Copies a value into a table (setobj2t), as setobj. */
setobj2t :: fn(L : ptr[mut lua_State]?, obj1 : ptr[mut TValue], obj2 : ptr[TValue]) {
    setobj(L, obj1, obj2)
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: nil, empty and booleans
 */

/** Whether o is nil, of any variant: nil, empty or an absent key. */
ttisnil :: fn(o : ptr[TValue]) -> bool {
    return checktype(o, LUA_TNIL)
}

/** Whether tag is a nil variant's. */
tagisempty :: fn(tag : lu_byte) -> bool {
    return novariant(cast[i32](tag)) == LUA_TNIL
}

/** Whether o is the plain nil. */
ttisstrictnil :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VNIL)
}

/** Makes o nil. */
setnilvalue :: fn(o : ptr[mut TValue]) {
    o.tt_ = LUA_VNIL
}

/** Makes stack slot o nil. */
setnilvalue2s :: fn(L : ptr[mut lua_State], o : StkId) {
    setnilvalue(s2v(L, o))
}

/** Whether o is the absent key, which a lookup gives when a key isn't there. */
isabstkey :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VABSTKEY)
}

/** Whether o is nil but not the plain nil: empty or absent, which must never reach Lua code. */
isnonstrictnil :: fn(o : ptr[TValue]) -> bool {
    return ttisnil(o) && !ttisstrictnil(o)
}

/** Whether o is empty: any nil, in a table's slot. */
isempty :: fn(o : ptr[TValue]) -> bool {
    return ttisnil(o)
}

/** Upstream's ABSTKEYCONSTANT: the absent key's value. */
ABSTKEYCONSTANT :: TValue.{tt_ = LUA_VABSTKEY}

/** Marks a table slot empty. */
setempty :: fn(o : ptr[mut TValue]) {
    o.tt_ = LUA_VEMPTY
}

/** Whether o is a boolean. */
ttisboolean :: fn(o : ptr[TValue]) -> bool {
    return checktype(o, LUA_TBOOLEAN)
}

/** Whether o is false. */
ttisfalse :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VFALSE)
}

/** Whether o is true. */
ttistrue :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VTRUE)
}

/** Whether o is false in a condition: false or nil. */
l_isfalse :: fn(o : ptr[TValue]) -> bool {
    return ttisfalse(o) || ttisnil(o)
}

/** Whether tag t is false in a condition. */
tagisfalse :: fn(t : lu_byte) -> bool {
    return t == LUA_VFALSE || novariant(cast[i32](t)) == LUA_TNIL
}

/** Makes o false. */
setbfvalue :: fn(o : ptr[mut TValue]) {
    o.tt_ = LUA_VFALSE
}

/** Makes o true. */
setbtvalue :: fn(o : ptr[mut TValue]) {
    o.tt_ = LUA_VTRUE
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: collectable objects
 */

/** The object o holds; o must be collectable. */
gcvalue :: fn(o : ptr[TValue]) -> ptr[mut GCObject] {
    lua_assert(iscollectable(o))
    return bit_cast[ptr[mut GCObject]](o.value_.gc)
}

/** Makes obj hold collectable object x, with x's own tag. */
setgcovalue :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut GCObject]) {
    obj.value_.gc = x
    obj.tt_ = ctb(x.tt)
}

/** Whether o is a thread. */
ttisthread :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, ctb(LUA_VTHREAD))
}

/** The thread o holds; o must be one. */
thvalue :: fn(o : ptr[TValue]) -> ptr[mut lua_State] {
    lua_assert(ttisthread(o))
    return gco2th(gcvalue(o))
}

/** Makes obj hold thread x. */
setthvalue :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut lua_State]) {
    obj.value_.gc = obj2gco(x)
    obj.tt_ = ctb(LUA_VTHREAD)
    checkliveness(L, obj)
}

/** Makes stack slot o hold thread t. */
setthvalue2s :: fn(L : ptr[mut lua_State], o : StkId, t #escaping : ptr[mut lua_State]) {
    setthvalue(L, s2v(L, o), t)
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: numbers
 */

/** Whether o is a number, integer or float. */
ttisnumber :: fn(o : ptr[TValue]) -> bool {
    return checktype(o, LUA_TNUMBER)
}

/** Whether o is a float. */
ttisfloat :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VNUMFLT)
}

/** Whether o is an integer. */
ttisinteger :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VNUMINT)
}

/** o's number as a float, converting an integer; o must be a number. */
nvalue :: fn(o : ptr[TValue]) -> lua_Number {
    lua_assert(ttisnumber(o))
    return if ttisinteger(o) { cast[lua_Number](o.value_.i) } else { o.value_.n }
}

/** o's float; o must be one. */
fltvalue :: fn(o : ptr[TValue]) -> lua_Number {
    lua_assert(ttisfloat(o))
    return o.value_.n
}

/** o's integer; o must be one. */
ivalue :: fn(o : ptr[TValue]) -> lua_Integer {
    lua_assert(ttisinteger(o))
    return o.value_.i
}

/** Makes o the float x. */
setfltvalue :: fn(o : ptr[mut TValue], x : lua_Number) {
    o.value_.n = x
    o.tt_ = LUA_VNUMFLT
}

/** Changes float o's value to x; o must be a float. */
chgfltvalue :: fn(o : ptr[mut TValue], x : lua_Number) {
    lua_assert(ttisfloat(o))
    o.value_.n = x
}

/** Makes o the integer x. */
setivalue :: fn(o : ptr[mut TValue], x : lua_Integer) {
    o.value_.i = x
    o.tt_ = LUA_VNUMINT
}

/** Changes integer o's value to x; o must be an integer. */
chgivalue :: fn(o : ptr[mut TValue], x : lua_Integer) {
    lua_assert(ttisinteger(o))
    o.value_.i = x
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: strings
 */

/** Whether o is a string, short or long. */
ttisstring :: fn(o : ptr[TValue]) -> bool {
    return checktype(o, LUA_TSTRING)
}

/** Whether o is a short string. */
ttisshrstring :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, ctb(LUA_VSHRSTR))
}

/** Whether o is a long string. */
ttislngstring :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, ctb(LUA_VLNGSTR))
}

/** The string o holds; o must be one. */
tsvalue :: fn(o : ptr[TValue]) -> ptr[mut TString] {
    lua_assert(ttisstring(o))
    return gco2ts(gcvalue(o))
}

/** Makes obj hold string x. */
setsvalue :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut TString]) {
    obj.value_.gc = obj2gco(x)
    obj.tt_ = ctb(x.tt)
    checkliveness(L, obj)
}

/** Makes stack slot o hold string s. */
setsvalue2s :: fn(L : ptr[mut lua_State], o : StkId, s #escaping : ptr[mut TString]) {
    setsvalue(L, s2v(L, o), s)
}

/** Makes a new object's obj hold string x (setsvalue2n), as setsvalue. */
setsvalue2n :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut TString]) {
    setsvalue(L, obj, x)
}

/** Whether ts is a short string. */
strisshr :: fn(ts : ptr[TString]) -> bool {
    return ts.shrlen >= 0
}

/** Whether string value o is an external long string, or a fixed one: a long string whose bytes the GC doesn't own. */
isextstr :: fn(o : ptr[TValue]) -> bool {
    return ttislngstring(o) && tsvalue(o).shrlen != LSTRREG
}

/** ts's bytes, without the '\0' after them (getstr, getshrstr, getlngstr and rawgetshrstr: one view here). */
getstr :: fn(ts : ptr[TString]) -> mut u8[] {
    return ts.contents
}

/** ts's length in bytes (tsslen). */
tsslen :: fn(ts : ptr[TString]) -> usize {
    return if strisshr(ts) { cast[usize](ts.shrlen) } else { ts.u.lnglen }
}

/** ts's bytes, and through len their count (getlstr). */
getlstr :: fn(ts : ptr[TString], len : ptr[mut usize]) -> mut u8[] {
    len^ = tsslen(ts)
    return ts.contents
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: userdata
 */

/** Whether o is a light userdata. */
ttislightuserdata :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VLIGHTUSERDATA)
}

/** Whether o is a full userdata. */
ttisfulluserdata :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, ctb(LUA_VUSERDATA))
}

/** The pointer light userdata o holds; o must be one. */
pvalue :: fn(o : ptr[TValue]) -> rawptr {
    lua_assert(ttislightuserdata(o))
    return o.value_.p
}

/** The full userdata o holds; o must be one. */
uvalue :: fn(o : ptr[TValue]) -> ptr[mut Udata] {
    lua_assert(ttisfulluserdata(o))
    return gco2u(gcvalue(o))
}

/** Makes o the light userdata x. */
setpvalue :: fn(o : ptr[mut TValue], x #escaping : rawptr) {
    o.value_.p = x
    o.tt_ = LUA_VLIGHTUSERDATA
}

/** Makes obj hold full userdata x. */
setuvalue :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut Udata]) {
    obj.value_.gc = obj2gco(x)
    obj.tt_ = ctb(LUA_VUSERDATA)
    checkliveness(L, obj)
}

/** Rounds a header's size up to the alignment of what follows it. */
header_size :: fn(size : usize, alignment : usize) -> usize {
    return (size + alignment - 1) / alignment * alignment
}

/** Where a userdata's memory starts, from the start of its header: udatamemoffset. */
udatamemoffset :: fn(nuv : i32) -> usize {
    if nuv == 0 {
        return offset_of(Udata0, bindata)
    }
    return header_size(size_of(Udata), align_of(UValue)) + size_of(UValue) * cast[usize](nuv)
}

/** A userdata's memory: its len bytes, after its user values (getudatamem). */
getudatamem :: fn(u : ptr[mut Udata]) -> mut u8[] {
    first := cast[ptr[mut u8]](cast[rawptr](u) + udatamemoffset(cast[i32](u.nuvalue)))
    return view_of(first, u.len)
}

/** The size of a userdata with nuv user values and nb bytes of memory (sizeudata). */
sizeudata :: fn(nuv : i32, nb : usize) -> usize {
    return udatamemoffset(nuv) + nb
}

/** A userdata's user values: upstream's uv[], nuvalue of them in the room after its header. */
udata_uv :: fn(u : ptr[mut Udata]) -> mut UValue[] {
    first := cast[ptr[mut UValue]](cast[rawptr](u) + header_size(size_of(Udata), align_of(UValue)))
    return view_of(first, cast[usize](u.nuvalue))
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: prototypes and closures
 */

/** Whether p takes varargs. */
isvararg :: fn(p : ptr[Proto]) -> bool {
    return (p.flag & (PF_VAHID | PF_VATAB)) != 0
}

/** Marks p as needing a vararg table. */
needvatab :: fn(p : ptr[mut Proto]) {
    p.flag |= PF_VATAB
}

/** Whether o is a function: a Lua closure, a light C function or a C closure. */
ttisfunction :: fn(o : ptr[TValue]) -> bool {
    return checktype(o, LUA_TFUNCTION)
}

/** Whether o is a Lua closure. */
ttisLclosure :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, ctb(LUA_VLCL))
}

/** Whether o is a light C function. */
ttislcf :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, LUA_VLCF)
}

/** Whether o is a C closure. */
ttisCclosure :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, ctb(LUA_VCCL))
}

/** Whether o is a closure, Lua or C. */
ttisclosure :: fn(o : ptr[TValue]) -> bool {
    return ttisLclosure(o) || ttisCclosure(o)
}

/** Whether o is a Lua function. */
isLfunction :: fn(o : ptr[TValue]) -> bool {
    return ttisLclosure(o)
}

/** The closure o holds; o must be one. */
clvalue :: fn(o : ptr[TValue]) -> ptr[mut Closure] {
    lua_assert(ttisclosure(o))
    return gco2cl(gcvalue(o))
}

/** The Lua closure o holds; o must be one. */
clLvalue :: fn(o : ptr[TValue]) -> ptr[mut LClosure] {
    lua_assert(ttisLclosure(o))
    return gco2lcl(gcvalue(o))
}

/** The light C function o holds; o must be one. */
fvalue :: fn(o : ptr[TValue]) -> lua_CFunction {
    lua_assert(ttislcf(o))
    return o.value_.f
}

/** The C closure o holds; o must be one. */
clCvalue :: fn(o : ptr[TValue]) -> ptr[mut CClosure] {
    lua_assert(ttisCclosure(o))
    return gco2ccl(gcvalue(o))
}

/** Makes obj hold Lua closure x. */
setclLvalue :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut LClosure]) {
    obj.value_.gc = obj2gco(x)
    obj.tt_ = ctb(LUA_VLCL)
    checkliveness(L, obj)
}

/** Makes stack slot o hold Lua closure cl. */
setclLvalue2s :: fn(L : ptr[mut lua_State], o : StkId, cl #escaping : ptr[mut LClosure]) {
    setclLvalue(L, s2v(L, o), cl)
}

/** Makes o the light C function x. */
setfvalue :: fn(o : ptr[mut TValue], x : lua_CFunction) {
    o.value_.f = x
    o.tt_ = LUA_VLCF
}

/** Makes obj hold C closure x. */
setclCvalue :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut CClosure]) {
    obj.value_.gc = obj2gco(x)
    obj.tt_ = ctb(LUA_VCCL)
    checkliveness(L, obj)
}

/** The prototype of the Lua closure o holds. */
getproto :: fn(o : ptr[TValue]) -> ptr[mut Proto] {
    return bit_cast[ptr[mut Proto]](clLvalue(o).p)
}

/** A C closure's upvalues: upstream's upvalue[], nupvalues of them in the room after its header. */
cclosure_upvalue :: fn(cl : ptr[mut CClosure]) -> mut TValue[] {
    first := cast[ptr[mut TValue]](cast[rawptr](cl) + header_size(size_of(CClosure), align_of(TValue)))
    return view_of(first, cast[usize](cl.nupvalues))
}

/** A Lua closure's upvalues: upstream's upvals[], nupvalues of them in the room after its header. */
lclosure_upvals :: fn(cl : ptr[mut LClosure]) -> mut Optional[ptr[mut UpVal]][] {
    first := cast[ptr[mut Optional[ptr[mut UpVal]]]](cast[rawptr](cl)
        + header_size(size_of(LClosure), align_of(Optional[ptr[mut UpVal]])))
    return view_of(first, cast[usize](cl.nupvalues))
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.h: tables and their nodes
 */

/** Whether o is a table. */
ttistable :: fn(o : ptr[TValue]) -> bool {
    return checktag(o, ctb(LUA_VTABLE))
}

/** The table o holds; o must be one. */
hvalue :: fn(o : ptr[TValue]) -> ptr[mut Table] {
    lua_assert(ttistable(o))
    return gco2t(gcvalue(o))
}

/** Makes obj hold table x. */
sethvalue :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], x #escaping : ptr[mut Table]) {
    obj.value_.gc = obj2gco(x)
    obj.tt_ = ctb(LUA_VTABLE)
    checkliveness(L, obj)
}

/** Makes stack slot o hold table h. */
sethvalue2s :: fn(L : ptr[mut lua_State], o : StkId, h #escaping : ptr[mut Table]) {
    sethvalue(L, s2v(L, o), h)
}

/** Sets node's key to obj. */
setnodekey :: fn(node : ptr[mut Node], obj : ptr[TValue]) {
    node.u.key_val = obj.value_
    node.u.key_tt = obj.tt_
}

/** Copies node's key into obj. */
getnodekey :: fn(L : ptr[mut lua_State]?, obj : ptr[mut TValue], node : ptr[Node]) {
    obj.value_ = node.u.key_val
    obj.tt_ = node.u.key_tt
    checkliveness(L, obj)
}

/** node's key's tag. */
keytt :: fn(node : ptr[Node]) -> lu_byte {
    return node.u.key_tt
}

/** node's key's value. */
keyval :: fn(node : ptr[Node]) -> Value {
    return node.u.key_val
}

/** Whether node's key is nil: the node is free. */
keyisnil :: fn(node : ptr[Node]) -> bool {
    return node.u.key_tt == LUA_TNIL
}

/** Whether node's key is an integer. */
keyisinteger :: fn(node : ptr[Node]) -> bool {
    return node.u.key_tt == LUA_VNUMINT
}

/** node's integer key; it must be one. */
keyival :: fn(node : ptr[Node]) -> lua_Integer {
    return node.u.key_val.i
}

/** Whether node's key is a short string. */
keyisshrstr :: fn(node : ptr[Node]) -> bool {
    return node.u.key_tt == ctb(LUA_VSHRSTR)
}

/** node's string key; it must be one. */
keystrval :: fn(node : ptr[Node]) -> ptr[mut TString] {
    return gco2ts(bit_cast[ptr[mut GCObject]](node.u.key_val.gc))
}

/** Makes node's key nil. */
setnilkey :: fn(node : ptr[mut Node]) {
    node.u.key_tt = LUA_TNIL
}

/** Whether node's key is collectable. */
keyiscollectable :: fn(node : ptr[Node]) -> bool {
    return (node.u.key_tt & BIT_ISCOLLECTABLE) != 0
}

/** node's key's object; the key must be collectable. */
gckey :: fn(node : ptr[Node]) -> ptr[mut GCObject] {
    return bit_cast[ptr[mut GCObject]](node.u.key_val.gc)
}

/** node's key's object, or null when it isn't collectable. */
gckeyN :: fn(node : ptr[Node]) -> ptr[mut GCObject]? {
    return if keyiscollectable(node) { node.u.key_val.gc } else { null }
}

/** Marks node's key dead: its entry was removed, but it may still be in a traversal. */
setdeadkey :: fn(node : ptr[mut Node]) {
    node.u.key_tt = LUA_TDEADKEY
}

/** Whether node's key is dead. */
keyisdead :: fn(node : ptr[Node]) -> bool {
    return node.u.key_tt == LUA_TDEADKEY
}

/** s modulo size, which must be a power of two: an index below size (lmod). */
lmod :: fn(s : u32, size : i32) -> i32 {
    lua_assert((size & (size - 1)) == 0)
    return cast[i32](s & cast[u32](size - 1))
}

/** 2 to the x. */
twoto :: fn(x : i32) -> i32 {
    return 1 << cast[u32](x)
}

/** How many nodes t's hash part has. */
sizenode :: fn(t : ptr[Table]) -> i32 {
    return twoto(cast[i32](t.lsizenode))
}

/*
 * -------------------------------------------------------------------------------------------------
 * lstate.h
 */

/** Whether L can yield: no non-yieldable call is under it. */
yieldable :: fn(L : ptr[lua_State]) -> bool {
    return (L.nCcalls & 0xffff0000) == 0
}

/** How many C calls deep L is. */
getCcalls :: fn(L : ptr[lua_State]) -> u32 {
    return L.nCcalls & 0xffff
}

/** Counts one more non-yieldable call. */
incnny :: fn(L : ptr[mut lua_State]) {
    L.nCcalls += 0x10000
}

/** Counts one fewer non-yieldable call. */
decnny :: fn(L : ptr[mut lua_State]) {
    L.nCcalls -= 0x10000
}

/** A C call that's also non-yieldable, to add to nCcalls. */
nyci :: 0x10000 | 1

/** The stack size a new thread starts with. */
BASIC_STACK_SIZE :: 2 * LUA_MINSTACK

/** How many slots th's stack has, not counting EXTRA_STACK. */
stacksize :: fn(th : ptr[lua_State]) -> i32 {
    return cast[i32](th.stack_last.p)
}

/** The slots a stack of size slots (stacksize) is allocated with: size, then EXTRA_STACK, as upstream's. */
stackslots :: fn(size : i32) -> usize {
    lua_assert(size >= 0)
    return cast[usize](cast[u32](size)) + EXTRA_STACK
}

MAX_CCMT       : l_uint32 : 0xF << CIST_CCMT
CIST_C         : l_uint32 : 1 << (CIST_RECST + 3)
CIST_FRESH     : l_uint32 : CIST_C << 1
CIST_CLSRET    : l_uint32 : CIST_FRESH << 1
CIST_TBC       : l_uint32 : CIST_CLSRET << 1
CIST_OAH       : l_uint32 : CIST_TBC << 1
CIST_HOOKED    : l_uint32 : CIST_OAH << 1
CIST_YPCALL    : l_uint32 : CIST_HOOKED << 1
CIST_TAIL      : l_uint32 : CIST_YPCALL << 1
CIST_HOOKYIELD : l_uint32 : CIST_TAIL << 1
CIST_FIN       : l_uint32 : CIST_HOOKYIELD << 1

/** How many results a call with status cs wants, or -1 (LUA_MULTRET) for all of them. */
get_nresults :: fn(cs : l_uint32) -> i32 {
    return cast[i32](cs & CIST_NRESULTS) - 1
}

/** The status ci keeps while it recovers from an error. */
getcistrecst :: fn(ci : ptr[CallInfo]) -> i32 {
    return cast[i32]((ci.callstatus >> CIST_RECST) & 7)
}

/** Sets the status ci keeps while it recovers from an error; st must fit three bits. */
setcistrecst :: fn(ci : ptr[mut CallInfo], st : i32) {
    lua_assert((st & 7) == st)
    ci.callstatus = (ci.callstatus & ~(cast[l_uint32](7) << CIST_RECST)) | (cast[l_uint32](st) << CIST_RECST)
}

/** Whether ci is running a Lua function. */
isLua :: fn(ci : ptr[CallInfo]) -> bool {
    return (ci.callstatus & CIST_C) == 0
}

/** Whether ci is running Lua code: a Lua function, and not a hook. */
isLuacode :: fn(ci : ptr[CallInfo]) -> bool {
    return (ci.callstatus & (CIST_C | CIST_HOOKED)) == 0
}

/** Sets ci's original allowhook. */
setoah :: fn(ci : ptr[mut CallInfo], v : bool) {
    ci.callstatus = if v { ci.callstatus | CIST_OAH } else { ci.callstatus & ~CIST_OAH }
}

/** ci's original allowhook, 1 or 0. */
getoah :: fn(ci : ptr[CallInfo]) -> lu_byte {
    return if (ci.callstatus & CIST_OAH) != 0 { 1 } else { 0 }
}

/** L's global state (G); every thread has one. */
G :: fn(L : ptr[lua_State]) -> ptr[mut global_State] {
    return bit_cast[ptr[mut global_State]](L.l_G)
}

/** g's main thread. */
mainthread :: fn(g : ptr[mut global_State]) -> ptr[mut lua_State] {
    return &g.mainth.l
}

/** Whether g is fully built: its nilvalue is nil only once lua_newstate is done. */
completestate :: fn(g : ptr[global_State]) -> bool {
    return ttisnil(&g.nilvalue)
}

/*
 * Upstream's gco2ts, gco2u... check o's tag (under LUAI_ASSERT) and give the object as its own type; obj2gco gives
 * any object as a GCObject. The objects all start with CommonHeader, so these are casts.
 */

/** o as a string. */
gco2ts :: fn(o : ptr[mut GCObject]) -> ptr[mut TString] {
    lua_assert(novariant(cast[i32](o.tt)) == LUA_TSTRING)
    return cast[ptr[mut TString]](o)
}

/** o as a userdata. */
gco2u :: fn(o : ptr[mut GCObject]) -> ptr[mut Udata] {
    lua_assert(o.tt == LUA_VUSERDATA)
    return cast[ptr[mut Udata]](o)
}

/** o as a Lua closure. */
gco2lcl :: fn(o : ptr[mut GCObject]) -> ptr[mut LClosure] {
    lua_assert(o.tt == LUA_VLCL)
    return cast[ptr[mut LClosure]](o)
}

/** o as a C closure. */
gco2ccl :: fn(o : ptr[mut GCObject]) -> ptr[mut CClosure] {
    lua_assert(o.tt == LUA_VCCL)
    return cast[ptr[mut CClosure]](o)
}

/** o as a closure, Lua or C. */
gco2cl :: fn(o : ptr[mut GCObject]) -> ptr[mut Closure] {
    lua_assert(novariant(cast[i32](o.tt)) == LUA_TFUNCTION)
    return cast[ptr[mut Closure]](o)
}

/** o as a table. */
gco2t :: fn(o : ptr[mut GCObject]) -> ptr[mut Table] {
    lua_assert(o.tt == LUA_VTABLE)
    return cast[ptr[mut Table]](o)
}

/** o as a prototype. */
gco2p :: fn(o : ptr[mut GCObject]) -> ptr[mut Proto] {
    lua_assert(o.tt == LUA_VPROTO)
    return cast[ptr[mut Proto]](o)
}

/** o as a thread. */
gco2th :: fn(o : ptr[mut GCObject]) -> ptr[mut lua_State] {
    lua_assert(o.tt == LUA_VTHREAD)
    return cast[ptr[mut lua_State]](o)
}

/** o as an upvalue. */
gco2upv :: fn(o : ptr[mut GCObject]) -> ptr[mut UpVal] {
    lua_assert(o.tt == LUA_VUPVAL)
    return cast[ptr[mut UpVal]](o)
}

/** Any collectable object, which starts with CommonHeader, as a GCObject (obj2gco). */
obj2gco :: fn[T](v : ptr[mut T]) -> ptr[mut GCObject] {
    o := cast[ptr[mut GCObject]](v)
    lua_assert(novariant(cast[i32](o.tt)) >= LUA_TSTRING)
    return o
}

/** The bytes g holds now (gettotalbytes). */
gettotalbytes :: fn(g : ptr[global_State]) -> l_mem {
    return g.GCtotalbytes - g.GCdebt
}
