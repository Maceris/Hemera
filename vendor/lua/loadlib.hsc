package lua

import intrinsics from "base:intrinsics"

/*
 * loadlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Dynamic library loader for Lua
 *
 * This module contains an implementation of loadlib for Unix systems
 * that have dlfcn, an implementation for Windows, and a stub for other
 * systems.
 *
 * Upstream: the port has only the stub ("Fallback for other systems"): there is no C to load, so package.loadlib and
 * the C searchers say "dynamic libraries not enabled", as a C Lua built without LUA_USE_DLOPEN does. What upstream
 * asks the C library for (fopen in readable, luaL_loadfilex in searcher_Lua, getenv in setpath) it asks the host
 * through the state's lua_PackageFunctions (lua_setpackagef), since this package reaches no files and no environment.
 */

/** Whether all of loadlib.c is ported. */
LOADLIB_PORTED :: true

/*
 * luaconf.h's paths, which its comment sends here (luaconf.hsc).
 *
 * Upstream: luaconf.h's Windows values use "\\" and the executable's directory ("!", which setprogdir replaces); the
 * port uses the other systems' values everywhere, as Windows takes "/" in paths too: the package can't learn the
 * executable's directory (that needs the OS), and paths read the same on every platform. package.config says so.
 */

/** The directory separator, for submodules (luaconf.h's LUA_DIRSEP). */
LUA_DIRSEP :: "/" // Upstream: "\\" on Windows

/** The character that separates templates in a path. */
LUA_PATH_SEP :: ";"

/** The string that marks the substitution points in a template. */
LUA_PATH_MARK :: "?"

/** In a Windows path, replaced by the executable's directory; not here (setprogdir). */
LUA_EXEC_DIR :: "!"

/** luaconf.h's LUA_VDIR: the version's directory name. */
LUA_VDIR :: LUA_VERSION_MAJOR + "." + LUA_VERSION_MINOR

LUA_ROOT :: "/usr/local/"
LUA_LDIR :: LUA_ROOT + "share/lua/" + LUA_VDIR + "/"
LUA_CDIR :: LUA_ROOT + "lib/lua/" + LUA_VDIR + "/"

/** The default package.path (luaconf.h's, not Windows'). */
LUA_PATH_DEFAULT :: LUA_LDIR
    + "?.lua;"
    + LUA_LDIR
    + "?/init.lua;"
    + LUA_CDIR
    + "?.lua;"
    + LUA_CDIR
    + "?/init.lua;"
    + "./?.lua;"
    + "./?/init.lua"

/** The default package.cpath (luaconf.h's, not Windows'). */
LUA_CPATH_DEFAULT :: LUA_CDIR + "?.so;" + LUA_CDIR + "loadall.so;" + "./?.so"

/*
 ** LUA_CSUBSEP is the character that replaces dots in submodule names
 ** when searching for a C loader.
 ** LUA_LSUBSEP is the character that replaces dots in submodule names
 ** when searching for a Lua loader.
 */
LUA_CSUBSEP :: LUA_DIRSEP
LUA_LSUBSEP :: LUA_DIRSEP

/* prefix for open functions in C libraries */
LUA_POF :: "luaopen_"

/* separator for open functions in C libraries */
LUA_OFSEP :: "_"

/*
 ** key for table in the registry that keeps handles
 ** for all loaded C libraries
 */
CLIBS :: "_CLIBS"

/** What package.loadlib's third result says when the library can't be had: the fallback's "absent". */
LIB_FAIL :: "absent"

/** The fallback's message for every C library. */
DLMSG :: "dynamic libraries not enabled; check your Lua installation"

/*
 ** {======================================================
 ** Fallback for other systems
 ** =======================================================
 */

/*
 ** Replace in the path (on the top of the stack) any occurrence
 ** of LUA_EXEC_DIR with the executable's path.
 */
/** Nothing, as upstream's setprogdir on systems other than Windows: "!" stays as it is in a path. */
setprogdir :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    return .Ok // Upstream: ((void)0) but on Windows
}

/** Unloads library lib (lsys_unloadlib): nothing, as there are none. */
lsys_unloadlib :: fn(lib : rawptr) {
    // not used
}

