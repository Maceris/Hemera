package lua

/*
 * ldump.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * save precompiled Lua chunks
 */

/** Whether all of ldump.c is ported. */
LDUMP_PORTED :: false

DumpState :: struct {
    L      : ptr[mut lua_State]?,
    writer : lua_Writer,
    data   : rawptr,
    offset : usize,
    strip  : i32,
    status : i32,
    h      : ptr[mut Table]?,
    nstr   : lua_Unsigned,
}

/*
 ** Dump the block of memory pointed by 'b' with given 'size'.
 ** 'b' should not be NULL, except for the last call signaling the end
 ** of the dump.
 */
dumpBlock :: fn(D : ptr[mut DumpState], b : rawptr, size : usize) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpBlock isn't ported")
}

/*
 ** Dump enough zeros to ensure that current position is a multiple of
 ** 'align'.
 */
dumpAlign :: fn(D : ptr[mut DumpState], align : u32) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpAlign isn't ported")
}

dumpByte :: fn(D : ptr[mut DumpState], y : i32) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpByte isn't ported")
}

/*
 ** Dumps an unsigned integer using the MSB Varint encoding
 */
dumpVarint :: fn(D : ptr[mut DumpState], x : lua_Unsigned) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpVarint isn't ported")
}

dumpSize :: fn(D : ptr[mut DumpState], sz : usize) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpSize isn't ported")
}

dumpInt :: fn(D : ptr[mut DumpState], x : i32) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpInt isn't ported")
}

dumpNumber :: fn(D : ptr[mut DumpState], x : lua_Number) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpNumber isn't ported")
}

/*
 ** Signed integers are coded to keep small values small. (Coding -1 as
 ** 0xfff...fff would use too many bytes to save a quite common value.)
 ** A non-negative x is coded as 2x; a negative x is coded as -2x - 1.
 ** (0 => 0; -1 => 1; 1 => 2; -2 => 3; 2 => 4; ...)
 */
dumpInteger :: fn(D : ptr[mut DumpState], x : lua_Integer) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpInteger isn't ported")
}

/*
 ** Dump a String. First dump its "size":
 ** size==0 is followed by an index and means "reuse saved string with
 ** that index"; index==0 means NULL.
 ** size>=1 is followed by the string contents with real size==size-1 and
 ** means that string, which will be saved with the next available index.
 ** The real size does not include the ending '\0' (which is not dumped),
 ** so adding 1 to it cannot overflow a size_t.
 */
dumpString :: fn(D : ptr[mut DumpState], ts : ptr[mut TString]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpString isn't ported")
}

dumpCode :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpCode isn't ported")
}

dumpConstants :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpConstants isn't ported")
}

dumpProtos :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpProtos isn't ported")
}

dumpUpvalues :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpUpvalues isn't ported")
}

dumpDebug :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpDebug isn't ported")
}

dumpFunction :: fn(D : ptr[mut DumpState], f : ptr[Proto]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpFunction isn't ported")
}

dumpHeader :: fn(D : ptr[mut DumpState]) -> Result[void, Thrown] {
    not_ported("ldump.c's dumpHeader isn't ported")
}

/*
 ** dump Lua function as precompiled chunk
 */
luaU_dump :: fn(
    L : ptr[mut lua_State],
    f : ptr[Proto],
    w : lua_Writer,
    data : rawptr,
    strip : i32
) -> Result[i32, Thrown] {
    not_ported("ldump.c's luaU_dump isn't ported")
}
