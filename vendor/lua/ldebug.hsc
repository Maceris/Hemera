package lua

/*
 * ldebug.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Debug Interface
 */

/** Whether all of ldebug.c is ported. */
LDEBUG_PORTED :: false

// ldebug.h's constants
ABSLINEINFO :: -0x80
MAXIWTHABS :: 128

/*
 * ldebug.h's macros, to port as functions or constants (README, Names):
 *
 * #define pcRel(pc, p) (cast_int((pc) - (p)->code) - 1)
 * #define ci_func(ci) (clLvalue(s2v((ci)->func.p)))
 */

/** Restarts L's count hook's countdown from its base count (resethookcount). */
resethookcount :: fn(L : ptr[mut lua_State]) {
    L.hookcount = L.basehookcount
}

/*
 * Upstream's strlocal, to port as a constant (README, Writing the Code):
 *
 * static const char strlocal[] = "local";
 */

/*
 * Upstream's strupval, to port as a constant (README, Writing the Code):
 *
 * static const char strupval[] = "upvalue";
 */

currentpc :: fn(ci : ptr[mut CallInfo]) -> i32 {
    not_ported("ldebug.c's currentpc isn't ported")
}

/*
 ** Get a "base line" to find the line corresponding to an instruction.
 ** Base lines are regularly placed at MAXIWTHABS intervals, so usually
 ** an integer division gets the right place. When the source file has
 ** large sequences of empty/comment lines, it may need extra entries,
 ** so the original estimate needs a correction.
 ** If the original estimate is -1, the initial 'if' ensures that the
 ** 'while' will run at least once.
 ** The assertion that the estimate is a lower bound for the correct base
 ** is valid as long as the debug info has been generated with the same
 ** value for MAXIWTHABS or smaller. (Previous releases use a little
 ** smaller value.)
 */
getbaseline :: fn(f : ptr[Proto], pc : i32, basepc : ptr[mut i32]) -> i32 {
    not_ported("ldebug.c's getbaseline isn't ported")
}

/*
 ** Get the line corresponding to instruction 'pc' in function 'f';
 ** first gets a base line and from there does the increments until
 ** the desired instruction.
 */
luaG_getfuncline :: fn(f : ptr[Proto], pc : i32) -> i32 {
    not_ported("ldebug.c's luaG_getfuncline isn't ported")
}

getcurrentline :: fn(ci : ptr[mut CallInfo]) -> i32 {
    not_ported("ldebug.c's getcurrentline isn't ported")
}

/*
 ** Set 'trap' for all active Lua frames.
 ** This function can be called during a signal, under "reasonable"
 ** assumptions. A new 'ci' is completely linked in the list before it
 ** becomes part of the "active" list, and we assume that pointers are
 ** atomic; see comment in next function.
 ** (A compiler doing interprocedural optimizations could, theoretically,
 ** reorder memory writes in such a way that the list could be
 ** temporarily broken while inserting a new element. We simply assume it
 ** has no good reasons to do that.)
 */
settraps :: fn(ci : ptr[mut CallInfo]) {
    not_ported("ldebug.c's settraps isn't ported")
}

/*
 ** This function can be called during a signal, under "reasonable"
 ** assumptions.
 ** Fields 'basehookcount' and 'hookcount' (set by 'resethookcount')
 ** are for debug only, and it is no problem if they get arbitrary
 ** values (causes at most one wrong hook call). 'hookmask' is an atomic
 ** value. We assume that pointers are atomic too (e.g., gcc ensures that
 ** for all platforms where it runs). Moreover, 'hook' is always checked
 ** before being called (see 'luaD_hook').
 */
lua_sethook :: fn(L : ptr[mut lua_State], func : lua_Hook, mask : i32, count : i32) {
    not_ported("ldebug.c's lua_sethook isn't ported")
}

lua_gethook :: fn(L : ptr[mut lua_State]) -> lua_Hook {
    not_ported("ldebug.c's lua_gethook isn't ported")
}

lua_gethookmask :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("ldebug.c's lua_gethookmask isn't ported")
}

lua_gethookcount :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("ldebug.c's lua_gethookcount isn't ported")
}

lua_getstack :: fn(L : ptr[mut lua_State], level : i32, ar : ptr[mut lua_Debug]) -> i32 {
    not_ported("ldebug.c's lua_getstack isn't ported")
}

upvalname :: fn(p : ptr[Proto], uv : i32) -> string {
    not_ported("ldebug.c's upvalname isn't ported")
}

findvararg :: fn(ci : ptr[mut CallInfo], n : i32, pos : ptr[mut StkId]) -> string {
    not_ported("ldebug.c's findvararg isn't ported")
}

luaG_findlocal :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], n : i32, pos : ptr[mut StkId]) -> string {
    not_ported("ldebug.c's luaG_findlocal isn't ported")
}