/*
 ** load C library in file 'path'. If 'seeglb', load with all names in
 ** the library global.
 ** Returns the library; in case of error, returns NULL plus an
 ** error string in the stack.
 */
/**
 * Loads the C library at path (lsys_load): never, pushing DLMSG.
 *
 * @return Always null, with the message pushed. Raises a memory error.
 */
lsys_load :: fn(L : ptr[mut lua_State], path : string, seeglb : i32) -> Result[rawptr, Thrown] {
    lua_pushliteral(L, DLMSG)?
    return .Ok(null)
}

/*
 ** Try to find a function named 'sym' in library 'lib'.
 ** Returns the function; in case of error, returns NULL plus an
 ** error string in the stack.
 */
/**
 * The function sym of library lib (lsys_sym): never, pushing DLMSG.
 *
 * @return Always null, with the message pushed. Raises a memory error.
 */
lsys_sym :: fn(L : ptr[mut lua_State], lib : rawptr, sym : string) -> Result[lua_CFunction?, Thrown] {
    lua_pushliteral(L, DLMSG)?
    return .Ok(null)
}

/* }====================================================== */

/*
 ** {==================================================================
 ** Set Paths
 ** ===================================================================
 */

/*
 ** LUA_PATH_VAR and LUA_CPATH_VAR are the names of the environment
 ** variables that Lua check to set its paths.
 */
LUA_PATH_VAR :: "LUA_PATH"
LUA_CPATH_VAR :: "LUA_CPATH"

/*
 ** return registry.LUA_NOENV as a boolean
 */
/** Whether the registry's LUA_NOENV is true: the standalone interpreter's -E, which ignores the environment. */
noenv :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_getfield(L, LUA_REGISTRYINDEX, "LUA_NOENV")?
    b := lua_toboolean(L, -1)
    lua_pop(L, 1)? // remove value
    return .Ok(b)
}

/**
 * The port's own: C's getenv, through the host's lua_PackageFunctions.getenv.
 *
 * @return true with the variable's value pushed; false, pushing nothing, when it isn't set or the host gives no
 *     getenv. Raises what the host's function raises.
 */
// Upstream: none; getenv(name)
packagegetenv :: fn(L : ptr[mut lua_State], name : string) -> Result[bool, Thrown] {
    g := G(L)
    f := g.packagef.getenv or_return .Ok(false)
    return f(L, g.ud_package, name)
}

/*
 ** Set a path. (If using the default path, assume it is a string
 ** literal in C and create it as an external string.)
 */
/**
 * Sets field fieldname of the package table (at the top) to a path: the environment's envname with LUA_VERSUFFIX
 * after it, or else envname, or else dft when neither is set or the registry's LUA_NOENV is true. A ";;" in the
 * environment's value is replaced by dft, with a ';' each side of it where there's text there.
 *
 * @return Leaves the stack as it found it. Raises a memory error, or what the host's getenv raises.
 */
setpath :: fn(L : ptr[mut lua_State], fieldname : string, envname : string, dft : string) -> Result[void, Thrown] {
    nver := lua_pushfstring(L, "%s%s", envname, LUA_VERSUFFIX)?
    // Upstream: getenv gives a C string; the host pushes the value here, on top of nver
    found := packagegetenv(L, nver)? // try versioned name
    if !found {
        // no versioned environment variable?
        found = packagegetenv(L, envname)? // try unversioned name
    }
    if !found || noenv(L)? != 0 {
        // no environment variable?
        if found {
            lua_pop(L, 1)? // Upstream: none; the value the host pushed
        }
        // Upstream: lua_pushexternalstring(L, dft, ...), as dft is a C literal; a Hemera string has no '\0' after it
        lua_pushstring(L, dft)? // use default
    }
    else {
        path := lua_tostring(L, -1)? or_else ""
        dftmark := cstr_str(path, LUA_PATH_SEP + LUA_PATH_SEP)
        if dftmark != -1 {
            // path contains a ";;": insert default path in its place
            len := cstr_len(path)
            mark := cast[usize](dftmark)
            b : luaL_Buffer = ---
            luaL_buffinit(L, &b)
            if mark > 0 {
                // is there a prefix before ';;'?
                luaL_addlstring(&b, path, mark)? // add it
                luaL_addchar(&b, cast[u8](';'))?
            }
            luaL_addstring(&b, dft)? // add default
            if mark + 2 < len {
                // is there a suffix after ';;'?
                luaL_addchar(&b, cast[u8](';'))?
                luaL_addstring(&b, bytes_string(bytes_from(string_bytes(path), mark + 2)))?
            }
            luaL_pushresult(&b)?
            lua_remove(L, -2)? // Upstream: none; the value the host pushed
        }
        // else nothing to change: the host's value is on the top
    }
    setprogdir(L)?
    lua_setfield(L, -3, fieldname)? // package[fieldname] = path value
    lua_pop(L, 1)? // pop versioned variable name ('nver')
    return .Ok
}

