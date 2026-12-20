package lua

/*
 * lobject.h, lstate.h and llimits.h's types, which every file uses, from Lua 5.5.1, translated to Hemera (README.md).
 * Under LICENSE.txt, as upstream is.
 */

Value :: struct #union {
    gc : ptr[mut GCObject]?,
    p  : rawptr,
    f  : lua_CFunction,
    i  : lua_Integer,
    n  : lua_Number,
    ub : lu_byte,
}

TValue :: struct {
    value_ : Value,
    tt_ : lu_byte,
}

StackValue_tbclist :: struct {
    value_ : Value,
    tt_ : lu_byte,
    delta : u16,
}

StackValue :: struct #union {
    val : TValue,
    tbclist : StackValue_tbclist,
}

StkIdRel :: struct #union {
    p : StkId,
    offset : int,
}

GCObject :: struct {
    next : ptr[mut GCObject]?,
    tt : lu_byte,
    marked : lu_byte,
}

TString_u :: struct #union {
    lnglen : usize,
    hnext : ptr[mut TString]?,
}

TString :: struct {
    next     : ptr[mut GCObject]?,
    tt       : lu_byte,
    marked   : lu_byte,
    extra    : lu_byte,
    shrlen   : ls_byte,
    hash     : u32,
    u        : TString_u,
    contents : mut u8[],
    falloc   : lua_Alloc,
    ud       : rawptr,
}

UValue :: struct #union {
    uv : TValue,
    u  : f64,
    s  : rawptr,
    l  : i64,
}

Udata :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    nuvalue   : u16,
    len       : usize,
    metatable : ptr[mut Table]?,
    gclist    : ptr[mut GCObject]?,
    // Upstream: UValue uv[1], the room after the header (README, Types)
}

Udata0_bindata :: struct #union {
    u : f64,
    s : rawptr,
    l : i64,
}

Udata0 :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    nuvalue   : u16,
    len       : usize,
    metatable : ptr[mut Table]?,
    bindata   : Udata0_bindata,
}

Upvaldesc :: struct {
    name    : ptr[mut TString]?,
    instack : lu_byte,
    idx     : lu_byte,
    kind    : lu_byte,
}

LocVar :: struct {
    varname : ptr[mut TString]?,
    startpc : i32,
    endpc : i32,
}

AbsLineInfo :: struct {
    pc : i32,
    line : i32,
}

Proto :: struct {
    next            : ptr[mut GCObject]?,
    tt              : lu_byte,
    marked          : lu_byte,
    numparams       : lu_byte,
    flag            : lu_byte,
    maxstacksize    : lu_byte,
    sizeupvalues    : i32,
    sizek           : i32,
    sizecode        : i32,
    sizelineinfo    : i32,
    sizep           : i32,
    sizelocvars     : i32,
    sizeabslineinfo : i32,
    linedefined     : i32,
    lastlinedefined : i32,
    k               : ptr[mut TValue]?,
    code            : ptr[mut Instruction]?,
    p               : ptr[mut ptr[mut Proto]]?,
    upvalues        : ptr[mut Upvaldesc]?,
    lineinfo        : ptr[mut ls_byte]?,
    abslineinfo     : ptr[mut AbsLineInfo]?,
    locvars         : ptr[mut LocVar]?,
    source          : ptr[mut TString]?,
    gclist          : ptr[mut GCObject]?,
}

UpVal_v :: struct #union {
    p : ptr[mut TValue]?,
    offset : int,
}

UpVal_u_open :: struct {
    next : ptr[mut UpVal]?,
    previous : ptr[mut ptr[mut UpVal]]?,
}

UpVal_u :: struct #union {
    open : UpVal_u_open,
    value : TValue,
}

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
    // Upstream: TValue upvalue[1], the room after the header (README, Types)
}

LClosure :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    nupvalues : lu_byte,
    gclist    : ptr[mut GCObject]?,
    p         : ptr[mut Proto]?,
    // Upstream: UpVal * upvals[1], the room after the header (README, Types)
}

Closure :: struct #union {
    c : CClosure,
    l : LClosure,
}

NodeKey :: struct {
    value_  : Value,
    tt_     : lu_byte,
    key_tt  : lu_byte,
    next    : i32,
    key_val : Value,
}

