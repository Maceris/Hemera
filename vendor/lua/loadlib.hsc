package lua

/*
 * loadlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Dynamic library loader for Lua
 */

/** Whether all of loadlib.c is ported. */
LOADLIB_PORTED :: false

/*
 * Upstream's CLIBS, to port as a constant (README, Writing the Code):
 *
 * static const char *const CLIBS = "_CLIBS";
 */

/*
 * Upstream's pk_funcs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg pk_funcs[] = {
 *   {"loadlib", ll_loadlib},
 *   {"searchpath", ll_searchpath},
 *   / * placeholders * /
 *   {"preload", NULL},
 *   {"cpath", NULL},
 *   {"path", NULL},
 *   {"searchers", NULL},
 *   {"loaded", NULL},
 *   {NULL, NULL}
 * };
 */

/*
 * Upstream's ll_funcs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg ll_funcs[] = {
 *   {"require", ll_require},
 *   {NULL, NULL}
 * };
 */

/*
 ** Replace in the path (on the top of the stack) any occurrence
 ** of LUA_EXEC_DIR with the executable's path.
 */
setprogdir :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("loadlib.c's setprogdir isn't ported")
}

pusherror :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("loadlib.c's pusherror isn't ported")
}

lsys_unloadlib :: fn(lib : rawptr) {
    not_ported("loadlib.c's lsys_unloadlib isn't ported")
}

lsys_load :: fn(L : ptr[mut lua_State], path : string, seeglb : i32) -> Result[rawptr, Thrown] {
    not_ported("loadlib.c's lsys_load isn't ported")
}

lsys_sym :: fn(L : ptr[mut lua_State], lib : rawptr, sym : string) -> Result[lua_CFunction, Thrown] {
    not_ported("loadlib.c's lsys_sym isn't ported")
}

/*
 ** return registry.LUA_NOENV as a boolean
 */
noenv :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's noenv isn't ported")
}

/*
 ** Set a path. (If using the default path, assume it is a string
 ** literal in C and create it as an external string.)
 */
setpath :: fn(L : ptr[mut lua_State], fieldname : string, envname : string, dft : string) -> Result[void, Thrown] {
    not_ported("loadlib.c's setpath isn't ported")
}

/*
 ** return registry.CLIBS[path]
 */
checkclib :: fn(L : ptr[mut lua_State], path : string) -> Result[rawptr, Thrown] {
    not_ported("loadlib.c's checkclib isn't ported")
}

/*
 ** Deallocate function for library strings.
 ** Unload the DLL associated with the string being deallocated.
 */
freelib :: fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr {
    not_ported("loadlib.c's freelib isn't ported")
}

/*
 ** Create a library string that, when deallocated, will unload 'plib'
 */
createlibstr :: fn(L : ptr[mut lua_State], plib : rawptr) -> Result[void, Thrown] {
    not_ported("loadlib.c's createlibstr isn't ported")
}

/*
 ** registry.CLIBS[path] = plib          -- for queries.
 ** Also create a reference to strlib, so that the library string will
 ** only be collected when registry.CLIBS is collected.
 */
addtoclib :: fn(L : ptr[mut lua_State], path : string, plib : rawptr) -> Result[void, Thrown] {
    not_ported("loadlib.c's addtoclib isn't ported")
}

/*
 ** Look for a C function named 'sym' in a dynamically loaded library
 ** 'path'.
 ** First, check whether the library is already loaded; if not, try
 ** to load it.
 ** Then, if 'sym' is '*', return true (as library has been loaded).
 ** Otherwise, look for symbol 'sym' in the library and push a
 ** C function with that symbol.
 ** Return 0 with 'true' or a function in the stack; in case of
 ** errors, return an error code with an error message in the stack.
 */
lookforfunc :: fn(L : ptr[mut lua_State], path : string, sym : string) -> Result[i32, Thrown] {
    not_ported("loadlib.c's lookforfunc isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
ll_loadlib :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's ll_loadlib isn't ported")
}

readable :: fn(filename : string) -> i32 {
    not_ported("loadlib.c's readable isn't ported")
}

/*
 ** Get the next name in '*path' = 'name1;name2;name3;...', changing
 ** the ending ';' to '\0' to create a zero-terminated string. Return
 ** NULL when list ends.
 */
getnextfilename :: fn(path : ptr[mut (mut u8[])], end : mut u8[]) -> string {
    not_ported("loadlib.c's getnextfilename isn't ported")
}

/*
 ** Given a path such as ";blabla.so;blublu.so", pushes the string
 **
 ** no file 'blabla.so'
 **    no file 'blublu.so'
 */
pusherrornotfound :: fn(L : ptr[mut lua_State], path : string) -> Result[void, Thrown] {
    not_ported("loadlib.c's pusherrornotfound isn't ported")
}

searchpath :: fn(
    L : ptr[mut lua_State],
    name : string,
    path : string,
    sep : string,
    dirsep : string
) -> Result[string, Thrown] {
    not_ported("loadlib.c's searchpath isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
ll_searchpath :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's ll_searchpath isn't ported")
}

findfile :: fn(L : ptr[mut lua_State], name : string, pname : string, dirsep : string) -> Result[string, Thrown] {
    not_ported("loadlib.c's findfile isn't ported")
}

checkload :: fn(L : ptr[mut lua_State], stat : i32, filename : string) -> Result[i32, Thrown] {
    not_ported("loadlib.c's checkload isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
searcher_Lua :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's searcher_Lua isn't ported")
}

/*
 ** Try to find a load function for module 'modname' at file 'filename'.
 ** First, change '.' to '_' in 'modname'; then, if 'modname' has
 ** the form X-Y (that is, it has an "ignore mark"), build a function
 ** name "luaopen_X" and look for it. (For compatibility, if that
 ** fails, it also tries "luaopen_Y".) If there is no ignore mark,
 ** look for a function named "luaopen_modname".
 */
loadfunc :: fn(L : ptr[mut lua_State], filename : string, modname : string) -> Result[i32, Thrown] {
    not_ported("loadlib.c's loadfunc isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
searcher_C :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's searcher_C isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
searcher_Croot :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's searcher_Croot isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
searcher_preload :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's searcher_preload isn't ported")
}

findloader :: fn(L : ptr[mut lua_State], name : string) -> Result[void, Thrown] {
    not_ported("loadlib.c's findloader isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
ll_require :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's ll_require isn't ported")
}

createsearcherstable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("loadlib.c's createsearcherstable isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_package :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("loadlib.c's luaopen_package isn't ported")
}