/* }================================================================== */

/*
 ** External strings created by DLLs may need the DLL code to be
 ** deallocated. This implies that a DLL can only be unloaded after all
 ** its strings were deallocated. To ensure that, we create a 'library
 ** string' to represent each DLL, and when this string is deallocated
 ** it closes its corresponding DLL.
 ** (The string itself is irrelevant; its userdata is the DLL pointer.)
 */

/*
 ** return registry.CLIBS[path]
 */
/** The library loaded from path, registry.CLIBS[path]; null if none is (always, here: lsys_load never loads one). */
checkclib :: fn(L : ptr[mut lua_State], path : string) -> Result[rawptr, Thrown] {
    lua_getfield(L, LUA_REGISTRYINDEX, CLIBS)?
    lua_getfield(L, -1, path)?
    plib := lua_touserdata(L, -1) // plib = CLIBS[path]
    lua_pop(L, 2)? // pop CLIBS table and 'plib'
    return .Ok(plib)
}

/*
 ** Deallocate function for library strings.
 ** Unload the DLL associated with the string being deallocated.
 */
/** A lua_Alloc that unloads library ud when its library string is freed. */
// Upstream: a lua_Alloc; its type is that function type's
freelib :: fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr {
    // string itself is irrelevant and static
    lsys_unloadlib(ud) // unload library represented by the string
    return null
}

/** createlibstr's common content for all library strings, with the '\0' an external string needs after it. */
LIBSTR_DUMMY :: "01234567890\0"

/*
 ** Create a library string that, when deallocated, will unload 'plib'
 */
/** Pushes a library string, whose freeing unloads plib. Raises a memory error. */
createlibstr :: fn(L : ptr[mut lua_State], plib #escaping : rawptr) -> Result[void, Thrown] {
    // common content for all library strings
    lua_pushexternalstring(L, LIBSTR_DUMMY, LIBSTR_DUMMY.count - 1, freelib, plib)?
    return .Ok
}

/*
 ** registry.CLIBS[path] = plib          -- for queries.
 ** Also create a reference to strlib, so that the library string will
 ** only be collected when registry.CLIBS is collected.
 */
/** Records library plib as loaded from path. Raises a memory error. */
addtoclib :: fn(L : ptr[mut lua_State], path : string, plib #escaping : rawptr) -> Result[void, Thrown] {
    lua_getfield(L, LUA_REGISTRYINDEX, CLIBS)?
    lua_pushlightuserdata(L, plib)
    lua_setfield(L, -2, path)? // CLIBS[path] = plib
    createlibstr(L, plib)?
    luaL_ref(L, -2)? // keep library string in CLIBS
    lua_pop(L, 1)? // pop CLIBS table
    return .Ok
}

/* error codes for 'lookforfunc' */
ERRLIB :: 1
ERRFUNC :: 2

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
/**
 * Looks for C function sym in the library at path, as upstream; here the library never loads.
 *
 * @return 0 with true or the function pushed; else ERRLIB or ERRFUNC with the message pushed (always ERRLIB and
 *     DLMSG here). Raises a memory error.
 */