Node :: struct #union {
    u : NodeKey,
    i_val : TValue,
}

Table :: struct {
    next      : ptr[mut GCObject]?,
    tt        : lu_byte,
    marked    : lu_byte,
    flags     : lu_byte,
    lsizenode : lu_byte,
    asize     : u32,
    array     : ptr[mut Value]?,
    node      : ptr[mut Node]?,
    metatable : ptr[mut Table]?,
    gclist    : ptr[mut GCObject]?,
}

stringtable :: struct {
    hash : ptr[mut ptr[mut TString]]?,
    nuse : i32,
    size : i32,
}

CallInfo_u_l :: struct {
    savedpc : ptr[Instruction]?,
    trap : i32,
    nextraargs : i32,
}

CallInfo_u_c :: struct {
    k : lua_KFunction,
    old_errfunc : int,
    ctx : lua_KContext,
}

CallInfo_u :: struct #union {
    l : CallInfo_u_l,
    c : CallInfo_u_c,
}

CallInfo_u2 :: struct #union {
    funcidx : i32,
    nyield : i32,
    nres : i32,
}

CallInfo :: struct {
    func       : StkIdRel,
    top        : StkIdRel,
    previous   : ptr[mut CallInfo]?,
    next       : ptr[mut CallInfo]?,
    u          : CallInfo_u,
    u2         : CallInfo_u2,
    callstatus : l_uint32,
}

lua_State_transferinfo :: struct {
    ftransfer : i32,
    ntransfer : i32,
}

lua_State :: struct {
    next          : ptr[mut GCObject]?,
    tt            : lu_byte,
    marked        : lu_byte,
    allowhook     : lu_byte,
    status        : TStatus,
    top           : StkIdRel,
    l_G           : ptr[mut global_State]?,
    ci            : ptr[mut CallInfo]?,
    stack_last    : StkIdRel,
    stack         : StkIdRel,
    openupval     : ptr[mut UpVal]?,
    tbclist       : StkIdRel,
    gclist        : ptr[mut GCObject]?,
    twups         : ptr[mut lua_State]?,
    errorJmp      : ptr[mut lua_longjmp]?,
    base_ci       : CallInfo,
    hook          : lua_Hook,
    errfunc       : int,
    nCcalls       : l_uint32,
    oldpc         : i32,
    nci           : i32,
    basehookcount : i32,
    hookcount     : i32,
    hookmask      : i32,
    transferinfo  : lua_State_transferinfo,
}

LX :: struct {
    extra_ : lu_byte[8],
    l : lua_State,
}

global_State :: struct {
    frealloc     : lua_Alloc,
    ud           : rawptr,
    GCtotalbytes : l_mem,
    GCdebt       : l_mem,
    GCmarked     : l_mem,
    GCmajorminor : l_mem,
    strt         : stringtable,
    l_registry   : TValue,
    nilvalue     : TValue,
    seed         : u32,
    gcparams     : lu_byte[6],
    currentwhite : lu_byte,
    gcstate      : lu_byte,
    gckind       : lu_byte,
    gcstopem     : lu_byte,
    gcstp        : lu_byte,
    gcemergency  : lu_byte,
    allgc        : ptr[mut GCObject]?,
    sweepgc      : ptr[mut ptr[mut GCObject]]?,
    finobj       : ptr[mut GCObject]?,
    gray         : ptr[mut GCObject]?,
    grayagain    : ptr[mut GCObject]?,
    weak         : ptr[mut GCObject]?,
    ephemeron    : ptr[mut GCObject]?,
    allweak      : ptr[mut GCObject]?,
    tobefnz      : ptr[mut GCObject]?,
    fixedgc      : ptr[mut GCObject]?,
    survival     : ptr[mut GCObject]?,
    old1         : ptr[mut GCObject]?,
    reallyold    : ptr[mut GCObject]?,
    firstold1    : ptr[mut GCObject]?,
    finobjsur    : ptr[mut GCObject]?,
    finobjold1   : ptr[mut GCObject]?,
    finobjrold   : ptr[mut GCObject]?,
    twups        : ptr[mut lua_State]?,
    panic        : lua_CFunction,
    memerrmsg    : ptr[mut TString]?,
    tmname       : Optional[ptr[mut TString]][25],
    mt           : Optional[ptr[mut Table]][9],
    strcache     : Optional[ptr[mut TString]][53][2],
    warnf        : lua_WarnFunction,
    ud_warn      : rawptr,
    mainth       : LX,
}