lua_getlocal :: fn(L : ptr[mut lua_State], ar : ptr[lua_Debug], n : i32) -> string {
    not_ported("ldebug.c's lua_getlocal isn't ported")
}

lua_setlocal :: fn(L : ptr[mut lua_State], ar : ptr[lua_Debug], n : i32) -> string {
    not_ported("ldebug.c's lua_setlocal isn't ported")
}

funcinfo :: fn(ar : ptr[mut lua_Debug], cl : ptr[mut Closure]) {
    not_ported("ldebug.c's funcinfo isn't ported")
}

nextline :: fn(p : ptr[Proto], currentline : i32, pc : i32) -> i32 {
    not_ported("ldebug.c's nextline isn't ported")
}

collectvalidlines :: fn(L : ptr[mut lua_State], f : ptr[mut Closure]) -> Result[void, Thrown] {
    not_ported("ldebug.c's collectvalidlines isn't ported")
}

getfuncname :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], name : ptr[mut string]) -> string {
    not_ported("ldebug.c's getfuncname isn't ported")
}

auxgetinfo :: fn(
    L : ptr[mut lua_State],
    what : string,
    ar : ptr[mut lua_Debug],
    f : ptr[mut Closure],
    ci : ptr[mut CallInfo]
) -> i32 {
    not_ported("ldebug.c's auxgetinfo isn't ported")
}

lua_getinfo :: fn(L : ptr[mut lua_State], what : string, ar : ptr[mut lua_Debug]) -> Result[i32, Thrown] {
    not_ported("ldebug.c's lua_getinfo isn't ported")
}

filterpc :: fn(pc : i32, jmptarget : i32) -> i32 {
    not_ported("ldebug.c's filterpc isn't ported")
}

/*
 ** Try to find last instruction before 'lastpc' that modified register 'reg'.
 */
findsetreg :: fn(p : ptr[Proto], lastpc : i32, reg : i32) -> i32 {
    not_ported("ldebug.c's findsetreg isn't ported")
}

/*
 ** Find a "name" for the constant 'c'.
 */
kname :: fn(p : ptr[Proto], index : i32, name : ptr[mut string]) -> string {
    not_ported("ldebug.c's kname isn't ported")
}

basicgetobjname :: fn(p : ptr[Proto], ppc : ptr[mut i32], reg : i32, name : ptr[mut string]) -> string {
    not_ported("ldebug.c's basicgetobjname isn't ported")
}

/*
 ** Find a "name" for the register 'c'.
 */
rname :: fn(p : ptr[Proto], pc : i32, c : i32, name : ptr[mut string]) {
    not_ported("ldebug.c's rname isn't ported")
}

/*
 ** Check whether table being indexed by instruction 'i' is the
 ** environment '_ENV'
 */
isEnv :: fn(p : ptr[Proto], pc : i32, i : Instruction, isup : i32) -> string {
    not_ported("ldebug.c's isEnv isn't ported")
}

/*
 ** Extend 'basicgetobjname' to handle table accesses
 */
getobjname :: fn(p : ptr[Proto], lastpc : i32, reg : i32, name : ptr[mut string]) -> string {
    not_ported("ldebug.c's getobjname isn't ported")
}

/*
 ** Try to find a name for a function based on the code that called it.
 ** (Only works when function was called by a Lua function.)
 ** Returns what the name is (e.g., "for iterator", "method",
 ** "metamethod") and sets '*name' to point to the name.
 */
funcnamefromcode :: fn(L : ptr[mut lua_State], p : ptr[Proto], pc : i32, name : ptr[mut string]) -> string {
    not_ported("ldebug.c's funcnamefromcode isn't ported")
}

/*
 ** Try to find a name for a function based on how it was called.
 */
funcnamefromcall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], name : ptr[mut string]) -> string {
    not_ported("ldebug.c's funcnamefromcall isn't ported")
}

/*
 ** Check whether pointer 'o' points to some value in the stack frame of
 ** the current function and, if so, returns its index.  Because 'o' may
 ** not point to a value in this stack, we cannot compare it with the
 ** region boundaries (undefined behavior in ISO C).
 */
instack :: fn(ci : ptr[mut CallInfo], o : ptr[TValue]) -> i32 {
    not_ported("ldebug.c's instack isn't ported")
}

/*
 ** Checks whether value 'o' came from an upvalue. (That can only happen
 ** with instructions OP_GETTABUP/OP_SETTABUP, which operate directly on
 ** upvalues.)
 */
getupvalname :: fn(ci : ptr[mut CallInfo], o : ptr[TValue], name : ptr[mut string]) -> string {
    not_ported("ldebug.c's getupvalname isn't ported")
}

formatvarinfo :: fn(L : ptr[mut lua_State], kind : string, name : string) -> Result[string, Thrown] {
    not_ported("ldebug.c's formatvarinfo isn't ported")
}