lookforfunc :: fn(L : ptr[mut lua_State], path : string, sym : string) -> Result[i32, Thrown] {
    reg := checkclib(L, path)? // check loaded C libraries
    if reg == null {
        // must load library?
        reg = lsys_load(L, path, if cstr_at(sym, 0) == cast[i32]('*') { 1 } else { 0 })? // global symbols if 'sym'=='*'
        if reg == null {
            return .Ok(ERRLIB) // unable to load library
        }
        addtoclib(L, path, reg)?
    }
    if cstr_at(sym, 0) == cast[i32]('*') {
        // loading only library (no function)?
        lua_pushboolean(L, 1) // return 'true'
        return .Ok(0) // no errors
    }
    else {
        f := lsys_sym(L, reg, sym)?
        if f is_none {
            return .Ok(ERRFUNC) // unable to find function
        }
        lua_pushcfunction(L, bit_cast[lua_CFunction](f)) // else create new function
        return .Ok(0) // no errors
    }
}

/**
 * package.loadlib(path, funcname): the C function funcname of library path, or true for "*".
 *
 * @return The function; or fail, the message and where it failed ("absent", as the library never loads here, or
 *     "init"). Raises an argument error for a non-string argument.
 */
// Upstream: a lua_CFunction; its type is that function type's
ll_loadlib :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    path := luaL_checkstring(L, 1)?
    init := luaL_checkstring(L, 2)?
    stat := lookforfunc(L, path, init)?
    if intrinsics.likely(stat == 0) {
        // no errors?
        return .Ok(1) // return the loaded function
    }
    else {
        // error; error message is on stack top
        luaL_pushfail(L)
        lua_insert(L, -2)
        lua_pushstring(L, if stat == ERRLIB { LIB_FAIL } else { "init" })?
        return .Ok(3) // return fail, error message, and where
    }
}

/*
 ** {======================================================
 ** 'require' function
 ** =======================================================
 */

/**
 * Whether filename can be opened for reading: the host's lua_PackageFunctions.readable says (Upstream: fopen and
 * fclose); false when it gives none.
 *
 * Upstream: takes only filename; L here, for the host's function.
 */
readable :: fn(L : ptr[mut lua_State], filename : string) -> i32 {
    g := G(L)
    f := g.packagef.readable or_return 0 // Upstream: none; no host, no files
    return if f(g.ud_package, filename) { 1 } else { 0 }
}

/*
 ** Get the next name in '*path' = 'name1;name2;name3;...', changing
 ** the ending ';' to '\0' to create a zero-terminated string. Return
 ** NULL when list ends.
 */
/**
 * The next name in list from at^ on, names separated by ';', moving at^ past it (and the ';' after it).
 *
 * Upstream: writes a '\0' over the ';' ending each name and back at the next call; here a name is a view of list and
 * at^ an index, start at 0. As upstream, an empty list has no names, and otherwise every piece between separators is a
 * name, the empty ones too ("a;" gives "a" and "").
 *
 * @param list The names, list[..end], without the '\0' upstream adds.
 * @param at Where the next name starts; set past the list's end (end + 1) after its last name.
 * @return The name; null when the list has ended.
 */
getnextfilename :: fn(list : string, at : ptr[mut usize]) -> string? {
    bytes := string_bytes(list)
    name := at^
    if bytes.count == 0 || name > bytes.count {
        return null // no more names
    }
    sep := name
    loop {
        if sep >= bytes.count || bytes[sep] == ';' {
            break
        }
        sep += 1
    } // find next separator, or the end
    at^ = sep + 1 // will start next search from here
    return bytes_string(bytes[name..<sep])
}

/*
 ** Given a path such as ";blabla.so;blublu.so", pushes the string
 **
 ** no file 'blabla.so'
 **    no file 'blublu.so'
 */
/** Pushes "no file '<name>'" for each name in path, separated by "\n\t". Raises a memory error. */
pusherrornotfound :: fn(L : ptr[mut lua_State], path : string) -> Result[void, Thrown] {
    b : luaL_Buffer = ---
    luaL_buffinit(L, &b)
    luaL_addstring(&b, "no file '")?
    luaL_addgsub(&b, path, LUA_PATH_SEP, "'\n\tno file '")?
    luaL_addstring(&b, "'")?
    luaL_pushresult(&b)?
    return .Ok
}