GCUnion :: struct #union {
    gc  : GCObject,
    ts  : TString,
    u   : Udata,
    cl  : Closure,
    h   : Table,
    p   : Proto,
    th  : lua_State,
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

StkId :: alias ptr[mut StackValue]?

Instruction :: alias l_uint32

// lobject.h's constants
LSTRREG    :: -1
LSTRFIX    :: -2
LSTRMEM    :: -3
PF_VAHID   :: 1
PF_VATAB   :: 2
PF_FIXED   :: 4
UTF8BUFFSZ :: 8

/*
 * lobject.h's macros, to port as functions or constants (README, Names):
 *
 * #define LUA_TUPVAL LUA_NUMTYPES  / * upvalues * /
 * #define LUA_TPROTO (LUA_NUMTYPES+1)  / * function prototypes * /
 * #define LUA_TDEADKEY (LUA_NUMTYPES+2)  / * removed keys in tables * /
 * #define LUA_TOTALTYPES (LUA_TPROTO + 2)
 * #define makevariant(t,v) ((t) | ((v) << 4))
 * #define TValuefields Value value_; lu_byte tt_
 * #define val_(o) ((o)->value_)
 * #define valraw(o) (val_(o))
 * #define rawtt(o) ((o)->tt_)
 * #define novariant(t) ((t) & 0x0F)
 * #define withvariant(t) ((t) & 0x3F)
 * #define ttypetag(o) withvariant(rawtt(o))
 * #define ttype(o) (novariant(rawtt(o)))
 * #define checktag(o,t) (rawtt(o) == (t))
 * #define checktype(o,t) (ttype(o) == (t))
 * #define righttt(obj) (ttypetag(obj) == gcvalue(obj)->tt)
 * #define checkliveness(L,obj) \
 * 	((void)L, lua_longassert(!iscollectable(obj) || \
 * 		(righttt(obj) && (L == NULL || !isdead(G(L),gcvalue(obj))))))
 * #define settt_(o,t) ((o)->tt_=(t))
 * #define setobj(L,obj1,obj2) \
 * 	{ TValue *io1=(obj1); const TValue *io2=(obj2); \
 *           io1->value_ = io2->value_; settt_(io1, io2->tt_); \
 * 	  checkliveness(L,io1); lua_assert(!isnonstrictnil(io1)); }
 * #define setobjs2s(L,o1,o2) setobj(L,s2v(o1),s2v(o2))
 * #define setobj2s(L,o1,o2) setobj(L,s2v(o1),o2)
 * #define setobjt2t setobj
 * #define setobj2n setobj
 * #define setobj2t setobj
 * #define s2v(o) (&(o)->val)
 * #define LUA_VNIL makevariant(LUA_TNIL, 0)
 * #define LUA_VEMPTY makevariant(LUA_TNIL, 1)
 * #define LUA_VABSTKEY makevariant(LUA_TNIL, 2)
 * #define LUA_VNOTABLE makevariant(LUA_TNIL, 3)
 * #define ttisnil(v) checktype((v), LUA_TNIL)
 * #define tagisempty(tag) (novariant(tag) == LUA_TNIL)
 * #define ttisstrictnil(o) checktag((o), LUA_VNIL)
 * #define setnilvalue(obj) settt_(obj, LUA_VNIL)
 * #define setnilvalue2s(stk) setnilvalue(s2v(stk))
 * #define isabstkey(v) checktag((v), LUA_VABSTKEY)
 * #define isnonstrictnil(v) (ttisnil(v) && !ttisstrictnil(v))
 * #define isempty(v) ttisnil(v)
 * #define ABSTKEYCONSTANT {NULL}, LUA_VABSTKEY
 * #define setempty(v) settt_(v, LUA_VEMPTY)
 * #define LUA_VFALSE makevariant(LUA_TBOOLEAN, 0)
 * #define LUA_VTRUE makevariant(LUA_TBOOLEAN, 1)
 * #define ttisboolean(o) checktype((o), LUA_TBOOLEAN)
 * #define ttisfalse(o) checktag((o), LUA_VFALSE)
 * #define ttistrue(o) checktag((o), LUA_VTRUE)
 * #define l_isfalse(o) (ttisfalse(o) || ttisnil(o))
 * #define tagisfalse(t) ((t) == LUA_VFALSE || novariant(t) == LUA_TNIL)
 * #define setbfvalue(obj) settt_(obj, LUA_VFALSE)
 * #define setbtvalue(obj) settt_(obj, LUA_VTRUE)
 * #define LUA_VTHREAD makevariant(LUA_TTHREAD, 0)
 * #define ttisthread(o) checktag((o), ctb(LUA_VTHREAD))
 * #define thvalue(o) check_exp(ttisthread(o), gco2th(val_(o).gc))
 * #define setthvalue(L,obj,x) \
 *   { TValue *io = (obj); lua_State *x_ = (x); \
 *     val_(io).gc = obj2gco(x_); settt_(io, ctb(LUA_VTHREAD)); \
 *     checkliveness(L,io); }
 * #define setthvalue2s(L,o,t) setthvalue(L,s2v(o),t)
 * #define CommonHeader struct GCObject *next; lu_byte tt; lu_byte marked
 * #define BIT_ISCOLLECTABLE (1 << 6)
 * #define iscollectable(o) (rawtt(o) & BIT_ISCOLLECTABLE)
 * #define ctb(t) ((t) | BIT_ISCOLLECTABLE)
 * #define gcvalue(o) check_exp(iscollectable(o), val_(o).gc)
 * #define gcvalueraw(v) ((v).gc)
 * #define setgcovalue(L,obj,x) \
 *   { TValue *io = (obj); GCObject *i_g=(x); \
 *     val_(io).gc = i_g; settt_(io, ctb(i_g->tt)); }
 * #define LUA_VNUMINT makevariant(LUA_TNUMBER, 0)  / * integer numbers * /
 * #define LUA_VNUMFLT makevariant(LUA_TNUMBER, 1)  / * float numbers * /
 * #define ttisnumber(o) checktype((o), LUA_TNUMBER)
 * #define ttisfloat(o) checktag((o), LUA_VNUMFLT)
 * #define ttisinteger(o) checktag((o), LUA_VNUMINT)
 * #define nvalue(o) check_exp(ttisnumber(o), \
 * 	(ttisinteger(o) ? cast_num(ivalue(o)) : fltvalue(o)))
 * #define fltvalue(o) check_exp(ttisfloat(o), val_(o).n)
 * #define ivalue(o) check_exp(ttisinteger(o), val_(o).i)
 * #define fltvalueraw(v) ((v).n)
 * #define ivalueraw(v) ((v).i)
 * #define setfltvalue(obj,x) \
 *   { TValue *io=(obj); val_(io).n=(x); settt_(io, LUA_VNUMFLT); }
 * #define chgfltvalue(obj,x) \
 *   { TValue *io=(obj); lua_assert(ttisfloat(io)); val_(io).n=(x); }
 * #define setivalue(obj,x) \
 *   { TValue *io=(obj); val_(io).i=(x); settt_(io, LUA_VNUMINT); }
 * #define chgivalue(obj,x) \
 *   { TValue *io=(obj); lua_assert(ttisinteger(io)); val_(io).i=(x); }
 * #define LUA_VSHRSTR makevariant(LUA_TSTRING, 0)  / * short strings * /
 * #define LUA_VLNGSTR makevariant(LUA_TSTRING, 1)  / * long strings * /
 * #define ttisstring(o) checktype((o), LUA_TSTRING)
 * #define ttisshrstring(o) checktag((o), ctb(LUA_VSHRSTR))
 * #define ttislngstring(o) checktag((o), ctb(LUA_VLNGSTR))
 * #define tsvalueraw(v) (gco2ts((v).gc))
 * #define tsvalue(o) check_exp(ttisstring(o), gco2ts(val_(o).gc))
 * #define setsvalue(L,obj,x) \
 *   { TValue *io = (obj); TString *x_ = (x); \
 *     val_(io).gc = obj2gco(x_); settt_(io, ctb(x_->tt)); \
 *     checkliveness(L,io); }
 * #define setsvalue2s(L,o,s) setsvalue(L,s2v(o),s)
 * #define setsvalue2n setsvalue
 * #define strisshr(ts) ((ts)->shrlen >= 0)
 * #define isextstr(ts) (ttislngstring(ts) && tsvalue(ts)->shrlen != LSTRREG)
 * #define rawgetshrstr(ts) (cast_charp(&(ts)->contents))
 * #define getshrstr(ts) check_exp(strisshr(ts), rawgetshrstr(ts))
 * #define getlngstr(ts) check_exp(!strisshr(ts), (ts)->contents)
 * #define getstr(ts) (strisshr(ts) ? rawgetshrstr(ts) : (ts)->contents)
 * #define tsslen(ts) \
 * 	(strisshr(ts) ? cast_sizet((ts)->shrlen) : (ts)->u.lnglen)
 * #define getlstr(ts, len) \
 * 	(strisshr(ts) \
 * 	? (cast_void((len) = cast_sizet((ts)->shrlen)), rawgetshrstr(ts)) \
 * 	: (cast_void((len) = (ts)->u.lnglen), (ts)->contents))
 * #define LUA_VLIGHTUSERDATA makevariant(LUA_TLIGHTUSERDATA, 0)
 * #define LUA_VUSERDATA makevariant(LUA_TUSERDATA, 0)
 * #define ttislightuserdata(o) checktag((o), LUA_VLIGHTUSERDATA)
 * #define ttisfulluserdata(o) checktag((o), ctb(LUA_VUSERDATA))
 * #define pvalue(o) check_exp(ttislightuserdata(o), val_(o).p)
 * #define uvalue(o) check_exp(ttisfulluserdata(o), gco2u(val_(o).gc))
 * #define pvalueraw(v) ((v).p)
 * #define setpvalue(obj,x) \
 *   { TValue *io=(obj); val_(io).p=(x); settt_(io, LUA_VLIGHTUSERDATA); }
 * #define setuvalue(L,obj,x) \
 *   { TValue *io = (obj); Udata *x_ = (x); \
 *     val_(io).gc = obj2gco(x_); settt_(io, ctb(LUA_VUSERDATA)); \
 *     checkliveness(L,io); }
 * #define udatamemoffset(nuv) \
 *        ((nuv) == 0 ? offsetof(Udata0, bindata)  \
 * 		   : offsetof(Udata, uv) + (sizeof(UValue) * (nuv)))
 * #define getudatamem(u) (cast_charp(u) + udatamemoffset((u)->nuvalue))
 * #define sizeudata(nuv,nb) (udatamemoffset(nuv) + (nb))
 * #define LUA_VPROTO makevariant(LUA_TPROTO, 0)
 * #define isvararg(p) ((p)->flag & (PF_VAHID | PF_VATAB))
 * #define needvatab(p) ((p)->flag |= PF_VATAB)
 * #define LUA_VUPVAL makevariant(LUA_TUPVAL, 0)
 * #define LUA_VLCL makevariant(LUA_TFUNCTION, 0)  / * Lua closure * /
 * #define LUA_VLCF makevariant(LUA_TFUNCTION, 1)  / * light C function * /
 * #define LUA_VCCL makevariant(LUA_TFUNCTION, 2)  / * C closure * /
 * #define ttisfunction(o) checktype(o, LUA_TFUNCTION)
 * #define ttisLclosure(o) checktag((o), ctb(LUA_VLCL))
 * #define ttislcf(o) checktag((o), LUA_VLCF)
 * #define ttisCclosure(o) checktag((o), ctb(LUA_VCCL))
 * #define ttisclosure(o) (ttisLclosure(o) || ttisCclosure(o))
 * #define isLfunction(o) ttisLclosure(o)
 * #define clvalue(o) check_exp(ttisclosure(o), gco2cl(val_(o).gc))
 * #define clLvalue(o) check_exp(ttisLclosure(o), gco2lcl(val_(o).gc))
 * #define fvalue(o) check_exp(ttislcf(o), val_(o).f)
 * #define clCvalue(o) check_exp(ttisCclosure(o), gco2ccl(val_(o).gc))
 * #define fvalueraw(v) ((v).f)
 * #define setclLvalue(L,obj,x) \
 *   { TValue *io = (obj); LClosure *x_ = (x); \
 *     val_(io).gc = obj2gco(x_); settt_(io, ctb(LUA_VLCL)); \
 *     checkliveness(L,io); }
 * #define setclLvalue2s(L,o,cl) setclLvalue(L,s2v(o),cl)
 * #define setfvalue(obj,x) \
 *   { TValue *io=(obj); val_(io).f=(x); settt_(io, LUA_VLCF); }
 * #define setclCvalue(L,obj,x) \
 *   { TValue *io = (obj); CClosure *x_ = (x); \
 *     val_(io).gc = obj2gco(x_); settt_(io, ctb(LUA_VCCL)); \
 *     checkliveness(L,io); }
 * #define ClosureHeader \
 * 	CommonHeader; lu_byte nupvalues; GCObject *gclist
 * #define getproto(o) (clLvalue(o)->p)
 * #define LUA_VTABLE makevariant(LUA_TTABLE, 0)
 * #define ttistable(o) checktag((o), ctb(LUA_VTABLE))
 * #define hvalue(o) check_exp(ttistable(o), gco2t(val_(o).gc))
 * #define sethvalue(L,obj,x) \
 *   { TValue *io = (obj); Table *x_ = (x); \
 *     val_(io).gc = obj2gco(x_); settt_(io, ctb(LUA_VTABLE)); \
 *     checkliveness(L,io); }
 * #define sethvalue2s(L,o,h) sethvalue(L,s2v(o),h)
 * #define setnodekey(node,obj) \
 * 	{ Node *n_=(node); const TValue *io_=(obj); \
 * 	  n_->u.key_val = io_->value_; n_->u.key_tt = io_->tt_; }
 * #define getnodekey(L,obj,node) \
 * 	{ TValue *io_=(obj); const Node *n_=(node); \
 * 	  io_->value_ = n_->u.key_val; io_->tt_ = n_->u.key_tt; \
 * 	  checkliveness(L,io_); }
 * #define keytt(node) ((node)->u.key_tt)
 * #define keyval(node) ((node)->u.key_val)
 * #define keyisnil(node) (keytt(node) == LUA_TNIL)
 * #define keyisinteger(node) (keytt(node) == LUA_VNUMINT)
 * #define keyival(node) (keyval(node).i)
 * #define keyisshrstr(node) (keytt(node) == ctb(LUA_VSHRSTR))
 * #define keystrval(node) (gco2ts(keyval(node).gc))
 * #define setnilkey(node) (keytt(node) = LUA_TNIL)
 * #define keyiscollectable(n) (keytt(n) & BIT_ISCOLLECTABLE)
 * #define gckey(n) (keyval(n).gc)
 * #define gckeyN(n) (keyiscollectable(n) ? gckey(n) : NULL)
 * #define setdeadkey(node) (keytt(node) = LUA_TDEADKEY)
 * #define keyisdead(node) (keytt(node) == LUA_TDEADKEY)
 * #define lmod(s,size) \
 * 	(check_exp((size&(size-1))==0, (cast_uint(s) & cast_uint((size)-1))))
 * #define twoto(x) (1u<<(x))
 * #define sizenode(t) (twoto((t)->lsizenode))
 * #define pushvfstring(L, argp, fmt, msg) \
 *   { va_start(argp, fmt); \
 *   msg = luaO_pushvfstring(L, fmt, argp); \
 *   va_end(argp); \
 *   if (msg == NULL) luaD_throw(L, LUA_ERRMEM);  / * only after 'va_end' * / }
 */