/*
 ** Build a string with a "description" for the value 'o', such as
 ** "variable 'x'" or "upvalue 'y'".
 */
varinfo :: fn(L : ptr[mut lua_State], o : ptr[TValue]) -> Result[string, Thrown] {
    not_ported("ldebug.c's varinfo isn't ported")
}

/*
 ** Raise a type error
 */
typeerror :: fn(L : ptr[mut lua_State], o : ptr[TValue], op : string, extra : string) -> Thrown {
    not_ported("ldebug.c's typeerror isn't ported")
}

/*
 ** Raise a type error with "standard" information about the faulty
 ** object 'o' (using 'varinfo').
 */
luaG_typeerror :: fn(L : ptr[mut lua_State], o : ptr[TValue], op : string) -> Thrown {
    not_ported("ldebug.c's luaG_typeerror isn't ported")
}

/*
 ** Raise an error for calling a non-callable object. Try to find a name
 ** for the object based on how it was called ('funcnamefromcall'); if it
 ** cannot get a name there, try 'varinfo'.
 */
luaG_callerror :: fn(L : ptr[mut lua_State], o : ptr[TValue]) -> Thrown {
    not_ported("ldebug.c's luaG_callerror isn't ported")
}

luaG_forerror :: fn(L : ptr[mut lua_State], o : ptr[TValue], what : string) -> Thrown {
    not_ported("ldebug.c's luaG_forerror isn't ported")
}

luaG_concaterror :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2 : ptr[TValue]) -> Thrown {
    not_ported("ldebug.c's luaG_concaterror isn't ported")
}

luaG_opinterror :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2 : ptr[TValue], msg : string) -> Thrown {
    not_ported("ldebug.c's luaG_opinterror isn't ported")
}

/*
 ** Error when both values are convertible to numbers, but not to integers
 */
luaG_tointerror :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2 : ptr[TValue]) -> Thrown {
    not_ported("ldebug.c's luaG_tointerror isn't ported")
}

luaG_ordererror :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2 : ptr[TValue]) -> Thrown {
    not_ported("ldebug.c's luaG_ordererror isn't ported")
}

luaG_errnnil :: fn(L : ptr[mut lua_State], cl : ptr[mut LClosure], k : i32) -> Thrown {
    not_ported("ldebug.c's luaG_errnnil isn't ported")
}

/* add src:line information to 'msg' */
luaG_addinfo :: fn(L : ptr[mut lua_State], msg : string, src : ptr[mut TString], line : i32) -> Result[string, Thrown] {
    not_ported("ldebug.c's luaG_addinfo isn't ported")
}

luaG_errormsg :: fn(L : ptr[mut lua_State]) -> Thrown {
    not_ported("ldebug.c's luaG_errormsg isn't ported")
}

luaG_runerror :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Thrown {
    not_ported("ldebug.c's luaG_runerror isn't ported")
}

/*
 ** Check whether new instruction 'newpc' is in a different line from
 ** previous instruction 'oldpc'. More often than not, 'newpc' is only
 ** one or a few instructions after 'oldpc' (it must be after, see
 ** caller), so try to avoid calling 'luaG_getfuncline'. If they are
 ** too far apart, there is a good chance of a ABSLINEINFO in the way,
 ** so it goes directly to 'luaG_getfuncline'.
 */
changedline :: fn(p : ptr[Proto], oldpc : i32, newpc : i32) -> i32 {
    not_ported("ldebug.c's changedline isn't ported")
}

/*
 ** Traces Lua calls. If code is running the first instruction of a function,
 ** and function is not vararg, and it is not coming from an yield,
 ** calls 'luaD_hookcall'. (Vararg functions will call 'luaD_hookcall'
 ** after adjusting its variable arguments; otherwise, they could call
 ** a line/count hook before the call hook. Functions coming from
 ** an yield already called 'luaD_hookcall' before yielding.)
 */
luaG_tracecall :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldebug.c's luaG_tracecall isn't ported")
}

/*
 ** Traces the execution of a Lua function. Called before the execution
 ** of each opcode, when debug is on. 'L->oldpc' stores the last
 ** instruction traced, to detect line changes. When entering a new
 ** function, 'npci' will be zero and will test as a new line whatever
 ** the value of 'oldpc'.  Some exceptional conditions may return to
 ** a function without setting 'oldpc'. In that case, 'oldpc' may be
 ** invalid; if so, use zero as a valid value. (A wrong but valid 'oldpc'
 ** at most causes an extra call to a line hook.)
 ** This function is not "Protected" when called, so it should correct
 ** 'L->top.p' before calling anything that can run the GC.
 */
luaG_traceexec :: fn(L : ptr[mut lua_State], pc : ptr[Instruction]) -> Result[i32, Thrown] {
    not_ported("ldebug.c's luaG_traceexec isn't ported")
}