/**
 * Looks for name along path (package.searchpath): each of path's ';'-separated templates with each '?' replaced by
 * name (sep in name replaced by dirsep first, unless sep is empty), the first that's readable.
 *
 * Upstream: name, path, sep and dirsep end at their first '\0', as C strings; so here.
 *
 * @return The file's name, pushed; or null with the message listing each file tried pushed ("no file 'a'\n\tno file
 *     'b'"). Raises a memory error, or what the host's readable raises.
 */
searchpath :: fn(
    L : ptr[mut lua_State],
    name_ : string,
    path : string,
    sep : string,
    dirsep : string
) -> Result[string?, Thrown] {
    name := name_
    buff : luaL_Buffer = ---
    // separator is non-empty and appears in 'name'?
    if cstr_at(sep, 0) != 0 && cstr_chr(name, cast[u8](cstr_at(sep, 0))) != -1 {
        name = luaL_gsub(L, name, sep, dirsep)? // replace it by 'dirsep'
    }
    luaL_buffinit(L, &buff)
    // add path to the buffer, replacing marks ('?') with the file name
    luaL_addgsub(&buff, path, LUA_PATH_MARK, name)?
    // Upstream: adds a '\0' and walks the buffer, writing a '\0' at each ';'; names are views here (getnextfilename)
    at : usize = 0
    loop {
        list := bytes_string(buffcontents(&buff))
        filename := getnextfilename(list, &at) or_break
        if readable(L, filename) != 0 {
            // does file exist and is readable?
            return .Ok(lua_pushstring(L, filename)?) // save and return name
        }
    }
    luaL_pushresult(&buff)? // push path to create error message
    pusherrornotfound(L, lua_tostring(L, -1)? or_else "")? // create error message
    return .Ok(null) // not found
}

/**
 * package.searchpath(name, path [, sep [, rep]]): the first readable file of path's templates for name.
 *
 * @return The file's name; or fail and the message listing each file tried. Raises an argument error.
 */
// Upstream: a lua_CFunction; its type is that function type's
ll_searchpath :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    /*
     * Upstream: the four checks are arguments of one call, in an order C leaves unspecified (the clang reference
     * checks the last first: searchpath({}, {}) blames #2 there); here they run 1 to 4.
     */
    name := luaL_checkstring(L, 1)?
    path := luaL_checkstring(L, 2)?
    sep := luaL_optstring(L, 3, ".")? or_else "."
    dirsep := luaL_optstring(L, 4, LUA_DIRSEP)? or_else LUA_DIRSEP
    f := searchpath(L, name, path, sep, dirsep)?
    if f is_some {
        return .Ok(1)
    }
    else {
        // error message is on top of the stack
        luaL_pushfail(L)
        lua_insert(L, -2)
        return .Ok(2) // return fail + error message
    }
}

/**
 * searchpath over package[pname] (package is upvalue 1), with '.' replaced by dirsep.
 *
 * @return As searchpath's. Raises "'package.<pname>' must be a string" when it isn't one.
 */
findfile :: fn(L : ptr[mut lua_State], name : string, pname : string, dirsep : string) -> Result[string?, Thrown] {
    lua_getfield(L, lua_upvalueindex(1), pname)?
    path := lua_tostring(L, -1)?
    if intrinsics.unlikely(path is_none) {
        luaL_error(L, "'package.%s' must be a string", pname)?
    }
    return searchpath(L, name, path or_else "", ".", dirsep)
}

/**
 * A searcher's result once it has loaded filename: the loader (on the top) and filename, or the error.
 *
 * @param stat Whether the module loaded; if not, its message is on the top.
 * @return 2, with filename pushed. Raises "error loading module '<name>' from file '<filename>':\n\t<message>" when
 *     stat is 0.
 */
