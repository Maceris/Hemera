package lua

/*
 * lundump.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * load precompiled Lua chunks
 */

/** Whether all of lundump.c is ported. */
LUNDUMP_PORTED :: false

LoadState :: struct {
    L      : ptr[mut lua_State]?,
    Z      : ptr[mut ZIO]?,
    name   : string,
    h      : ptr[mut Table]?,
    offset : usize,
    nstr   : lua_Unsigned,
    fixed  : lu_byte,
}

// lundump.h's constants
LUAC_INT :: -0x5678
LUAC_INST :: 0x12345678
LUAC_FORMAT :: 0

/*
 * lundump.h's macros, to port as functions or constants (README, Names):
 *
 * #define LUAC_DATA "\x19\x93\r\n\x1a\n"
 * #define LUAC_NUM cast_num(-370.5)
 * #define LUAC_VERSION (LUA_VERSION_MAJOR_N*16+LUA_VERSION_MINOR_N)
 */

error :: fn(S : ptr[mut LoadState], why : string) -> Thrown {
    not_ported("lundump.c's error isn't ported")
}

loadBlock :: fn(S : ptr[mut LoadState], b : rawptr, size : usize) -> Result[void, Thrown] {
    not_ported("lundump.c's loadBlock isn't ported")
}

loadAlign :: fn(S : ptr[mut LoadState], align : u32) -> Result[void, Thrown] {
    not_ported("lundump.c's loadAlign isn't ported")
}

getaddr_ :: fn(S : ptr[mut LoadState], size : usize) -> Result[rawptr, Thrown] {
    not_ported("lundump.c's getaddr_ isn't ported")
}

loadByte :: fn(S : ptr[mut LoadState]) -> Result[lu_byte, Thrown] {
    not_ported("lundump.c's loadByte isn't ported")
}

loadVarint :: fn(S : ptr[mut LoadState], limit : lua_Unsigned) -> Result[lua_Unsigned, Thrown] {
    not_ported("lundump.c's loadVarint isn't ported")
}

loadSize :: fn(S : ptr[mut LoadState]) -> Result[usize, Thrown] {
    not_ported("lundump.c's loadSize isn't ported")
}

loadInt :: fn(S : ptr[mut LoadState]) -> Result[i32, Thrown] {
    not_ported("lundump.c's loadInt isn't ported")
}

loadNumber :: fn(S : ptr[mut LoadState]) -> Result[lua_Number, Thrown] {
    not_ported("lundump.c's loadNumber isn't ported")
}

loadInteger :: fn(S : ptr[mut LoadState]) -> Result[lua_Integer, Thrown] {
    not_ported("lundump.c's loadInteger isn't ported")
}

/*
 ** Load a nullable string into slot 'sl' from prototype 'p'. The
 ** assignment to the slot and the barrier must be performed before any
 ** possible GC activity, to anchor the string. (Both 'loadVector' and
 ** 'luaH_setint' can call the GC.)
 */
loadString :: fn(S : ptr[mut LoadState], p : ptr[mut Proto], sl : ptr[mut ptr[mut TString]]) -> Result[void, Thrown] {
    not_ported("lundump.c's loadString isn't ported")
}

loadCode :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    not_ported("lundump.c's loadCode isn't ported")
}

loadConstants :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    not_ported("lundump.c's loadConstants isn't ported")
}

loadProtos :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    not_ported("lundump.c's loadProtos isn't ported")
}

/*
 ** Load the upvalues for a function. The names must be filled first,
 ** because the filling of the other fields can raise read errors and
 ** the creation of the error message can call an emergency collection;
 ** in that case all prototypes must be consistent for the GC.
 */
loadUpvalues :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    not_ported("lundump.c's loadUpvalues isn't ported")
}

loadDebug :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    not_ported("lundump.c's loadDebug isn't ported")
}

loadFunction :: fn(S : ptr[mut LoadState], f : ptr[mut Proto]) -> Result[void, Thrown] {
    not_ported("lundump.c's loadFunction isn't ported")
}

checkliteral :: fn(S : ptr[mut LoadState], s : string, msg : string) -> Result[void, Thrown] {
    not_ported("lundump.c's checkliteral isn't ported")
}

numerror :: fn(S : ptr[mut LoadState], what : string, tname : string) -> Thrown {
    not_ported("lundump.c's numerror isn't ported")
}

checknumsize :: fn(S : ptr[mut LoadState], size : i32, tname : string) -> Result[void, Thrown] {
    not_ported("lundump.c's checknumsize isn't ported")
}

checknumformat :: fn(S : ptr[mut LoadState], eq : i32, tname : string) -> Result[void, Thrown] {
    not_ported("lundump.c's checknumformat isn't ported")
}

checkHeader :: fn(S : ptr[mut LoadState]) -> Result[void, Thrown] {
    not_ported("lundump.c's checkHeader isn't ported")
}

/*
 ** Load precompiled chunk.
 */
/**
 * Loads the binary chunk Z holds (its first byte, LUA_SIGNATURE's, already read) as a closure.
 *
 * Upstream: until lundump is ported (L5) it raises a LUA_ERRSYNTAX error, as a bad binary chunk does upstream, with
 * the message "<name>: loading a binary chunk is not ported yet": load and loadfile give it back as nil and the
 * message, rather than ending the program. name is shortened as upstream's: without its '@' or '=', or "binary
 * string" for a name that's the chunk itself.
 */
luaU_undump :: fn(
    L : ptr[mut lua_State],
    Z : ptr[mut ZIO],
    anchor : ptr[mut Table],
    name : string,
    fixed : i32
) -> Result[ptr[mut LClosure], Thrown] {
    if !LUNDUMP_PORTED {
        shown := name
        if name.count > 0 && (name[0] == '@' || name[0] == '=') {
            shown = name[1..]
        }
        else if name.count > 0 && name[0] == LUA_SIGNATURE[0] {
            shown = "binary string"
        }
        _ = luaO_pushfstring(L, "%s: loading a binary chunk is not ported yet", shown)?
        return .Error(luaD_throw(L, LUA_ERRSYNTAX))
    }
    not_ported("lundump.c's luaU_undump isn't ported")
}
