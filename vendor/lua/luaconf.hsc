package lua

/*
 * luaconf.h's choices, from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 */

// luaconf.h's constants
LUA_INT_INT          :: 1
LUA_INT_LONG         :: 2
LUA_INT_LONGLONG     :: 3
LUA_FLOAT_FLOAT      :: 1
LUA_FLOAT_DOUBLE     :: 2
LUA_FLOAT_LONGDOUBLE :: 3
LUA_COMPAT_GLOBAL    :: 1
LUA_IDSIZE           :: 60

/*
 * luaconf.h's macros, to port as functions or constants (README, Names):
 *
 * #define LUA_USE_WINDOWS / * enable goodies for regular Windows * /
 * #define LUA_DL_DLL / * enable support for DLL * /
 * #define LUA_USE_C89 / * broadly, Windows is C89 * /
 * #define LUA_USE_POSIX   (defined more than once, under #if)
 * #define LUA_USE_DLOPEN / * needs an extra library: -ldl * /  (defined more than once, under #if)
 * #define LUA_READLINELIB "libreadline.so"
 * #define LUA_USE_READLINE / * needs an extra library: -lreadline * /
 * #define LUAI_IS32INT ((UINT_MAX >> 30) >= 3)
 * #define LUA_INT_DEFAULT LUA_INT_LONGLONG
 * #define LUA_FLOAT_DEFAULT LUA_FLOAT_DOUBLE
 * #define LUA_C89_NUMBERS 1  (defined more than once, under #if)
 * #define LUA_INT_TYPE LUA_INT_INT  (defined more than once, under #if)
 * #define LUA_FLOAT_TYPE LUA_FLOAT_FLOAT  (defined more than once, under #if)
 * #define LUA_PATH_SEP ";"
 * #define LUA_PATH_MARK "?"
 * #define LUA_EXEC_DIR "!"
 * #define LUA_VDIR LUA_VERSION_MAJOR "." LUA_VERSION_MINOR
 * #define LUA_LDIR "!\\lua\\"  (defined more than once, under #if)
 * #define LUA_CDIR "!\\"  (defined more than once, under #if)
 * #define LUA_SHRDIR "!\\..\\share\\lua\\" LUA_VDIR "\\"
 * #define LUA_PATH_DEFAULT \
 * 		LUA_LDIR "?.lua;"  LUA_LDIR "?\\init.lua;" \
 * 		LUA_CDIR "?.lua;"  LUA_CDIR "?\\init.lua;" \
 * 		LUA_SHRDIR "?.lua;"  LUA_SHRDIR "?\\init.lua;" \
 * 		".\\?.lua;" ".\\?\\init.lua"  (defined more than once, under #if)
 * #define LUA_CPATH_DEFAULT \
 * 		LUA_CDIR "?.dll;" \
 * 		LUA_CDIR "..\\lib\\lua\\"  LUA_VDIR "\\?.dll;" \
 * 		LUA_CDIR "loadall.dll;" ".\\?.dll"  (defined more than once, under #if)
 * #define LUA_ROOT "/usr/local/"
 * #define LUA_DIRSEP "\\"  (defined more than once, under #if)
 * #define LUA_IGMARK "-"
 * #define LUA_API __declspec(dllexport)  (defined more than once, under #if)
 * #define LUALIB_API LUA_API
 * #define LUAMOD_API extern "C"  (defined more than once, under #if)
 * #define lua_strlen(L,i) lua_rawlen(L, (i))
 * #define lua_objlen(L,i) lua_rawlen(L, (i))
 * #define lua_equal(L,idx1,idx2) lua_compare(L,(idx1),(idx2),LUA_OPEQ)
 * #define lua_lessthan(L,idx1,idx2) lua_compare(L,(idx1),(idx2),LUA_OPLT)
 * #define l_floor(x) (l_mathop(floor)(x))
 * #define LUA_NUMBER float  (defined more than once, under #if)
 * #define l_floatatt(n) (FLT_##n)  (defined more than once, under #if)
 * #define LUAI_UACNUMBER double  (defined more than once, under #if)
 * #define LUA_NUMBER_FRMLEN ""  (defined more than once, under #if)
 * #define LUA_NUMBER_FMT "%.7g"  (defined more than once, under #if)
 * #define LUA_NUMBER_FMT_N "%.9g"  (defined more than once, under #if)
 * #define l_mathop(op) op##f  (defined more than once, under #if)
 * #define lua_str2number(s,p) strtof((s), (p))  (defined more than once, under #if)
 * #define LUA_INTEGER_FMT "%" LUA_INTEGER_FRMLEN "d"
 * #define LUAI_UACINT LUA_INTEGER
 * #define lua_integer2str(s,sz,n) \
 * 	l_sprintf((s), sz, LUA_INTEGER_FMT, (LUAI_UACINT)(n))
 * #define LUA_UNSIGNED unsigned LUAI_UACINT
 * #define LUA_INTEGER int  (defined more than once, under #if)
 * #define LUA_INTEGER_FRMLEN ""  (defined more than once, under #if)
 * #define LUA_MAXINTEGER INT_MAX  (defined more than once, under #if)
 * #define LUA_MININTEGER INT_MIN  (defined more than once, under #if)
 * #define LUA_MAXUNSIGNED UINT_MAX  (defined more than once, under #if)
 * #define l_sprintf(s,sz,f,i) snprintf(s,sz,f,i)  (defined more than once, under #if)
 * #define lua_strx2number(s,p) lua_str2number(s,p)
 * #define lua_pointer2str(buff,sz,p) l_sprintf(buff,sz,"%p",p)
 * #define lua_number2strx(L,b,sz,f,n) \
 * 	((void)L, l_sprintf(b,sz,f,(LUAI_UACNUMBER)(n)))
 * #define LUA_KCONTEXT ptrdiff_t  (defined more than once, under #if)
 * #define lua_getlocaledecpoint() (localeconv()->decimal_point[0])
 * #define luai_likely(x) (__builtin_expect(((x) != 0), 1))  (defined more than once, under #if)
 * #define luai_unlikely(x) (__builtin_expect(((x) != 0), 0))  (defined more than once, under #if)
 * #define LUA_EXTRASPACE (sizeof(void *))
 * #define LUAL_BUFFERSIZE ((int)(16 * sizeof(void*) * sizeof(lua_Number)))
 * #define LUAI_MAXALIGN long double u; void *s; long long l  (defined more than once, under #if)
 */