checkload :: fn(L : ptr[mut lua_State], stat : i32, filename : string) -> Result[i32, Thrown] {
    if intrinsics.likely(stat != 0) {
        // module loaded successfully?
        lua_pushstring(L, filename)? // will be 2nd argument to module
        return .Ok(2) // return open function and file name
    }
    else {
        return luaL_error(
            L,
            "error loading module '%s' from file '%s':\n\t%s",
            lua_tostring(L, 1)? or_else "",
            filename,
            lua_tostring(L, -1)? or_else ""
        )
    }
}

/**
 * The port's own: luaL_loadfilex(L, filename, mode), through the host's lua_PackageFunctions.loadfile.
 *
 * @return As luaL_loadfilex's: LUA_OK with the chunk pushed, or an error status with the message pushed; with no
 *     loadfile from the host, LUA_ERRFILE and "cannot open <filename>". Raises what the host's function raises.
 */
// Upstream: none; luaL_loadfilex, which reads files
packageloadfile :: fn(L : ptr[mut lua_State], filename : string, mode #escaping : string?) -> Result[i32, Thrown] {
    g := G(L)
    f := g.packagef.loadfile
    if f is_none {
        lua_pushfstring(L, "cannot open %s", filename)?
        return .Ok(LUA_ERRFILE)
    }
    return bit_cast[lua_LoadFileFunction](f)(L, g.ud_package, filename, mode)
}

/**
 * The Lua searcher (package.searchers[2]): looks for module name (argument 1) along package.path and loads it.
 *
 * @return The chunk and its file's name; or the message listing each file tried. Raises when the file doesn't load.
 */
// Upstream: a lua_CFunction; its type is that function type's
searcher_Lua :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    name := luaL_checkstring(L, 1)?
    found := findfile(L, name, "path", LUA_LSUBSEP)?
    if found is_none {
        return .Ok(1) // module not found in this path
    }
    filename := found or_else ""
    return checkload(L, if packageloadfile(L, filename, "bt")? == LUA_OK { 1 } else { 0 }, filename)
}

/*
 ** Try to find a load function for module 'modname' at file 'filename'.
 ** First, change '.' to '_' in 'modname'; then, if 'modname' has
 ** the form X-Y (that is, it has an "ignore mark"), build a function
 ** name "luaopen_X" and look for it. (For compatibility, if that
 ** fails, it also tries "luaopen_Y".) If there is no ignore mark,
 ** look for a function named "luaopen_modname".
 */
/** lookforfunc's result for module modname's open function in filename. Raises a memory error. */
loadfunc :: fn(L : ptr[mut lua_State], filename : string, modname_ : string) -> Result[i32, Thrown] {
    modname := luaL_gsub(L, modname_, ".", LUA_OFSEP)?
    mark := cstr_chr(modname, cast[u8](cstr_at(LUA_IGMARK, 0)))
    if mark != -1 {
        openfunc := lua_pushlstring(L, modname, cast[usize](mark))?
        openfunc = lua_pushfstring(L, LUA_POF + "%s", openfunc)?
        stat := lookforfunc(L, filename, openfunc)?
        if stat != ERRFUNC {
            return .Ok(stat)
        }
        modname = bytes_string(bytes_from(string_bytes(modname), cast[usize](mark) + 1)) // else go ahead and try old-style name
    }
    openfunc := lua_pushfstring(L, LUA_POF + "%s", modname)?
    return lookforfunc(L, filename, openfunc)
}

/**
 * The C searcher (package.searchers[3]): looks for module name along package.cpath; a file found never loads here.
 *
 * @return The message listing each file tried. Raises "error loading module ..." with DLMSG when a file is found.
 */
// Upstream: a lua_CFunction; its type is that function type's
searcher_C :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    name := luaL_checkstring(L, 1)?
    found := findfile(L, name, "cpath", LUA_CSUBSEP)?
    if found is_none {
        return .Ok(1) // module not found in this path
    }
    filename := found or_else ""
    return checkload(L, if loadfunc(L, filename, name)? == 0 { 1 } else { 0 }, filename)
}

/**
 * The all-in-one searcher (package.searchers[4]): for "a.b", looks for "a" along package.cpath.
 *
 * @return Nothing for a name without '.'; else the message listing each file tried. Raises "error loading module ..."
 *     with DLMSG when a file is found.
 */