// lstate.h's constants
EXTRA_STACK   :: 5
STRCACHE_N    :: 53
STRCACHE_M    :: 2
KGC_INC       :: 0
KGC_GENMINOR  :: 1
KGC_GENMAJOR  :: 2
MAXRESULTS    :: 250
CIST_NRESULTS :: 0xff
CIST_CCMT     :: 8
CIST_RECST    :: 12

/*
 * lstate.h's macros, to port as functions or constants (README, Names):
 *
 * #define yieldable(L) (((L)->nCcalls & 0xffff0000) == 0)
 * #define getCcalls(L) ((L)->nCcalls & 0xffff)
 * #define incnny(L) ((L)->nCcalls += 0x10000)
 * #define decnny(L) ((L)->nCcalls -= 0x10000)
 * #define nyci (0x10000 | 1)
 * #define l_signalT sig_atomic_t
 * #define BASIC_STACK_SIZE (2*LUA_MINSTACK)
 * #define stacksize(th) cast_int((th)->stack_last.p - (th)->stack.p)
 * #define MAX_CCMT (0xfu << CIST_CCMT)
 * #define CIST_C (1u << (CIST_RECST + 3))
 * #define CIST_FRESH (cast(l_uint32, CIST_C) << 1)
 * #define CIST_CLSRET (CIST_FRESH << 1)
 * #define CIST_TBC (CIST_CLSRET << 1)
 * #define CIST_OAH (CIST_TBC << 1)
 * #define CIST_HOOKED (CIST_OAH << 1)
 * #define CIST_YPCALL (CIST_HOOKED << 1)
 * #define CIST_TAIL (CIST_YPCALL << 1)
 * #define CIST_HOOKYIELD (CIST_TAIL << 1)
 * #define CIST_FIN (CIST_HOOKYIELD << 1)
 * #define get_nresults(cs) (cast_int((cs) & CIST_NRESULTS) - 1)
 * #define getcistrecst(ci) (((ci)->callstatus >> CIST_RECST) & 7)
 * #define setcistrecst(ci,st) \
 *   check_exp(((st) & 7) == (st),   / * status must fit in three bits * /  \
 *             ((ci)->callstatus = ((ci)->callstatus & ~(7u << CIST_RECST))  \
 *                                 | (cast(l_uint32, st) << CIST_RECST)))
 * #define isLua(ci) (!((ci)->callstatus & CIST_C))
 * #define isLuacode(ci) (!((ci)->callstatus & (CIST_C | CIST_HOOKED)))
 * #define setoah(ci,v) \
 *   ((ci)->callstatus = ((v) ? (ci)->callstatus | CIST_OAH  \
 *                            : (ci)->callstatus & ~CIST_OAH))
 * #define getoah(ci) (((ci)->callstatus & CIST_OAH) ? 1 : 0)
 * #define G(L) (L->l_G)
 * #define mainthread(G) (&(G)->mainth.l)
 * #define completestate(g) ttisnil(&g->nilvalue)
 * #define gco2(v,T,o) check_exp((o)->tt == v, cast(T*, o))
 * #define gco2nv(t,T,o) check_exp(novariant((o)->tt) == t, cast(T*, o))
 * #define gco2ts(o) gco2nv(LUA_TSTRING, TString, o)
 * #define gco2u(o) gco2(LUA_VUSERDATA, Udata, o)
 * #define gco2lcl(o) (&gco2(LUA_VLCL, Closure, o)->l)
 * #define gco2ccl(o) (&gco2(LUA_VCCL, Closure, o)->c)
 * #define gco2cl(o) gco2nv(LUA_TFUNCTION, Closure, o)
 * #define gco2t(o) gco2(LUA_VTABLE, Table, o)
 * #define gco2p(o) gco2(LUA_VPROTO, Proto, o)
 * #define gco2th(o) gco2(LUA_VTHREAD, lua_State, o)
 * #define gco2upv(o) gco2(LUA_VUPVAL, UpVal, o)
 * #define obj2gco(v) \
 * 	check_exp(novariant((v)->tt) >= LUA_TSTRING, cast(GCObject*, v))
 * #define gettotalbytes(g) ((g)->GCtotalbytes - (g)->GCdebt)
 */

/*
 * llimits.h's macros, to port as functions or constants (README, Names):
 *
 * #define l_numbits(t) cast_int(sizeof(t) * CHAR_BIT)
 * #define MAX_LMEM \
 * 	cast(l_mem, (cast(lu_mem, 1) << (l_numbits(l_mem) - 1)) - 1)
 * #define APIstatus(st) cast_int(st)
 * #define MAX_SIZET ((size_t)(~(size_t)0))
 * #define MAX_SIZE (sizeof(size_t) < sizeof(lua_Integer) ? MAX_SIZET \
 * 			  : cast_sizet(LUA_MAXINTEGER))
 * #define ispow2(x) (((x) & ((x) - 1)) == 0)
 * #define LL(x) (sizeof(x)/sizeof(char) - 1)
 * #define L_P2I uintptr_t  (defined more than once, under #if)
 * #define point2uint(p) cast_uint((L_P2I)(p) & UINT_MAX)
 * #define lua_assert(c) assert(c)  (defined more than once, under #if)
 * #define assert_code(c) c  (defined more than once, under #if)
 * #define check_exp(c,e) (lua_assert(c), (e))
 * #define lua_longassert(c) assert_code((c) ? (void)0 : lua_assert(0))
 * #define UNUSED(x) ((void)(x))
 * #define cast(t, exp) ((t)(exp))
 * #define cast_void(i) cast(void, (i))
 * #define cast_voidp(i) cast(void *, (i))
 * #define cast_num(i) cast(lua_Number, (i))
 * #define cast_int(i) cast(int, (i))
 * #define cast_short(i) cast(short, (i))
 * #define cast_uint(i) cast(unsigned int, (i))
 * #define cast_byte(i) cast(lu_byte, (i))
 * #define cast_uchar(i) cast(unsigned char, (i))
 * #define cast_char(i) cast(char, (i))
 * #define cast_charp(i) cast(char *, (i))
 * #define cast_sizet(i) cast(size_t, (i))
 * #define cast_Integer(i) cast(lua_Integer, (i))
 * #define cast_Inst(i) cast(Instruction, (i))
 * #define l_castS2U(i) ((lua_Unsigned)(i))
 * #define l_castU2S(i) ((lua_Integer)(i))
 * #define cast_st2S(sz) ((lua_Integer)(sz))
 * #define ct_diff2sz(df) ((size_t)(df))
 * #define ct_diff2S(df) cast_st2S(ct_diff2sz(df))
 * #define cast_func(p) (__extension__ (voidf)(p))  (defined more than once, under #if)
 * #define l_noret void __attribute__((noreturn))  (defined more than once, under #if)
 * #define l_inline inline  (defined more than once, under #if)
 * #define l_sinline static l_inline
 * #define luai_numidiv(L,a,b) l_floor(luai_numdiv(L,a,b))
 * #define luai_numdiv(L,a,b) ((void)L, (a)/(b))
 * #define luai_nummod(L,a,b,m) \
 *   { (void)L; (m) = l_mathop(fmod)(a,b); \
 *     if (((m) > 0) ? (b) < 0 : ((m) < 0 && (b) > 0)) (m) += (b); }
 * #define luai_numpow(L,a,b) \
 *   ((void)L, (b == 2) ? (a)*(a) : l_mathop(pow)(a,b))
 * #define luai_numadd(L,a,b) ((void)L, (a)+(b))
 * #define luai_numsub(L,a,b) ((void)L, (a)-(b))
 * #define luai_nummul(L,a,b) ((void)L, (a)*(b))
 * #define luai_numunm(L,a) ((void)L, -(a))
 * #define luai_numeq(a,b) ((a)==(b))
 * #define luai_numlt(a,b) ((a)<(b))
 * #define luai_numle(a,b) ((a)<=(b))
 * #define luai_numgt(a,b) ((a)>(b))
 * #define luai_numge(a,b) ((a)>=(b))
 * #define luai_numisnan(a) (!luai_numeq((a), (a)))
 * #define lua_numbertointeger(n,p) \
 *   ((n) >= (LUA_NUMBER)(LUA_MININTEGER) && \
 *    (n) < -(LUA_NUMBER)(LUA_MININTEGER) && \
 *       (*(p) = (LUA_INTEGER)(n), 1))
 * #define LUAI_FUNC __attribute__((visibility("internal"))) extern  (defined more than once, under #if)
 * #define LUAI_DDEC(dec) LUAI_FUNC dec
 * #define LUAI_DDEF / * empty * /
 * #define l_likely(x) luai_likely(x)
 * #define l_unlikely(x) luai_unlikely(x)
 * #define lua_writestring(s,l) fwrite((s), sizeof(char), (l), stdout)
 * #define lua_writeline() (lua_writestring("\n", 1), fflush(stdout))
 * #define lua_writestringerror(s,p) \
 *         (fprintf(stderr, (s), (p)), fflush(stderr))
 */