// Upstream: a lua_CFunction; its type is that function type's
searcher_Croot :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    name := luaL_checkstring(L, 1)?
    p := cstr_chr(name, '.')
    if p == -1 {
        return .Ok(0) // is root
    }
    lua_pushlstring(L, name, cast[usize](p))?
    found := findfile(L, lua_tostring(L, -1)? or_else "", "cpath", LUA_CSUBSEP)?
    if found is_none {
        return .Ok(1) // root not found
    }
    filename := found or_else ""
    stat := loadfunc(L, filename, name)?
    if stat != 0 {
        if stat != ERRFUNC {
            return checkload(L, 0, filename) // real error
        }
        else {
            // open function not found
            lua_pushfstring(L, "no module '%s' in file '%s'", name, filename)?
            return .Ok(1)
        }
    }
    lua_pushstring(L, filename)? // will be 2nd argument to module
    return .Ok(2)
}

/**
 * The preload searcher (package.searchers[1]): the registry's _PRELOAD table's (package.preload's) field name.
 *
 * @return The loader and ":preload:"; or "no field package.preload['<name>']".
 */
// Upstream: a lua_CFunction; its type is that function type's
searcher_preload :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    name := luaL_checkstring(L, 1)?
    lua_getfield(L, LUA_REGISTRYINDEX, LUA_PRELOAD_TABLE)?
    if lua_getfield(L, -1, name)? == LUA_TNIL {
        // not found?
        lua_pushfstring(L, "no field package.preload['%s']", name)?
        return .Ok(1)
    }
    else {
        lua_pushliteral(L, ":preload:")?
        return .Ok(2)
    }
}

/**
 * Calls each of package.searchers (package is upvalue 1) with name until one gives a loader, leaving the loader and
 * its data on the top.
 *
 * @return Raises "'package.searchers' must be a table", or "module '<name>' not found:" and each searcher's message
 *     on a line of its own when none finds it, or what a searcher raises.
 */
findloader :: fn(L : ptr[mut lua_State], name : string) -> Result[void, Thrown] {
    msg : luaL_Buffer = --- // to build error message
    // push 'package.searchers' to index 3 in the stack
    if intrinsics.unlikely(lua_getfield(L, lua_upvalueindex(1), "searchers")? != LUA_TTABLE) {
        luaL_error(L, "'package.searchers' must be a table")?
    }
    luaL_buffinit(L, &msg)
    luaL_addstring(&msg, "\n\t")? // error-message prefix for first message
    // iterate over available searchers to find a loader
    i : lua_Integer = 1
    loop {
        if intrinsics.unlikely(lua_rawgeti(L, 3, i) == LUA_TNIL) {
            // no more searchers?
            lua_pop(L, 1)? // remove nil
            luaL_buffsub(&msg, 2) // remove last prefix
            luaL_pushresult(&msg)? // create error message
            luaL_error(L, "module '%s' not found:%s", name, lua_tostring(L, -1)? or_else "")?
        }
        lua_pushstring(L, name)?
        lua_call(L, 1, 2)? // call it
        if lua_isfunction(L, -2) {
            // did it find a loader?
            return .Ok // module loader found
        }
        else if lua_isstring(L, -2) != 0 {
            // searcher returned error message?
            lua_pop(L, 1)? // remove extra return
            luaL_addvalue(&msg)? // concatenate error message
            luaL_addstring(&msg, "\n\t")? // prefix for next message
        }
        else {
            // no error message
            lua_pop(L, 2)? // remove both returns
        }
        i += 1
    }
}

/**
 * require(name): package.loaded[name], loading the module first if it isn't there (or is false): the first loader
 * package.searchers finds is called with name and its data, and what it returns (true for nothing) is stored.
 *
 * @return The module and the loader's data. Raises findloader's errors, or what the loader raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
ll_require :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    name := luaL_checkstring(L, 1)?
    lua_settop(L, 1)? // LOADED table will be at index 2
    lua_getfield(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE)?
    lua_getfield(L, 2, name)? // LOADED[name]
    if lua_toboolean(L, -1) != 0 {
        // is it there?
        return .Ok(1) // package is already loaded
    }
    // else must load package
    lua_pop(L, 1)? // remove 'getfield' result
    findloader(L, name)?
    lua_rotate(L, -2, 1) // function <-> loader data
    lua_pushvalue(L, 1) // name is 1st argument to module loader
    lua_pushvalue(L, -3) // loader data is 2nd argument
    // stack: ...; loader data; loader function; mod. name; loader data
    lua_call(L, 2, 1)? // run loader to load module
    // stack: ...; loader data; result from loader
    if !lua_isnil(L, -1) {
        // non-nil return?
        lua_setfield(L, 2, name)? // LOADED[name] = returned value
    }
    else {
        lua_pop(L, 1)? // pop nil
    }
    if lua_getfield(L, 2, name)? == LUA_TNIL {
        // module set no value?
        lua_pushboolean(L, 1) // use true as result
        lua_copy(L, -1, -2) // replace loader result
        lua_setfield(L, 2, name)? // LOADED[name] = true
    }
    lua_rotate(L, -2, 1) // loader data <-> module result
    return .Ok(2) // return module result and loader data
}

/* }====================================================== */

/** package's functions, and placeholders for its other fields. */
pk_funcs :: luaL_Reg.[
    .{name = "loadlib", func = ll_loadlib},
    .{name = "searchpath", func = ll_searchpath},
    // placeholders
    .{name = "preload", func = null},
    .{name = "cpath", func = null},
    .{name = "path", func = null},
    .{name = "searchers", func = null},
    .{name = "loaded", func = null}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/** The global functions package opens. */
ll_funcs :: luaL_Reg.[
    .{name = "require", func = ll_require}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/** The searchers package.searchers starts with, in order. */
searchers :: lua_CFunction.[searcher_preload, searcher_Lua, searcher_C, searcher_Croot]
// Upstream: ends in NULL; the array's count ends it here

/** Sets package.searchers (package is at the top) to the four searchers, each with package as its upvalue. */
createsearcherstable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    // create 'searchers' table
    lua_createtable(L, cast[i32](searchers.count), 0)?
    // fill it with predefined searchers
    for i in 0..<searchers.count {
        lua_pushvalue(L, -2) // set 'package' as upvalue for all searchers
        lua_pushcclosure(L, searchers[i], 1)?
        lua_rawseti(L, -2, cast[lua_Integer](i + 1))?
    }
    lua_setfield(L, -2, "searchers")? // put it in field 'searchers'
    return .Ok
}

/**
 * Opens package: the package table (loadlib, searchpath, searchers, path, cpath, config, loaded, preload) and the
 * global require.
 *
 * @return 1, the package table pushed. Raises a memory error, or what the host's getenv raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_package :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_getsubtable(L, LUA_REGISTRYINDEX, CLIBS)? // create CLIBS table
    lua_pop(L, 1)? // will not use it now
    luaL_newlib(L, pk_funcs)? // create 'package' table
    createsearcherstable(L)?
    // set paths
    setpath(L, "path", LUA_PATH_VAR, LUA_PATH_DEFAULT)?
    setpath(L, "cpath", LUA_CPATH_VAR, LUA_CPATH_DEFAULT)?
    // store config information
    lua_pushliteral(
        L,
        LUA_DIRSEP + "\n" + LUA_PATH_SEP + "\n" + LUA_PATH_MARK + "\n" + LUA_EXEC_DIR + "\n" + LUA_IGMARK + "\n"
    )?
    lua_setfield(L, -2, "config")?
    // set field 'loaded'
    luaL_getsubtable(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE)?
    lua_setfield(L, -2, "loaded")?
    // set field 'preload'
    luaL_getsubtable(L, LUA_REGISTRYINDEX, LUA_PRELOAD_TABLE)?
    lua_setfield(L, -2, "preload")?
    lua_pushglobaltable(L)
    lua_pushvalue(L, -2) // set 'package' as upvalue for next lib
    luaL_setfuncs(L, ll_funcs, 1)? // open lib into global table
    lua_pop(L, 1)? // pop global table
    return .Ok(1) // return 'package' table
}
