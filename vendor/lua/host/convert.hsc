package lua_host

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import maps from "std:maps"
import reflection from "std:reflection"
import lua from "vendor:lua"

/*
 * Reflection conversion (plan.md 3.4): Hemera values to Lua values and back, driven by type_info_of. Each type gets a
 * Converter the first time it's converted, built by walking its TypeInfo once and cached in the Vm's ConvertState by
 * the type's description, so later conversions only follow the converter. A type that can't be converted (any,
 * pointers, functions) is refused when its converter is built, with the path to what can't be, before anything is
 * converted.
 *
 *     Hemera                      Lua
 *     bool, b8 to b64             boolean
 *     integers                    integer, range-checked when read ("value 300 doesn't fit u8")
 *     f16, f32, f64               float; an integer is read as one too
 *     string                      string, copied in; read as a view into Lua's string, or copied
 *     enum                        string, the member's name
 *     struct                      table with a key per field; reading is strict
 *     T?                          nil, or T
 *     T[n], T[], T[..]            sequence from 1
 *     tagged union                {kind = "Variant", value = ...}, or the bare name for a variant with no values
 *     a handle type (handles.hsc) its userdata, one per handle value
 *     Token (script.hsc)          the token's userdata, which await takes
 *     Value, Ref (value.hsc)      any Lua value, as read_value and new_ref take it and push_value and push_ref give it
 *
 * Reading is raw: metamethods aren't called, so a proxy reads as the empty table it is. A sequence's keys must be its
 * indexes from 1: a table with any other key is refused, not read as the part of it that's a sequence.
 *
 * Where a conversion loses something, or refuses:
 * - u64 (and u128, usize, uint) values above i64's largest don't push (OUT_OF_RANGE); Lua has no such integers.
 * - A float read into an f16 or f32 must fit one: a finite number past its largest is OUT_OF_RANGE (an infinity or
 *   NaN reads as itself); within range it's rounded to the nearest one.
 * - An enum whose members share a value pushes as the first such member's name; each name reads as its value.
 * - T? is nil for None. T?? is refused when its converter is built, as nil can't tell None from Some(None); a Value?
 *   or Ref? reads nil as None, so Some of a nil Value or Ref pushes as nil and reads back as None.
 * - A sequence of a type that can be nil (T?, Value, Ref) may hold nils: a view or dynamic array of one pushes with
 *   an n field, its count (as table.pack's), and reads n as its count when there is one (else its largest index).
 *   Its missing elements may be at most as many as those it has, plus MAX_SEQUENCE_HOLES.
 *
 * Which functions may be called where: reads (read_typed, read_as, free_typed) raise nothing, so the host calls them
 * anywhere, a host function or not. Pushes (push_typed, push_handle, push_action) call into Lua, which can raise (out
 * of memory): they're for a host function or a step run protected (protected, lua_cpcall), which passes the raise on;
 * at the host's top level, outside either, a raise has nowhere to go and ends the program, as any layer 1 call that
 * raises does there. From the top level, typed_value converts a value protected.
 */

/** The most nils a sequence of a type that can be nil may hold beyond as many as the values it has. */
MAX_SEQUENCE_HOLES :: 256

/** How deep a value may nest, in fields, elements and payloads, before converting it stops with TOO_DEEP. */
MAX_CONVERT_DEPTH :: 100

/** The most a ConvertError's message holds, in bytes; a longer one is cut short. */
MAX_MESSAGE_BYTES :: 480

/** The most fields a struct may have, using members' fields included, to be converted. */
MAX_STRUCT_FIELDS :: 256

/** Why a conversion failed. */
ConvertErrorKind :: enum {
    /**
     * Only inside a push: Lua raised (out of memory), and the push passes the raise on as its Thrown. No public
     * function gives a ConvertError of this kind.
     */
    RAISED,
    /** A Lua value of the wrong type: "Item.count: expected integer, got string". */
    WRONG_TYPE,
    /** A number that doesn't fit: "Item.count: value 300 doesn't fit u8", or a float with a fraction for an integer. */
    OUT_OF_RANGE,
    /** A table key that isn't one of the struct's fields, or a union table's kind and value. */
    UNKNOWN_KEY,
    /** A string that names no enum member or union variant; the message lists the valid ones. */
    UNKNOWN_NAME,
    /** A sequence whose length isn't a static array's count, or a variant's values. */
    WRONG_LENGTH,
    /** A type that can't be converted, refused as its converter was built: "Item.callback: functions can't be..." */
    UNCONVERTIBLE,
    /**
     * A struct with fields' defaults read where nothing gave its defaults (an element of a dynamic array): convert
     * its type through read_as[T] or prepare_type[T] first, which record them.
     */
    NEEDS_DEFAULTS,
    /** Nested deeper than MAX_CONVERT_DEPTH, as a Lua table that holds itself does. */
    TOO_DEEP,
    /** A handle type registered after a converter for it was built as a plain type. */
    ALREADY_CONVERTED,
    /** The host's allocator, context.allocator or the Vm's, couldn't give the memory. */
    OUT_OF_MEMORY,
}

/**
 * Why a conversion failed, with a message for people, held in the error itself so nothing needs freeing.
 */
ConvertError :: struct {
    /** What went wrong; never RAISED. */
    kind : ConvertErrorKind,
    /** How many bytes of text are the message, at most MAX_MESSAGE_BYTES. */
    count : usize,
    /**
     * The message's bytes, its first count: the path to what went wrong and what it was, like "AddNode.kind: expected
     * string, got number": the type's name, then ".field" for each field and "[i]" for each element (from 1, as Lua
     * counts).
     */
    text : u8[MAX_MESSAGE_BYTES],
}

/**
 * How a conversion failed inside, while it's being passed up: only its kind, as its message is written in the Path of
 * the conversion (Path.text), kept small so deep values don't need deep stacks. The public functions give a
 * ConvertError with the message, or for RAISED pass the raise on.
 */
ConvertFault :: struct {
    /** What went wrong. */
    kind : ConvertErrorKind,
}

/**
 * Make the ConvertError a fault stands for, with the message its path holds.
 *
 * @param path The conversion's path, whose text has the fault's message.
 * @param fault The fault, not RAISED.
 * @return The error.
 */
error_of :: fn(path : ptr[Path], fault : ConvertFault) -> ConvertError {
    return ConvertError.{kind = fault.kind, count = path.text.count, text = path.text.bytes}
}

/**
 * Give a ConvertError's message.
 *
 * @param error The error.
 * @return A view of its message, good while the error is; empty when it has none.
 */
convert_error_message :: fn(error : ptr[ConvertError]) -> string {
    if error.count == 0 || error.count > error.text.count {
        return ""
    }
    return string_of(&error.text[0], error.count)
}

/**
 * Raise a Lua error in L whose message is the position of the Lua code calling (luaL_where(L, 1)) and then the pieces
 * given, kept whole: unlike luaL_error's "%s", a '\0' in them doesn't end the message. For a host function, or a step
 * run protected.
 *
 * @param L The thread the host function runs on.
 * @param first The message's first piece.
 * @param second Its next piece, or empty.
 * @param third Its next piece, or empty.
 * @param fourth Its last piece, or empty.
 * @return Always the raise (an error), to return from the host function, as luaL_error's.
 */
raise_text :: fn(
    L : ptr[mut lua.lua_State],
    first : string,
    second : string = "",
    third : string = "",
    fourth : string = ""
) -> Result[i32, lua.Thrown] {
    push_text(L, first, second, third, fourth)?
    return lua.lua_error(L)
}

/**
 * Push what raise_text raises, as one string on top of L's stack, without raising it: for a raise that must free memory
 * its pieces are in first.
 *
 * @param L The thread.
 * @param first The message's first piece; the others as raise_text's.
 * @return Ok once the string is pushed.
 * @error Thrown No memory for it.
 */
push_text :: fn(
    L : ptr[mut lua.lua_State],
    first : string,
    second : string = "",
    third : string = "",
    fourth : string = ""
) -> Result[void, lua.Thrown] {
    lua.luaL_checkstack(L, 5, null)?
    lua.luaL_where(L, 1)?
    _ = lua.lua_pushlstring(L, first, first.count)?
    _ = lua.lua_pushlstring(L, second, second.count)?
    _ = lua.lua_pushlstring(L, third, third.count)?
    _ = lua.lua_pushlstring(L, fourth, fourth.count)?
    lua.lua_concat(L, 5)?
    return .Ok
}

/**
 * Raise a ConvertError in L, as a host function's error: its message after the position of the Lua code calling.
 *
 * @param L The thread the host function runs on.
 * @param error The error.
 * @return Always the raise.
 */
raise_convert_error :: fn(L : ptr[mut lua.lua_State], error : ConvertError) -> Result[i32, lua.Thrown] {
    held := error
    return raise_text(L, convert_error_message(&held))
}

/**
 * End a raise from a layer 1 call made while pushing, as a RAISED fault. Its status and error object stay recorded in
 * the thread (Thrown carries nothing of its own), and the push gives a Thrown again for them (raised_again): nothing
 * Lua runs between, so the raise is passed on, not lost.
 *
 * @param thrown The raise, ended.
 * @return The fault.
 */
raised_error :: fn(thrown : lua.Thrown) -> ConvertFault {
    lua.Thrown_release(thrown)
    return ConvertFault.{kind = .RAISED}
}

/**
 * The raise a RAISED fault ended (raised_error), given again for the push to return: the thread still holds its
 * status and error object, where luaD_rawrunprotected reads them.
 */
raised_again :: fn() -> lua.Thrown {
    return lua.Thrown.{}
}

/**
 * Pass a layer 1 call's raise on as a ConvertFault.
 *
 * @param result The call's result.
 * @return Ok as it was, or RAISED.
 */
lift :: fn(result : Result[void, lua.Thrown]) -> Result[void, ConvertFault] {
    owned := result
    match compiler.take(&owned) {
        case Ok => return .Ok
        case Error(thrown) => return .Error(raised_error(thrown))
    }
}

/**
 * Pass a layer 1 call's count or raise on as a ConvertFault.
 *
 * @param result The call's result.
 * @return Its value, or RAISED.
 */
lift_count :: fn(result : Result[i32, lua.Thrown]) -> Result[i32, ConvertFault] {
    owned := result
    match compiler.take(&owned) {
        case Ok(value) => return .Ok(value)
        case Error(thrown) => return .Error(raised_error(thrown))
    }
}

/**
 * Pass a layer 1 push's raise on as a ConvertFault, dropping the text it gives back.
 *
 * @param result The push's result.
 * @return Ok, or RAISED.
 */
lift_push :: fn(result #escaping : Result[string, lua.Thrown]) -> Result[void, ConvertFault] {
    owned := result
    match compiler.take(&owned) {
        case Ok => return .Ok
        case Error(thrown) => return .Error(raised_error(thrown))
    }
}

/**
 * Pass lua_newuserdatauv's block or raise on as a ConvertFault.
 *
 * @param result Its result.
 * @return The block, or RAISED.
 */
lift_bytes :: fn(result #escaping : Result[(mut u8[]), lua.Thrown]) -> Result[(mut u8[]), ConvertFault] {
    owned := result
    match compiler.take(&owned) {
        case Ok(bytes) => return .Ok(bytes)
        case Error(thrown) => return .Error(raised_error(thrown))
    }
}

/**
 * Pass lua_tolstring's text or raise on as a ConvertFault.
 *
 * @param result Its result.
 * @return The text, empty for none; or RAISED.
 */
lift_text :: fn(result #escaping : Result[string?, lua.Thrown]) -> Result[string, ConvertFault] {
    owned := result
    match compiler.take(&owned) {
        case Ok(text) => return .Ok(text or_else "")
        case Error(thrown) => return .Error(raised_error(thrown))
    }
}

/**
 * Pass token_at's token or raise on as a ConvertFault.
 *
 * @param result Its result.
 * @return The token, or null; or RAISED.
 */
lift_token :: fn(result : Result[Token?, lua.Thrown]) -> Result[Token?, ConvertFault] {
    owned := result
    match compiler.take(&owned) {
        case Ok(token) => return .Ok(token)
        case Error(thrown) => return .Error(raised_error(thrown))
    }
}

/** One step from a converted value's root to a part of it, for messages. */
PathSegment :: struct {
    /** A field's name, or a variant's; empty for an element. */
    name : string,
    /** An element's index, from 1 as Lua counts; unused for a field. */
    index : i64,
}

/** Where a converter is in the value it converts, as messages show it: the root type's name, then each step. */
Path :: struct #scoped {
    /** The name of what's converted, like an action's, for the message's start when root_type is null. */
    root : string,
    /** The type converted, whose name starts the message (message_add_type_name); null to use root. */
    root_type : ptr[compiler.TypeInfo]? = null,
    /** The steps, outermost first; the first depth of them, up to the array's count, are set. */
    segments : PathSegment[24],
    /** How many steps deep, which may be more than segments holds; those past it show as "...". */
    depth : usize,
    /** The message of the fault the conversion stopped with, written where it stopped. */
    text : MessageText,
}

/**
 * Step into a field, variant or element.
 *
 * @param path The path, one step deeper after.
 * @param name The field's or variant's name, for the program's life as type information is; empty for an element.
 * @param index The element's index from 1, when name is empty.
 * @return False when that's deeper than MAX_CONVERT_DEPTH; the path is a step deeper either way.
 */
path_enter :: fn(path : ptr[mut Path], name #escaping : string, index : i64) -> bool {
    if path.depth < path.segments.count {
        path.segments[path.depth] = PathSegment.{name = name, index = index}
    }
    path.depth += 1
    return path.depth <= MAX_CONVERT_DEPTH
}

/** Step back out of what path_enter stepped into. */
path_leave :: fn(path : ptr[mut Path]) {
    if path.depth > 0 {
        path.depth -= 1
    }
}

/** Text written into a fixed buffer, cut short when it's full. */
MessageText :: struct {
    /** The bytes so far; the first count are written. */
    bytes : u8[MAX_MESSAGE_BYTES],
    /** How many bytes are written, at most MAX_MESSAGE_BYTES. */
    count : usize,
}

/**
 * Add text to a message, as much of it as fits.
 *
 * @param text The message, count advanced.
 * @param piece The bytes to add; what doesn't fit is dropped.
 */
message_add :: fn(text : ptr[mut MessageText], piece : string) {
    for byte in string_bytes(piece) {
        if text.count >= text.bytes.count {
            return void
        }
        text.bytes[text.count] = byte
        text.count += 1
    }
}

/**
 * Add an integer, in decimal, to a message.
 *
 * @param text The message, count advanced.
 * @param value The integer, of any integer type up to 8 bytes.
 */
message_add_integer :: fn(text : ptr[mut MessageText], value : any) {
    storage : u8[24]
    written, valid :: reflection.as_text(value, storage)
    if valid {
        message_add(text, written)
    }
}

/**
 * Add a path to a message: its root, ".name" per field and "[i]" per element, and ": " after it.
 *
 * @param text The message, count advanced.
 * @param path The path, only read.
 */
message_add_path :: fn(text : ptr[mut MessageText], path : ptr[Path]) {
    match path.root_type {
        case Some(info) => message_add_type_name(text, info)
        case None => message_add(text, path.root)
    }
    for step in 0..<path.depth {
        if step >= path.segments.count {
            message_add(text, "...")
            break
        }
        segment :: path.segments[step]
        if segment.name.count > 0 {
            message_add(text, ".")
            message_add(text, segment.name)
        }
        else {
            message_add(text, "[")
            message_add_integer(text, segment.index)
            message_add(text, "]")
        }
    }
    message_add(text, ": ")
}

/**
 * Add a type's name to a message, as it's written: an alias's, struct's, enum's or union's own name, a number's or
 * string's (int, u8, f32, string), or an array's element type's name and then each dimension, outermost first:
 * "[3]" static, "[]" a view, "[..]" dynamic, like "TestNode[..]" or "int[2][]".
 *
 * @param text The message, count advanced.
 * @param info Any type's description.
 */
message_add_type_name :: fn(text : ptr[mut MessageText], info : ptr[compiler.TypeInfo]) {
    if info.variant != .ARRAY {
        message_add(text, type_name(info))
        return void
    }
    array_info :: cast[ptr[compiler.TypeInfoArray]](info)
    message_add_type_name(text, array_info.base_type)
    for &shape in array_info.dimensions {
        if shape.type == .STATIC {
            message_add(text, "[")
            message_add_integer(text, shape.count)
            message_add(text, "]")
        }
        else if shape.type == .VIEW {
            message_add(text, "[]")
        }
        else {
            message_add(text, "[..]")
        }
    }
}

/**
 * Make the fault whose message was written in its path's text.
 *
 * @param kind What went wrong.
 * @return The fault.
 */
message_error :: fn(kind : ConvertErrorKind) -> ConvertFault {
    return ConvertFault.{kind = kind}
}

/**
 * Start a fault's message in a path: empty it, then write the path.
 *
 * @param path The path, its text rewritten.
 * @return The text, to add the detail to.
 */
begin_message :: fn(path : ptr[mut Path]) -> ptr[mut MessageText] {
    path.text.count = 0
    text :: &path.text
    message_add_path(text, path)
    return text
}

/**
 * Make a fault at a path, its message (in the path's text) the path and then up to three pieces of detail.
 *
 * @param kind What went wrong.
 * @param path Where, only read.
 * @param first The detail's start, like "expected string, got ".
 * @param second More detail, or empty.
 * @param third More detail, or empty.
 * @param fourth More detail, or empty.
 * @return The error.
 */
path_error :: fn(
    kind : ConvertErrorKind,
    path : ptr[mut Path],
    first : string,
    second : string = "",
    third : string = "",
    fourth : string = ""
) -> ConvertFault {
    text :: begin_message(path)
    message_add(text, first)
    message_add(text, second)
    message_add(text, third)
    message_add(text, fourth)
    return message_error(kind)
}

/** Make the error for a path that's nested deeper than MAX_CONVERT_DEPTH. */
too_deep_error :: fn(path : ptr[mut Path]) -> ConvertFault {
    return path_error(.TOO_DEEP, path, "nested deeper than 100 levels")
}

/** Which way a Converter converts a value, by what kind of type it is. */
ConverterKind :: enum {
    /** bool and b8 to b64: a boolean. */
    BOOLEAN,
    /** An integer of up to 16 bytes in the target's byte order: an integer. */
    INTEGER,
    /** f16, f32 or f64 in the target's byte order: a float. */
    FLOAT,
    /** string: a string. */
    STRING,
    /** An enum: its member's name. */
    ENUM,
    /** A struct that isn't #union: a table with its fields. */
    STRUCT,
    /** T?: nil or T. */
    OPTIONAL,
    /** One dimension of an array, a static one, a view or a dynamic array: a sequence. */
    ARRAY,
    /** A tagged union: {kind = name, value = ...} or the bare name. */
    UNION,
    /** A handle type registered with register_handle_type: its userdata, one per handle value. */
    HANDLE,
    /** script.hsc's Token: the token's userdata (push_token, token_at). */
    TOKEN,
    /** value.hsc's Value: any Lua value (push_value, read_value). */
    VALUE,
    /** value.hsc's Ref: any Lua value, pinned (push_ref, new_ref). */
    REF,
}

/** A struct's field as a converter sees it, or one of a variant's values. */
FieldConverter :: struct {
    /** The field's name, for the program's life as type information is; empty for a variant's value. */
    name : string,
    /** Its byte offset from the start of the struct or union. */
    offset : usize,
    /** How its value converts. */
    converter : ptr[mut Converter],
}

/** A tagged union's variant as a converter sees it. */
VariantConverter :: struct {
    /** Its name, which is its kind in Lua. */
    name : string,
    /** Its values in order, each with its offset; none for a variant without values. */
    values : FieldConverter[],
}

/**
 * How values of one type convert, built once from its TypeInfo and kept in the Vm's ConvertState until it closes.
 * Which fields mean something depends on kind.
 */
Converter :: struct {
    /** How it converts. */
    kind : ConverterKind,
    /** The type's description, aliases followed. */
    info : ptr[compiler.TypeInfo],
    /** The type as it was asked for, aliases kept, whose name starts a message (Path.root_type). */
    named : ptr[compiler.TypeInfo],
    /** Its key in ConvertState.converters, the description of the type as it was asked for; 0 for inner dimensions. */
    key : uintptr,
    /** The type's name for messages, like "AddNode", "u8" or "Item[]", for the program's life. */
    name : string,
    /** The size of a value in bytes. */
    size : usize,
    /** The alignment a value needs in bytes, a power of two, for an array's block. */
    alignment : usize,
    /** INTEGER: whether it holds negative numbers. */
    is_signed : bool,
    /** STRUCT: its fields, a using member's own fields in its place. */
    fields : FieldConverter[],
    /** UNION: its variants, in tag order. */
    variants : VariantConverter[],
    /** ARRAY: the element's converter (the next dimension's, or the base type's); OPTIONAL: the payload's. */
    element : ptr[mut Converter]?,
    /** ARRAY: whether it's static, a view or dynamic. */
    array_type : compiler.ArrayType,
    /** ARRAY: a static array's element count; 0 for others. */
    count : usize,
    /** ARRAY: the bytes from one element to the next. */
    element_size : usize,
    /** OPTIONAL: the payload's offset. */
    payload_offset : usize,
    /** OPTIONAL and UNION: the tag's size in bytes, at offset 0. */
    tag_size : usize,
    /**
     * STRUCT: whether its start isn't all zeros: a field has a default, here or in a struct or static array it holds
     * in place. Such a struct read where nothing gave its defaults needs its image (defaults).
     */
    needs_defaults : bool,
    /** STRUCT that needs_defaults: what a value starts as, once prepare_type or read recorded it; null until then. */
    defaults : rawptr?,
    /** Whether prepare_type has recorded the defaults of every struct type it holds. */
    prepared : bool,
    /**
     * Whether a value holds what a read owns, to free: a view or dynamic array, a Value or a Ref (true too while it's
     * unknown, for a type holding itself through an array).
     */
    owns : bool,
    /** Whether a value may hold a string (true too while it's unknown, as owns). */
    has_strings : bool,
    /** Whether the converter is whole: its owns and has_strings are known. */
    built : bool,
    /** HANDLE: the registry reference of its metatable. */
    metatable : i32,
    /** HANDLE: the registry reference of its cache, a table of the live userdata by their bytes, its values weak. */
    cache : i32,
}

/** Hash a type's description's address, for ConvertState's maps. */
hash_type_key :: fn(key : uintptr) -> u64 {
    return maps.hash_integer(key)
}

/**
 * What the converter keeps in a Vm: the converters built, by type, and what each needs. Zeroed, it's empty; its
 * memory comes from allocator, and release_convert_state gives it back.
 */
ConvertState :: struct {
    /** Where converters, their tables and default images come from: the Vm's allocator. */
    allocator : runtime.Allocator,
    /** Each type's converter, by its description's address. */
    converters : maps.HashMap[uintptr, ptr[mut Converter], hash_type_key],
    /** Every converter made, inner dimensions too, in the order they were made, to free them. */
    made : ptr[mut Converter][..],
    /** Default images recorded by prepare_type, by type, for converters built later. */
    defaults : maps.HashMap[uintptr, rawptr, hash_type_key],
    /** The sizes and alignments of defaults' images, by type, to free them with. */
    default_sizes : maps.HashMap[uintptr, usize, hash_type_key],
    /** The blocks of the arrays default images' views point to: the images' own copies (keep_default_arrays). */
    default_blocks : DefaultBlock[..],
    /** The actions bound (actions.hsc), each by its index. */
    actions : ptr[mut ActionBinding][..],
    /** The memory of the action calls running (actions.hsc), from allocator. */
    scratch : Scratch,
}

/**
 * Find the ConvertState of the Vm a thread belongs to.
 *
 * @param L Any thread of a Vm.
 * @return Its state, in the Vm's HostState, good until the Vm closes.
 */
convert_state_of :: fn(L : ptr[mut lua.lua_State]) -> ptr[mut ConvertState] {
    return &host_of(L).convert
}

/** Set up vm's HostState.convert, empty, its memory from the Vm's allocator; open_vm calls it. */
open_convert_state :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    vm.host.convert = ConvertState.{allocator = vm.host.allocator, scratch = Scratch.{backing = vm.host.allocator}}
    return .Ok
}

/**
 * Free what vm's HostState.convert holds; close_vm calls it before the Lua state closes. Nothing Lua still runs needs
 * it: a handle type's __gc keeps its release function in a userdata of its own.
 */
close_convert_state :: fn(vm : ptr[mut Vm]) {
    release_convert_state(&vm.host.convert)
}

/**
 * Free everything a ConvertState holds: its converters, default images and actions.
 *
 * @param state The state, empty after, as if zeroed.
 */
release_convert_state :: fn(state : ptr[mut ConvertState]) {
    push_context convert_context (allocator = state.allocator) {
        for converter in state.made {
            free_converter(converter)
        }
        runtime.array_free(&state.made)
        index : usize = 0
        loop {
            entry :: maps.map_next(&state.defaults, &index) or_break
            size :: maps.map_get(&state.default_sizes, entry.key) or_else 0
            info :: cast[ptr[compiler.TypeInfo]](entry.key)
            free_block(entry.value^, size, default_alignment(info))
        }
        maps.map_free(&state.defaults)
        maps.map_free(&state.default_sizes)
        for block in state.default_blocks {
            free_block(block.data, block.size, block.alignment)
        }
        runtime.array_free(&state.default_blocks)
        maps.map_free(&state.converters)
        for binding in state.actions {
            free_action_binding(binding)
        }
        runtime.array_free(&state.actions)
        free_scratch(&state.scratch)
    }
}

/**
 * Free one converter and the tables it owns, with context.allocator.
 *
 * @param converter A converter from new_converter; freed.
 */
free_converter :: fn(converter : ptr[mut Converter]) {
    for variant in converter.variants {
        runtime.free_array(variant.values)
    }
    runtime.free_array(converter.variants)
    runtime.free_array(converter.fields)
    runtime.free(converter)
}

/**
 * Allocate a block of bytes, zeroed, from context.allocator.
 *
 * @param size How many bytes; 0 gives null.
 * @param alignment Its alignment, a power of two.
 * @return The block, or null without the memory (or for 0 bytes).
 */
allocate_block :: fn(size : usize, alignment : usize) -> mut rawptr {
    if size == 0 {
        return null
    }
    memory, error :: context.allocator.function(context.allocator.data, size, alignment, null, 0)
    if error != null || memory.count < size {
        return null
    }
    intrinsics.mem_zero(cast[mut rawptr](memory.data), size)
    return cast[mut rawptr](memory.data)
}

/**
 * Give a block from allocate_block back to context.allocator.
 *
 * @param block The block; null does nothing.
 * @param size Its size, as allocated.
 * @param alignment Its alignment, as allocated.
 */
free_block :: fn(block : rawptr, size : usize, alignment : usize) {
    if block == null || size == 0 {
        return void
    }
    context.allocator.function(context.allocator.data, 0, alignment, block, size)
}

/**
 * Find a type's natural alignment from its description, for blocks of its values.
 *
 * @param info Any type's description.
 * @return Its alignment in bytes, a power of two from 1 to 16.
 */
default_alignment :: fn(info : ptr[compiler.TypeInfo]) -> usize {
    base :: reflection.unaliased(info)
    if base.variant == .STRUCT {
        return cast[ptr[compiler.TypeInfoStruct]](base).alignment
    }
    if base.variant == .ARRAY {
        array_info :: cast[ptr[compiler.TypeInfoArray]](base)
        if array_info.dimensions.count > 0 && array_info.dimensions[0].type == .STATIC {
            return default_alignment(array_info.base_type)
        }
        return 8
    }
    if base.variant == .UNION {
        union_info :: cast[ptr[compiler.TypeInfoUnion]](base)
        alignment : usize = 1
        if union_info.tag_type is_some {
            alignment = default_alignment(union_info.tag_type or_else type_info_of(u8))
        }
        for &variant in union_info.variants {
            for type in variant.types {
                own :: default_alignment(type)
                if own > alignment {
                    alignment = own
                }
            }
        }
        return alignment
    }
    if base.variant == .STRING || base.variant == .ANY {
        return 8
    }
    alignment : usize = 1
    loop {
        if alignment >= base.size || alignment >= 16 {
            break
        }
        alignment *= 2
    }
    return alignment
}

/**
 * Find a type's name for messages.
 *
 * @param info Any type's description.
 * @return An alias's, struct's, enum's or union's own name; a number's or string's as written (int, u8, f32, string);
 *     "array" for arrays (message_add_type_name writes them out, as T[3], T[] or T[..]); or the kind of type, like
 *     "function".
 */
type_name :: fn(info : ptr[compiler.TypeInfo]) -> string {
    if info.variant == .ALIAS {
        return cast[ptr[compiler.TypeInfoAlias]](info).name
    }
    if info.variant == .STRUCT {
        name :: cast[ptr[compiler.TypeInfoStruct]](info).name
        return if name.count > 0 { name } else { "struct" }
    }
    if info.variant == .ENUM {
        return cast[ptr[compiler.TypeInfoEnum]](info).name
    }
    if info.variant == .UNION {
        name :: cast[ptr[compiler.TypeInfoUnion]](info).name
        return if name.count > 0 { name } else { "union" }
    }
    if info.variant == .INTEGER {
        return integer_name(info)
    }
    if info.variant == .FLOAT {
        return if info.size == 2 { "f16" } else if info.size == 4 { "f32" } else { "f64" }
    }
    if info.variant == .BOOLEAN {
        return "bool"
    }
    if info.variant == .STRING {
        return "string"
    }
    if info.variant == .ARRAY {
        return "array"
    }
    if info.variant == .FUNCTION {
        return "function"
    }
    if info.variant == .POINTER {
        return "pointer"
    }
    if info.variant == .ANY {
        return "any"
    }
    return "value"
}

/**
 * Name an integer type as it's written.
 *
 * @param info An integer's description.
 * @return int, uint, usize or uintptr when it's one of those, otherwise i8 to i128 or u8 to u128 by size and sign.
 */
integer_name :: fn(info : ptr[compiler.TypeInfo]) -> string {
    if info == type_info_of(int) {
        return "int"
    }
    if info == type_info_of(uint) {
        return "uint"
    }
    if info == type_info_of(usize) {
        return "usize"
    }
    if info == type_info_of(uintptr) {
        return "uintptr"
    }
    signed :: cast[ptr[compiler.TypeInfoInteger]](info).is_signed
    size :: info.size
    if size == 1 {
        return if signed { "i8" } else { "u8" }
    }
    if size == 2 {
        return if signed { "i16" } else { "u16" }
    }
    if size == 4 {
        return if signed { "i32" } else { "u32" }
    }
    if size == 8 {
        return if signed { "i64" } else { "u64" }
    }
    return if signed { "i128" } else { "u128" }
}

/**
 * Find or build the converter for a type, caching it.
 *
 * A build that fails leaves nothing behind: every converter it made is taken out of the cache and freed, so a later
 * call tries again (and fails the same way).
 *
 * @param state The Vm's state; its allocator is used for what's built.
 * @param info The type's description, from type_info_of.
 * @return The converter, good until the Vm closes.
 * @error UNCONVERTIBLE The type is, or holds, one that can't be converted; the message has the path to it.
 * @error OUT_OF_MEMORY The Vm's allocator had no memory for the converter.
 */
converter_for :: fn(
    state : ptr[mut ConvertState],
    info #escaping : ptr[compiler.TypeInfo]
) -> Result[ptr[mut Converter], ConvertError] {
    found :: maps.map_get(&state.converters, cast[uintptr](info))
    if found is_some {
        return .Ok(found or_else bit_cast[ptr[mut Converter]](info))
    }
    start :: state.made.count
    path := Path.{root_type = info}
    built : Result[ptr[mut Converter], ConvertFault]
    push_context convert_context (allocator = state.allocator) {
        built = build_converter(state, info, &path)
    }
    match built {
        case Ok(converter) => return .Ok(converter)
        case Error(fault) => {
            undo_converters(state, start)
            return .Error(error_of(&path, fault))
        }
    }
}

/**
 * Take the converters made since a point out of the cache, and free them.
 *
 * @param state The state; its made list is cut back to start.
 * @param start How many converters there were before the build being undone.
 */
undo_converters :: fn(state : ptr[mut ConvertState], start : usize) {
    push_context convert_context (allocator = state.allocator) {
        made :: state.made
        for index in start..<made.count {
            converter :: made[index]
            if converter.key != 0 {
                _ = maps.map_remove(&state.converters, converter.key)
            }
            free_converter(converter)
        }
        if start <= state.made.count {
            runtime.array_resize(&state.made, start)
        }
    }
}

/**
 * Make a converter, in the cache under key when key isn't 0, and in made.
 *
 * Called with the Vm's allocator as context.allocator.
 *
 * @param state The state.
 * @param key The type's description's address, or 0 for one not cached (an inner dimension).
 * @param info The type's description, aliases followed.
 * @param name Its name for messages.
 * @param path Where it is, for the error.
 * @return The converter, zeroed but for those, kind BOOLEAN until it's set.
 * @error OUT_OF_MEMORY No memory for it, or for the cache to grow.
 */
new_converter :: fn(
    state : ptr[mut ConvertState],
    key : uintptr,
    info #escaping : ptr[compiler.TypeInfo],
    name #escaping : string,
    path : ptr[mut Path]
) -> Result[ptr[mut Converter], ConvertFault] {
    converter, failure :: runtime.new_aligned(Converter, align_of(Converter))
    if failure != null {
        return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for a converter"))
    }
    converter.info = info
    converter.named = info
    converter.key = key
    converter.name = name
    converter.size = info.size
    converter.alignment = default_alignment(info)
    array_add(&state.made, converter)
    if key != 0 && maps.map_try_put(&state.converters, key, converter) != null {
        return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for a converter"))
    }
    return .Ok(converter)
}

/**
 * Build a type's converter and those of every type it holds, or find it in the cache.
 *
 * Called with the Vm's allocator as context.allocator. A type that holds itself through an array finds its own
 * converter in the cache while it's being built.
 *
 * @param state The state.
 * @param info The type's description.
 * @param path Where the type is in the one being built, for messages; as it was after.
 * @return The converter.
 * @error UNCONVERTIBLE The type is, or holds, one that can't be converted.
 * @error OUT_OF_MEMORY No memory.
 */
build_converter :: fn(
    state : ptr[mut ConvertState],
    info #escaping : ptr[compiler.TypeInfo],
    path : ptr[mut Path]
) -> Result[ptr[mut Converter], ConvertFault] {
    key :: cast[uintptr](info)
    found :: maps.map_get(&state.converters, key)
    if found is_some {
        return .Ok(found or_else bit_cast[ptr[mut Converter]](info))
    }
    base :: reflection.unaliased(info)
    variant :: base.variant
    if variant == .ARRAY {
        array :: build_array_converter(state, key, cast[ptr[compiler.TypeInfoArray]](base), 0, path)?
        array.named = info
        return .Ok(array)
    }
    special :: special_kind(base)
    if special is_some {
        converter :: new_converter(state, key, base, type_name(info), path)?
        converter.named = info
        converter.kind = special or_else .VALUE
        converter.owns = converter.kind != .TOKEN
        converter.built = true
        return .Ok(converter)
    }
    refusal :: refusal_reason(base)
    if refusal.count > 0 {
        return .Error(path_error(.UNCONVERTIBLE, path, refusal))
    }
    converter :: new_converter(state, key, base, type_name(info), path)?
    converter.named = info
    if variant == .BOOLEAN {
        converter.kind = .BOOLEAN
    }
    else if variant == .INTEGER {
        converter.kind = .INTEGER
        converter.is_signed = cast[ptr[compiler.TypeInfoInteger]](base).is_signed
    }
    else if variant == .FLOAT {
        converter.kind = .FLOAT
    }
    else if variant == .STRING {
        converter.kind = .STRING
        converter.has_strings = true
    }
    else if variant == .ENUM {
        converter.kind = .ENUM
    }
    else if variant == .STRUCT {
        converter.kind = .STRUCT
        fields : FieldConverter[..]
        needs_defaults := false
        match add_struct_fields(state, cast[ptr[compiler.TypeInfoStruct]](base), 0, &fields, &needs_defaults, path) {
            case Ok => {}
            case Error(error) => {
                runtime.array_free(&fields)
                return .Error(error)
            }
        }
        // A block of exactly the fields, as free_converter frees a view by its count
        exact, failure :: runtime.new_array(FieldConverter, fields.count)
        if failure != null || exact.count < fields.count {
            runtime.array_free(&fields)
            return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for a converter"))
        }
        for &field, at in fields {
            if at < exact.count {
                exact[at] = field^
            }
        }
        runtime.array_free(&fields)
        converter.fields = exact
        for &field in exact {
            converter.owns = converter.owns || owns_of(field.converter)
            converter.has_strings = converter.has_strings || has_strings_of(field.converter)
        }
        converter.needs_defaults = needs_defaults
        if needs_defaults {
            converter.defaults = maps.map_get(&state.defaults, key) or_else null
        }
    }
    else if variant == .UNION {
        build_union_converter(state, converter, cast[ptr[compiler.TypeInfoUnion]](base), path)?
        payload :: converter.element or_else converter
        if converter.kind == .OPTIONAL {
            converter.owns = owns_of(payload)
            converter.has_strings = has_strings_of(payload)
        }
        for &variant_converter in converter.variants {
            for &value in variant_converter.values {
                converter.owns = converter.owns || owns_of(value.converter)
                converter.has_strings = converter.has_strings || has_strings_of(value.converter)
            }
        }
    }
    converter.built = true
    return .Ok(converter)
}

/** A converter's owns, or true while it's still being built (a type holding itself through an array). */
owns_of :: fn(converter : ptr[Converter]) -> bool {
    return converter.owns || !converter.built
}

/** A converter's has_strings, or true while it's still being built. */
has_strings_of :: fn(converter : ptr[Converter]) -> bool {
    return converter.has_strings || !converter.built
}

/**
 * Tell whether a type is one of lua_host's own that convert as themselves: Token, Value or Ref.
 *
 * @param base A type's description, aliases followed.
 * @return TOKEN, VALUE or REF; null for any other type.
 */
special_kind :: fn(base : ptr[compiler.TypeInfo]) -> ConverterKind? {
    if base == reflection.unaliased(type_info_of(Token)) {
        return .TOKEN
    }
    if base == reflection.unaliased(type_info_of(Value)) {
        return .VALUE
    }
    if base == reflection.unaliased(type_info_of(Ref)) {
        return .REF
    }
    return null
}

/**
 * Tell whether nil is one of a converter's values, so a sequence of it may hold nils and an optional of it can't tell
 * its None from its Some.
 *
 * @param converter Any converter.
 * @return True for T?, Value and Ref.
 */
can_be_nil :: fn(converter : ptr[Converter]) -> bool {
    return converter.kind == .OPTIONAL || converter.kind == .VALUE || converter.kind == .REF
}

/**
 * Say why a type can't be converted, if it can't, looking only at the type itself (not what it holds).
 *
 * @param base A type's description, aliases followed.
 * @return Why, for a message after its path, like "functions can't be converted"; empty if it can be.
 */
refusal_reason :: fn(base : ptr[compiler.TypeInfo]) -> string {
    variant :: base.variant
    if variant == .ANY {
        return "any can't be converted"
    }
    if variant == .POINTER {
        return "pointers can't be converted"
    }
    if variant == .FUNCTION {
        return "functions can't be converted"
    }
    if variant == .TYPE {
        return "type values can't be converted"
    }
    if variant == .VOID {
        return "void can't be converted"
    }
    if variant == .CHAR {
        return "char can't be converted: use a string"
    }
    if variant == .COMPLEX || variant == .QUATERNION || variant == .VECTOR || variant == .MATRIX {
        return "complex numbers, quaternions, vectors and matrices can't be converted"
    }
    if variant == .INTEGER {
        if cast[ptr[compiler.TypeInfoInteger]](base).endianness != .SYSTEM {
            return "integers in a fixed byte order can't be converted"
        }
        if base.size > 16 {
            return "integers wider than 16 bytes can't be converted"
        }
    }
    if variant == .FLOAT {
        if cast[ptr[compiler.TypeInfoFloat]](base).endianness != .SYSTEM {
            return "floats in a fixed byte order can't be converted"
        }
        if base.size > 8 {
            return "floats wider than f64 can't be converted"
        }
    }
    if variant == .STRING && cast[ptr[compiler.TypeInfoString]](base).is_raw {
        return "cstrings can't be converted: use a string"
    }
    if variant == .STRUCT && cast[ptr[compiler.TypeInfoStruct]](base).is_union {
        return "#union structs can't be converted, as which member is in use isn't known"
    }
    if variant == .UNION {
        union_info :: cast[ptr[compiler.TypeInfoUnion]](base)
        if union_info.null_is_none {
            return "optional pointers can't be converted"
        }
        if union_info.tag_type is_none {
            return "unions without a tag can't be converted"
        }
    }
    if variant == .ENUM {
        backing :: reflection.unaliased(cast[ptr[compiler.TypeInfoEnum]](base).backing_type)
        if backing.size > 16 {
            return "enums backed by more than 16 bytes can't be converted"
        }
    }
    return ""
}

/**
 * Add a struct's fields to a list, each with its converter, and a using member's own fields in its place.
 *
 * Called with the Vm's allocator as context.allocator.
 *
 * @param state The state.
 * @param info The struct's description.
 * @param offset Where the struct starts in the one whose fields these are: 0, or a using member's offset.
 * @param fields The list, added to; it's context.allocator's.
 * @param needs_defaults Set true when a field has a default, or holds in place a struct or static array that does.
 * @param path Where the struct is, for messages.
 * @error UNCONVERTIBLE A field's type can't be converted, or there are more than MAX_STRUCT_FIELDS.
 * @error OUT_OF_MEMORY No memory.
 */
add_struct_fields :: fn(
    state : ptr[mut ConvertState],
    info : ptr[compiler.TypeInfoStruct],
    offset : usize,
    fields : ptr[mut FieldConverter[..]],
    needs_defaults : ptr[mut bool],
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    for &member in info.members {
        if member.has_value {
            needs_defaults^ = true
        }
        member_base :: reflection.unaliased(member.member_type)
        if member.is_using && member_base.variant == .STRUCT {
            add_struct_fields(
                state,
                cast[ptr[compiler.TypeInfoStruct]](member_base),
                offset + member.offset,
                fields,
                needs_defaults,
                path
            )?
            continue
        }
        if !path_enter(path, member.name, 0) {
            path_leave(path)
            return .Error(too_deep_error(path))
        }
        built :: build_converter(state, member.member_type, path)
        path_leave(path)
        converter :: built?
        if holds_defaults(converter) {
            needs_defaults^ = true
        }
        if fields.count >= MAX_STRUCT_FIELDS {
            return .Error(path_error(.UNCONVERTIBLE, path, "structs with more than 256 fields can't be converted"))
        }
        array_add(fields, FieldConverter.{name = member.name, offset = offset + member.offset, converter = converter})
    }
    return .Ok
}

/**
 * Tell whether a value's start, held in place, isn't all zeros: a struct that needs defaults, or a static array of
 * one.
 *
 * @param converter The value's converter, possibly still being built (whose needs_defaults isn't known yet; a type
 *     can't hold itself in place, so that never matters).
 * @return True if it needs its default image to start.
 */
holds_defaults :: fn(converter : ptr[Converter]) -> bool {
    if converter.kind == .STRUCT {
        return converter.needs_defaults
    }
    if converter.kind == .ARRAY && converter.array_type == .STATIC {
        element :: converter.element or_return false
        return holds_defaults(element)
    }
    return false
}

/**
 * Build the converter of one dimension of an array, and those inside it.
 *
 * Called with the Vm's allocator as context.allocator.
 *
 * @param state The state.
 * @param key The cache key for the outermost dimension; inner ones pass 0.
 * @param info The array's description, all its dimensions.
 * @param dimension Which dimension, from 0 for the outermost.
 * @param path Where the array is, for messages.
 * @return The dimension's converter.
 * @error UNCONVERTIBLE The element type can't be converted.
 * @error OUT_OF_MEMORY No memory.
 */
build_array_converter :: fn(
    state : ptr[mut ConvertState],
    key : uintptr,
    info #escaping : ptr[compiler.TypeInfoArray],
    dimension : usize,
    path : ptr[mut Path]
) -> Result[ptr[mut Converter], ConvertFault] {
    if dimension >= info.dimensions.count {
        return build_converter(state, info.base_type, path)
    }
    shape :: info.dimensions[dimension]
    converter :: new_converter(state, key, cast[ptr[compiler.TypeInfo]](info), "array", path)?
    converter.kind = .ARRAY
    converter.array_type = shape.type
    converter.count = shape.count
    converter.element_size = reflection.dimension_element_size(info, dimension)
    if shape.type == .STATIC {
        converter.size = shape.count * converter.element_size
        converter.alignment = default_alignment(info.base_type)
    }
    else {
        converter.size = if shape.type == .VIEW { size_of(runtime.ArrayView) } else { size_of(runtime.ResizableArray) }
        converter.alignment = 8
    }
    if !path_enter(path, "", 1) {
        path_leave(path)
        return .Error(too_deep_error(path))
    }
    built :: build_array_converter(state, 0, info, dimension + 1, path)
    path_leave(path)
    element :: built?
    converter.element = element
    converter.owns = shape.type != .STATIC || owns_of(element)
    converter.has_strings = has_strings_of(element)
    converter.built = true
    return .Ok(converter)
}

/**
 * Fill in a union's converter: OPTIONAL for an Optional[T], UNION for any other tagged union.
 *
 * Called with the Vm's allocator as context.allocator.
 *
 * @param state The state.
 * @param converter The union's converter, new.
 * @param info The union's description, which has a tag.
 * @param path Where the union is, for messages.
 * @error UNCONVERTIBLE A variant's value can't be converted.
 * @error OUT_OF_MEMORY No memory.
 */
build_union_converter :: fn(
    state : ptr[mut ConvertState],
    converter : ptr[mut Converter],
    info : ptr[compiler.TypeInfoUnion],
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    tag :: info.tag_type or_else type_info_of(u8)
    converter.tag_size = tag.size
    variants :: info.variants
    if is_optional(info) && variants.count == 2 {
        some :: &variants[1]
        offsets :: some.offsets
        types :: some.types
        if offsets.count < 1 || types.count < 1 {
            return .Error(path_error(.UNCONVERTIBLE, path, "an optional without a value")) // Unreachable: is_optional
        }
        converter.kind = .OPTIONAL
        converter.payload_offset = offsets[0]
        payload :: build_converter(state, types[0], path)?
        converter.element = payload
        if payload.kind == .OPTIONAL {
            return .Error(path_error(.UNCONVERTIBLE, path, "T?? can't be converted: nil can't tell None from Some(None)"))
        }
        return .Ok
    }
    converter.kind = .UNION
    made, failure :: runtime.new_array(VariantConverter, variants.count)
    if failure != null {
        return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for a converter"))
    }
    converter.variants = made
    for &variant, index in variants {
        values, values_failure :: runtime.new_array(FieldConverter, variant.types.count)
        if values_failure != null {
            return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for a converter"))
        }
        if index < made.count {
            made[index] = VariantConverter.{name = variant.name, values = values}
        }
        if !path_enter(path, variant.name, 0) {
            path_leave(path)
            return .Error(too_deep_error(path))
        }
        for type, at in variant.types {
            built :: build_converter(state, type, path)
            match built {
                case Ok(value) => {
                    if at < values.count && at < variant.offsets.count {
                        values[at] = FieldConverter.{offset = variant.offsets[at], converter = value}
                    }
                }
                case Error(error) => {
                    path_leave(path)
                    return .Error(error)
                }
            }
        }
        path_leave(path)
    }
    return .Ok
}

/**
 * Tell whether a union is shaped as an Optional[T] is, by its variants rather than its name: None without values,
 * then Some with one. Any union of that shape converts as nil or its value, as T? does.
 *
 * @param info A union's description, with a tag.
 * @return True when it has exactly those two variants, in that order.
 */
is_optional :: fn(info : ptr[compiler.TypeInfoUnion]) -> bool {
    variants :: info.variants
    if variants.count != 2 {
        return false
    }
    for &variant, at in variants {
        named :: if at == 0 { "None" } else { "Some" }
        if variant.name != named || variant.types.count != at || variant.offsets.count != at {
            return false
        }
    }
    return true
}

/**
 * Record what a type's values start as, for converters that need it (Converter.defaults); prepare_type's generated
 * code calls it for each struct type with defaults that a type holds.
 *
 * @param state The Vm's state.
 * @param info The type's description.
 * @param size The image's size, the type's.
 * @param store Writes the type's start into a block of size bytes, its arrays made the image's own in the blocks list:
 *     an instance of store_defaults_of. False when there wasn't the memory; the type then isn't recorded.
 */
record_defaults :: fn(
    state : ptr[mut ConvertState],
    info : ptr[compiler.TypeInfo],
    size : usize,
    store : (fn(target : mut rawptr, blocks : ptr[mut DefaultBlock[..]]) -> bool)
) {
    key :: cast[uintptr](info)
    if maps.map_has(&state.defaults, key) {
        return void
    }
    push_context convert_context (allocator = state.allocator) {
        image :: allocate_block(size, default_alignment(info))
        if image == null {
            return void
        }
        if !store(image, &state.default_blocks) {
            free_block(image, size, default_alignment(info))
            return void
        }
        if maps.map_try_put(&state.defaults, key, cast[rawptr](image)) != null {
            free_block(image, size, default_alignment(info))
            return void
        }
        if maps.map_try_put(&state.default_sizes, key, size) != null {
            _ = maps.map_remove(&state.defaults, key)
            free_block(image, size, default_alignment(info))
            return void
        }
        match maps.map_get(&state.converters, key) {
            case Some(converter) => converter.defaults = cast[rawptr](image)
            case None => {}
        }
    }
}

/** A block a default image's view points to, for release_convert_state to free. */
DefaultBlock :: struct {
    data : mut rawptr,
    size : usize,
    alignment : usize,
}

/**
 * Write a type's defaults into a block: what record_defaults is given, one instance per type.
 *
 * The arrays a view field's default points to are made where the defaults are stored, on this function's stack (an
 * array literal, or a named constant's), so they're copied before it returns: the image is kept past it.
 *
 * @tparam T The type.
 * @param target A block of size_of(T) bytes, aligned for T, overwritten.
 * @param blocks Where the copies' blocks are listed, allocated from context.allocator.
 * @return False when there wasn't the memory for a copy; the image's views are then empty, and it's to be dropped.
 */
store_defaults_of :: fn[T](target : mut rawptr, blocks : ptr[mut DefaultBlock[..]]) -> bool {
    intrinsics.store_defaults(cast[ptr[mut T]](target))
    return keep_default_arrays(type_info_of(T), target, blocks)
}

/**
 * Copy the arrays a default image's views point to into blocks of its own, at any depth (store_defaults_of).
 *
 * @param info The value's type's description.
 * @param data Where the value is, in the image.
 * @param blocks Where each copy's block is listed, allocated from context.allocator.
 * @return False when there wasn't the memory for one; that view is then empty.
 */
keep_default_arrays :: fn(info : ptr[compiler.TypeInfo], data : mut rawptr, blocks : ptr[mut DefaultBlock[..]]) -> bool {
    base :: reflection.unaliased(info)
    kept := true
    if base.variant == .STRUCT {
        struct_info :: cast[ptr[compiler.TypeInfoStruct]](base)
        if struct_info.is_union {
            return true
        }
        for &member in struct_info.members {
            if !keep_default_arrays(member.member_type, data + member.offset, blocks) {
                kept = false
            }
        }
        return kept
    }
    if base.variant != .ARRAY {
        return true
    }
    array_info :: cast[ptr[compiler.TypeInfoArray]](base)
    if array_info.dimensions.count == 0 {
        return true
    }
    element :: array_info.base_type
    if array_info.dimensions[0].type == .STATIC {
        // Only single-dimension arrays of views are walked deeper; a static array's elements are in place
        step :: element.size
        if array_info.dimensions.count == 1 && step > 0 {
            for at in 0..<(base.size / step) {
                if !keep_default_arrays(element, data + at * step, blocks) {
                    kept = false
                }
            }
        }
        return kept
    }
    view :: cast[ptr[mut runtime.ArrayView]](data)
    if view.count == 0 || view.data == null || array_info.dimensions.count != 1 {
        return true
    }
    size :: view.count * element.size
    alignment :: default_alignment(element)
    block :: allocate_block(size, alignment)
    if block == null || runtime.array_try_add(blocks, DefaultBlock.{data = block, size = size, alignment = alignment}) != null {
        free_block(block, size, alignment)
        intrinsics.mem_zero(data, base.size)
        return false
    }
    intrinsics.mem_copy(block, view.data, size)
    view.data = block
    for at in 0..<view.count {
        if !keep_default_arrays(element, block + at * element.size, blocks) {
            kept = false
        }
    }
    return kept
}

/**
 * Generate the calls that record defaults for every struct type with fields' defaults that a type is or holds, each
 * once: prepare_type's body.
 *
 * @param info The type's description.
 * @param seen The types already visited, by address, added to.
 * @return Statements calling record_defaults(state, ...) for each, using a state in scope where they're inserted.
 */
defaults_code :: fn(info : ptr[compiler.TypeInfo], seen : ptr[mut uintptr[..]]) -> compiler.Code {
    made : compiler.Code[..]
    for visited in seen^ {
        if visited == cast[uintptr](info) {
            return compiler.list(made)
        }
    }
    array_add(seen, cast[uintptr](info))
    base :: reflection.unaliased(info)
    // lua_host's own types convert as themselves (special_kind): nothing in them is read field by field
    if special_kind(base) is_some {
        return compiler.list(made)
    }
    if base.variant == .STRUCT {
        any_default := false
        for &member in cast[ptr[compiler.TypeInfoStruct]](base).members {
            if member.has_value {
                any_default = true
            }
            array_add(&made, defaults_code(member.member_type, seen))
        }
        if any_default || holds_defaults_statically(base) {
            array_add(&made, #code {
                record_defaults(
                    state,
                    type_info_of(#insert compiler.type_code(compiler.described_type(info))),
                    size_of(#insert compiler.type_code(compiler.described_type(info))),
                    store_defaults_of[#insert compiler.type_code(compiler.described_type(info))]
                )
            })
        }
    }
    else if base.variant == .ARRAY {
        array_add(&made, defaults_code(cast[ptr[compiler.TypeInfoArray]](base).base_type, seen))
    }
    else if base.variant == .UNION {
        for &variant in cast[ptr[compiler.TypeInfoUnion]](base).variants {
            for type in variant.types {
                array_add(&made, defaults_code(type, seen))
            }
        }
    }
    return compiler.list(made)
}

/**
 * Tell whether a struct holds, in place, a struct with fields' defaults, at any depth.
 *
 * @param info A struct's description, aliases followed.
 * @return True if a member, or a static array's element, is such a struct.
 */
holds_defaults_statically :: fn(info : ptr[compiler.TypeInfo]) -> bool {
    for &member in cast[ptr[compiler.TypeInfoStruct]](info).members {
        inner := reflection.unaliased(member.member_type)
        in_place := true
        loop {
            if inner.variant != .ARRAY {
                break
            }
            array_info :: cast[ptr[compiler.TypeInfoArray]](inner)
            for &shape in array_info.dimensions {
                if shape.type != .STATIC {
                    in_place = false
                }
            }
            inner = reflection.unaliased(array_info.base_type)
        }
        // A view or dynamic array holds its elements elsewhere: this member holds nothing in place, the next may
        if !in_place {
            continue
        }
        if inner.variant == .STRUCT {
            for &field in cast[ptr[compiler.TypeInfoStruct]](inner).members {
                if field.has_value {
                    return true
                }
            }
            if holds_defaults_statically(inner) {
                return true
            }
        }
    }
    return false
}

/**
 * Build a type's converter ahead of use, and record the defaults of every struct type it holds, so its values read
 * anywhere (an element of a dynamic array included) start with their fields' defaults.
 *
 * read_as[T] and the generic action registrations do this themselves; read_typed and register_action, which see only
 * an any or a type value, need it for a type holding a struct with defaults anywhere but in place. It also says ahead
 * whether T converts at all, which a push otherwise finds out by raising.
 *
 * @tparam T The type.
 * @param vm The Vm.
 * @return T's converter, good until the Vm closes.
 * @error UNCONVERTIBLE T is, or holds, a type that can't be converted.
 * @error OUT_OF_MEMORY No memory for the converter.
 */
prepare_type :: fn[T](vm : ptr[mut Vm]) -> Result[ptr[mut Converter], ConvertError] {
    return prepare_in[T](&vm.host.convert)
}

/**
 * prepare_type's work, in a Vm's ConvertState.
 *
 * @tparam T The type.
 * @param state The Vm's state.
 * @return T's converter.
 * @error UNCONVERTIBLE, OUT_OF_MEMORY As prepare_type.
 */
prepare_in :: fn[T](state : ptr[mut ConvertState]) -> Result[ptr[mut Converter], ConvertError] {
    converter :: converter_for(state, type_info_of(T))?
    if !converter.prepared {
        record_type_defaults[T](state)
        converter.prepared = true
    }
    return .Ok(converter)
}

/**
 * Record the defaults of every struct type with fields' defaults that T is or holds: prepare_type's generated part.
 *
 * @tparam T The type.
 * @param state The Vm's conversion state.
 */
record_type_defaults :: fn[T](state : ptr[mut ConvertState]) {
    #insert prepared_defaults(type_info_of(T))
}

/** prepare_type's generated body, defaults_code from a fresh list of visited types. */
prepared_defaults :: fn(info : ptr[compiler.TypeInfo]) -> compiler.Code {
    seen : uintptr[..]
    return defaults_code(info, &seen)
}

/**
 * Push a Hemera value onto a thread's stack as Lua sees it, by its type (the table above). For a host function, or a
 * step run protected: it raises (see the top of this file).
 *
 * @param L The thread; on success one value is pushed, and on a raise the stack is the raise's.
 * @param value The value, of any convertible type; only read. Strings are copied into Lua; a Value's or Ref's value is
 *     pushed (it must be of L's Vm), not released.
 * @return Ok once it's pushed.
 * @error Thrown Lua ran out of memory; or the value doesn't convert, raised as a Lua error after the position of the
 *     Lua code calling, its message a ConvertError's: UNCONVERTIBLE (its type is, or holds, one that can't be: check
 *     ahead with prepare_type), OUT_OF_RANGE (an integer above i64's largest, an enum value that's no member, a union
 *     tag that's no variant, an array of more than 2^31 - 1 elements), TOO_DEEP (nested deeper than
 *     MAX_CONVERT_DEPTH, or a Lua stack that can't grow), OUT_OF_MEMORY (no host memory for its converter). A Token
 *     push_token refuses raises as push_token does.
 */
push_typed :: fn(L : ptr[mut lua.lua_State], value : any) -> Result[void, lua.Thrown] {
    state :: convert_state_of(L)
    match converter_for(state, type_info_of(value.type)) {
        case Ok(converter) => return push_with(L, converter, value.data)
        case Error(error) => {
            _ = raise_convert_error(L, error)?
            return .Ok
        }
    }
}

/**
 * Push a value as push_typed does, by a converter already found.
 *
 * @param L The thread; on success one value is pushed.
 * @param converter The value's converter.
 * @param data Where the value is.
 * @return Ok once it's pushed.
 * @error Thrown As push_typed.
 */
push_with :: fn(L : ptr[mut lua.lua_State], converter : ptr[Converter], data : rawptr) -> Result[void, lua.Thrown] {
    top :: lua.lua_gettop(L)
    path := Path.{root_type = converter.named}
    match push_converted(L, converter, data, &path) {
        case Ok => return .Ok
        case Error(fault) => {
            if fault.kind == .RAISED {
                return .Error(raised_again())
            }
            restore_top(L, top)
            _ = raise_convert_error(L, error_of(&path, fault))?
            return .Ok
        }
    }
}

/**
 * Convert a value protected, from anywhere (the host's top level included), and give it as a Value: a table, a
 * handle's userdata and the like as a Ref, a string as a copy, a number or boolean as itself. So a host can post a
 * converted struct to a script (post), or keep one.
 *
 * @param vm The Vm.
 * @param value The value, of any convertible type, as push_typed takes it.
 * @param allocator Where the Value's string copy, a Ref's error and an error's copies come from.
 * @return The value, the caller's to release (release_value).
 * @error Memory Lua or the host had no memory for it (the cap, or the allocator); the Vm stays usable.
 * @error Runtime It doesn't convert: the message is the ConvertError's ("TestEverything.kind: value isn't a member of
 *     TestKind"), as push_typed raises it.
 */
typed_value :: fn(vm : ptr[mut Vm], value : any, allocator := context.allocator) -> Result[Value, HostError] {
    request := TypedRequest.{value = value}
    L :: vm.L
    protected(L, typed_value_step, cast[rawptr](&request), allocator)?
    read := read_value(L, -1, allocator)
    restore_top(L, -2)
    return read
}

/** typed_value's request, through its protected step. */
TypedRequest :: struct #scoped {
    /** The value to push. */
    value : any,
}

/** typed_value's step: push the value, raising as push_typed does. */
typed_value_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request :: cast[ptr[TypedRequest]](data)
    return push_typed(L, request.value)
}

/**
 * Push a value by its converter: what push_typed does, at any depth.
 *
 * @param L The thread; one value is pushed on success, and on an error there may be more.
 * @param converter The value's converter.
 * @param data Where the value is.
 * @param path Where it is in what's being pushed, for messages; as it was after.
 * @return Ok once it's pushed; RAISED once Lua raised, and nothing more may run in L before the raise is passed on.
 */
push_converted :: fn(
    L : ptr[mut lua.lua_State],
    converter : ptr[Converter],
    data : rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    // A level holds a table, a key and a value; a handle's push its cache, key and userdata besides
    if lift_count(lua.lua_checkstack(L, 6))? == 0 {
        return .Error(path_error(.TOO_DEEP, path, "the Lua stack can't grow"))
    }
    kind :: converter.kind
    if kind == .BOOLEAN {
        lua.lua_pushboolean(L, if reflection.read_unsigned(data, converter.size) != 0 { 1 } else { 0 })
    }
    else if kind == .INTEGER {
        number, fits :: read_integer(data, converter.size, converter.is_signed)
        if !fits {
            return .Error(path_error(.OUT_OF_RANGE, path, "value doesn't fit a Lua integer (i64)"))
        }
        lua.lua_pushinteger(L, number)
    }
    else if kind == .FLOAT {
        lua.lua_pushnumber(L, read_float(data, converter.size))
    }
    else if kind == .STRING {
        text :: cast[ptr[string]](data)^
        lift_push(lua.lua_pushlstring(L, text, text.count))?
    }
    else if kind == .ENUM {
        name :: enum_name(converter, data)
        if name.count == 0 {
            return .Error(path_error(.OUT_OF_RANGE, path, "value isn't a member of ", converter.name))
        }
        lift_push(lua.lua_pushlstring(L, name, name.count))?
    }
    else if kind == .STRUCT {
        lift(lua.lua_createtable(L, 0, cast[i32](converter.fields.count)))?
        for &field in converter.fields {
            if !path_enter(path, field.name, 0) {
                return .Error(too_deep_error(path))
            }
            push_converted(L, field.converter, data + field.offset, path)?
            path_leave(path)
            lift(lua.lua_setfield(L, -2, field.name))?
        }
    }
    else if kind == .OPTIONAL {
        if reflection.read_unsigned(data, converter.tag_size) == 0 {
            lua.lua_pushnil(L)
        }
        else {
            payload :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
            push_converted(L, payload, data + converter.payload_offset, path)?
        }
    }
    else if kind == .ARRAY {
        push_array(L, converter, data, path)?
    }
    else if kind == .UNION {
        push_union(L, converter, data, path)?
    }
    else if kind == .HANDLE {
        push_handle_value(L, converter, data)?
    }
    else if kind == .TOKEN {
        lift(push_token(L, cast[ptr[Token]](data)^))?
    }
    else if kind == .VALUE {
        lift(push_value(L, cast[ptr[Value]](data)))?
    }
    else if kind == .REF {
        ref :: cast[ptr[Ref]](data)
        // A zero Ref (a field nothing set) pins nothing, and pushes as nil
        if !ref_is_set(data) {
            lua.lua_pushnil(L)
        }
        else {
            push_ref(L, ref)
        }
    }
    return .Ok
}

/**
 * Push a handle's userdata: the one already made for its value while that's alive (the type's cache), else a new
 * one, kept in the cache. Its bytes are the handle's with any padding zeroed (canonical_handle), so equal handles
 * have equal bytes.
 *
 * @param L The thread, with room for 4 values; one value is pushed on success.
 * @param converter The handle type's converter.
 * @param data Where the handle is.
 * @return Ok once it's pushed; RAISED once Lua raised.
 */
push_handle_value :: fn(
    L : ptr[mut lua.lua_State],
    converter : ptr[Converter],
    data : rawptr
) -> Result[void, ConvertFault] {
    key : u8[MAX_HANDLE_BYTES]
    size :: converter.size
    canonical_handle(converter.info, data, cast[mut rawptr](&key[0]))
    key_text :: string_of(&key[0], size)
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[i64](converter.cache))
    cache :: lua.lua_gettop(L)
    lift_push(lua.lua_pushlstring(L, key_text, size))?
    if lua.lua_rawget(L, cache) != lua.LUA_TUSERDATA {
        restore_top(L, -2)
        block :: lift_bytes(lua.lua_newuserdatauv(L, size, 0))?
        if block.count >= size && size > 0 {
            intrinsics.mem_copy(cast[mut rawptr](cast[rawptr](&block[0])), cast[rawptr](&key[0]), size)
        }
        _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[i64](converter.metatable))
        _ = lift_count(lua.lua_setmetatable(L, -2))?
        lift_push(lua.lua_pushlstring(L, key_text, size))?
        lua.lua_pushvalue(L, -2)
        lift(lua.lua_rawset(L, cache))?
    }
    // The userdata over the cache
    lua.lua_rotate(L, cache, 1)
    restore_top(L, -2)
    return .Ok
}

/**
 * Find where an array's elements are, and how many, for any of its three kinds.
 *
 * @param converter The array dimension's converter.
 * @param data Where the array is: its elements for a static one, or its view's or dynamic array's header.
 * @return elements The first element; null or anything when there are none.
 * @return count How many elements.
 */
array_elements :: fn(converter : ptr[Converter], data : rawptr) -> (elements : rawptr, count : usize) {
    if converter.array_type == .STATIC {
        return data, converter.count
    }
    view :: cast[ptr[runtime.ArrayView]](data)
    return view.data, view.count
}

/**
 * Push an array as a sequence from 1; a view or dynamic array of a type that can be nil also gets an n field, its
 * count, since its nils leave the table's length unsure.
 *
 * @param L The thread; one table is pushed on success.
 * @param converter The array dimension's converter.
 * @param data Where the array is.
 * @param path Where it is, for messages.
 * @return Ok once it's pushed.
 */
push_array :: fn(
    L : ptr[mut lua.lua_State],
    converter : ptr[Converter],
    data : rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    elements, count :: array_elements(converter, data)
    if count > 0x7FFF_FFFF {
        return .Error(path_error(.OUT_OF_RANGE, path, "arrays of more than 2^31 - 1 elements can't be converted"))
    }
    element :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
    counted :: converter.array_type != .STATIC && can_be_nil(element)
    lift(lua.lua_createtable(L, cast[i32](count), if counted { 1 } else { 0 }))?
    for index in 0..<count {
        if !path_enter(path, "", cast[i64](index) + 1) {
            return .Error(too_deep_error(path))
        }
        push_converted(L, element, elements + index * converter.element_size, path)?
        path_leave(path)
        lift(lua.lua_rawseti(L, -2, cast[i64](index) + 1))?
    }
    if counted {
        lua.lua_pushinteger(L, cast[i64](count))
        lift(lua.lua_setfield(L, -2, "n"))?
    }
    return .Ok
}

/**
 * Push a tagged union: its variant's name alone when it has no values, otherwise {kind = name, value = v}, with value
 * a sequence of the values when there are several (a nil one leaving a hole: the variant says how many there are).
 *
 * @param L The thread; one value is pushed on success.
 * @param converter The union's converter.
 * @param data Where the union is.
 * @param path Where it is, for messages.
 * @return Ok once it's pushed.
 */
push_union :: fn(
    L : ptr[mut lua.lua_State],
    converter : ptr[Converter],
    data : rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    tag :: cast[usize](reflection.read_unsigned(data, converter.tag_size))
    if tag >= converter.variants.count {
        return .Error(path_error(.OUT_OF_RANGE, path, "the union's tag is no variant of ", converter.name))
    }
    variant :: converter.variants[tag]
    if variant.values.count == 0 {
        lift_push(lua.lua_pushlstring(L, variant.name, variant.name.count))?
        return .Ok
    }
    lift(lua.lua_createtable(L, 0, 2))?
    lift_push(lua.lua_pushlstring(L, variant.name, variant.name.count))?
    lift(lua.lua_setfield(L, -2, "kind"))?
    if !path_enter(path, variant.name, 0) {
        return .Error(too_deep_error(path))
    }
    if variant.values.count == 1 {
        value :: variant.values[0]
        push_converted(L, value.converter, data + value.offset, path)?
    }
    else {
        lift(lua.lua_createtable(L, cast[i32](variant.values.count), 0))?
        for &value, index in variant.values {
            push_converted(L, value.converter, data + value.offset, path)?
            lift(lua.lua_rawseti(L, -2, cast[i64](index) + 1))?
        }
    }
    path_leave(path)
    lift(lua.lua_setfield(L, -2, "value"))?
    return .Ok
}

/**
 * Read an integer of any size and sign as a Lua integer.
 *
 * @param data Where it is.
 * @param size Its size in bytes: 1, 2, 4, 8 or 16.
 * @param is_signed Whether it's signed, so its top bit is its sign.
 * @return number Its value, when it fits.
 * @return fits False when it's outside i64's range (an unsigned one above i64's largest, or a 16-byte one beyond).
 */
read_integer :: fn(data : rawptr, size : usize, is_signed : bool) -> (number : i64, fits : bool) {
    raw :: reflection.read_unsigned(data, size)
    if !is_signed {
        if raw > 0x7FFF_FFFF_FFFF_FFFF {
            return 0, false
        }
        return cast[i64](raw), true
    }
    if size >= 16 {
        signed :: bit_cast[i128](raw)
        if signed > 0x7FFF_FFFF_FFFF_FFFF || signed < -0x7FFF_FFFF_FFFF_FFFF - 1 {
            return 0, false
        }
        return cast[i64](signed), true
    }
    shift :: 64 - cast[u64](size) * 8
    return bit_cast[i64](cast[u64](raw) << shift) >> shift, true
}

/**
 * Store an integer into a field of any size, after checking it fits.
 *
 * @param data Where to store it, size bytes.
 * @param size The field's size in bytes: 1, 2, 4, 8 or 16.
 * @param is_signed Whether the field is signed.
 * @param number The value.
 * @return False, storing nothing, when it doesn't fit the field.
 */
write_integer :: fn(data : rawptr, size : usize, is_signed : bool, number : i64) -> bool {
    if size < 8 {
        bits :: cast[u64](size) * 8
        if is_signed {
            limit :: cast[i64](1) << (bits - 1)
            if number < -limit || number >= limit {
                return false
            }
        }
        else if number < 0 || number >= cast[i64](1) << bits {
            return false
        }
    }
    else if !is_signed && number < 0 {
        return false
    }
    if size == 1 {
        cast[ptr[mut u8]](data)^ = cast[u8](number)
    }
    else if size == 2 {
        cast[ptr[mut u16]](data)^ = cast[u16](number)
    }
    else if size == 4 {
        cast[ptr[mut u32]](data)^ = cast[u32](number)
    }
    else if size == 8 {
        cast[ptr[mut i64]](data)^ = number
    }
    else {
        cast[ptr[mut i128]](data)^ = cast[i128](number)
    }
    return true
}

/** Store an unsigned value (a tag, a boolean, an enum's) into a field of 1, 2, 4, 8 or 16 bytes. */
write_unsigned :: fn(data : rawptr, size : usize, value : u128) {
    if size == 1 {
        cast[ptr[mut u8]](data)^ = cast[u8](value)
    }
    else if size == 2 {
        cast[ptr[mut u16]](data)^ = cast[u16](value)
    }
    else if size == 4 {
        cast[ptr[mut u32]](data)^ = cast[u32](value)
    }
    else if size == 8 {
        cast[ptr[mut u64]](data)^ = cast[u64](value)
    }
    else {
        cast[ptr[mut u128]](data)^ = value
    }
}

/**
 * Read a float of any convertible size as a Lua float.
 *
 * @param data Where it is.
 * @param size 2, 4 or 8 bytes.
 * @return Its value.
 */
read_float :: fn(data : rawptr, size : usize) -> f64 {
    if size == 2 {
        return cast[f64](cast[ptr[f16]](data)^)
    }
    if size == 4 {
        return cast[f64](cast[ptr[f32]](data)^)
    }
    return cast[ptr[f64]](data)^
}

/**
 * Store a Lua float into a float field, rounded to it.
 *
 * @param data Where to store it.
 * @param size 2, 4 or 8 bytes.
 * @param number The value.
 * @return False, storing nothing, for a finite number too big for the type (which would become an infinity); an infinity
 *     or NaN is stored as itself.
 */
write_float :: fn(data : rawptr, size : usize, number : f64) -> bool {
    if size == 2 {
        rounded :: cast[f16](number)
        // As below
        if number - number == 0 && rounded - rounded != 0 {
            return false
        }
        cast[ptr[mut f16]](data)^ = rounded
    }
    else if size == 4 {
        rounded :: cast[f32](number)
        // x - x is 0 for a finite x and NaN for an infinity or NaN: a finite number that rounded to an infinity
        if number - number == 0 && rounded - rounded != 0 {
            return false
        }
        cast[ptr[mut f32]](data)^ = rounded
    }
    else {
        cast[ptr[mut f64]](data)^ = number
    }
    return true
}

/**
 * Find the name of the member an enum value holds.
 *
 * @param converter The enum's converter.
 * @param data Where the value is.
 * @return The first member's name with its value, for the program's life; empty when none has it.
 */
enum_name :: fn(converter : ptr[Converter], data : rawptr) -> string {
    info :: cast[ptr[compiler.TypeInfoEnum]](converter.info)
    raw :: reflection.read_unsigned(data, converter.size)
    for value, index in info.values {
        if value == raw && index < info.members.count {
            return info.members[index]
        }
    }
    return ""
}

/**
 * How a read treats strings.
 */
ReadOptions :: struct {
    /**
     * False to read strings as views of Lua's own, good while the Lua string is reachable (during a host function's
     * call, for its arguments), leaving other strings in the value (defaults, and what out held) as they were; true to
     * make every string in the value, those too, a copy in context.allocator's memory, for keeping, which free_typed
     * with the same options frees.
     */
    copy_strings : bool,
}

/**
 * Read a Lua value into a Hemera value of the type out holds, strictly: a table for a struct may hold only its
 * fields, a sequence only its indexes, and a field that's missing keeps the value out had (its default, for a value
 * made with T.{}). Raises nothing, so the host may call it anywhere; a Value or Ref in the type pins through a
 * protected call (new_ref), so L must be able to run one (the main thread, or a thread inside a host function).
 *
 * What out holds after is the read's, all of it, for free_typed to free: arrays read as views and dynamic arrays,
 * strings copied (with copy_strings), Values and Refs; and a view, dynamic array, Value or Ref in a field the table
 * lacked, which keeps the value it had (a default, or what out held), is copied for out (arrays' blocks shallowly but
 * for what they hold that's owned the same way: arrays, Values, Refs), so freeing the read never frees what the read
 * didn't make. What out held before is replaced, never freed: the caller still owns it. Arrays, copies and Values'
 * strings come from context.allocator.
 *
 * On an error, what the read made is freed, and what was read into out set back to zero; the rest of out is as it
 * was, but for OUT_OF_MEMORY while copying a missing field's arrays, after which those fields are empty.
 *
 * @param L The thread; its stack is as it was after.
 * @param index Where the Lua value is on the stack, a valid index.
 * @param out A pointer to the value to read into (&value), of any convertible type, which is written.
 * @param options How strings are read; views by default.
 * @return Ok once out holds the value.
 * @error WRONG_TYPE A value of the wrong Lua type; the message has the path, what was expected and what came.
 * @error OUT_OF_RANGE A number that doesn't fit its field (a float past its type's largest included), or a sequence of a
 *     type that can be nil with more holes than MAX_SEQUENCE_HOLES allows.
 * @error UNKNOWN_KEY A table key that isn't a field, or a sequence's key that isn't one of its indexes from 1.
 * @error UNKNOWN_NAME A string that's no enum member or union variant.
 * @error WRONG_LENGTH A sequence whose length isn't a static array's, or a variant's values.
 * @error NEEDS_DEFAULTS A struct with fields' defaults to make where its defaults weren't recorded (prepare_type).
 * @error UNCONVERTIBLE out's type can't be converted.
 * @error TOO_DEEP The value nests deeper than MAX_CONVERT_DEPTH, as a table holding itself does; or the Lua stack
 *     couldn't grow.
 * @error OUT_OF_MEMORY context.allocator had no memory for an array or string, or Lua none to pin a Ref.
 */
read_typed :: fn(
    L : ptr[mut lua.lua_State],
    index : i32,
    out : any,
    options : ReadOptions = ReadOptions.{}
) -> Result[void, ConvertError] {
    state :: convert_state_of(L)
    info :: pointed_type(out.type)
    target :: if info is_some { pointed_target(out) } else { null }
    if target == null {
        path := Path.{root_type = type_info_of(out.type)}
        return .Error(error_of(&path, path_error(.UNCONVERTIBLE, &path, "read into a pointer to the value: &value")))
    }
    converter :: converter_for(state, info or_else type_info_of(out.type))?
    return read_with(L, converter, index, target, options)
}

/**
 * Read a Lua value as read_typed does, by a converter already found.
 *
 * @param L The thread; its stack is as it was after.
 * @param converter The value's converter.
 * @param index Where the Lua value is.
 * @param data Where to read into.
 * @param options How strings are read.
 * @return Ok once it's read.
 */
read_with :: fn(
    L : ptr[mut lua.lua_State],
    converter : ptr[Converter],
    index : i32,
    data : mut rawptr,
    options : ReadOptions
) -> Result[void, ConvertError] {
    top :: lua.lua_gettop(L)
    path := Path.{root_type = converter.named}
    reader := Reader.{L = L, options = options}
    result :: read_converted(&reader, converter, lua.lua_absindex(L, index), data, &path)
    match result {
        case Ok => {
            if options.copy_strings && !copy_strings_in(converter, data) {
                free_converted(converter, data, FreeWhat.ALL_COPIED)
                path.depth = 0
                return .Error(error_of(&path, path_error(.OUT_OF_MEMORY, &path, "no memory for the strings' copies")))
            }
            return .Ok
        }
        case Error(fault) => {
            restore_top(L, top)
            if fault.kind == .RAISED {
                /*
                 * Unreachable: a read's layer 1 calls raise nothing (lua_checkstack grows without raising, lua_next is
                 * given only keys it gave, lua_tolstring only strings), and raised_error ended the raise
                 */
                path.depth = 0
                return .Error(error_of(&path, path_error(.OUT_OF_MEMORY, &path, "Lua raised while reading")))
            }
            return .Error(error_of(&path, fault))
        }
    }
}

/**
 * Read a Lua value as a T, starting from T's defaults.
 *
 * @tparam T The type to read.
 * @param L The thread; its stack is as it was after.
 * @param index Where the Lua value is on the stack.
 * @param options How strings are read; views by default.
 * @return The value; what read_typed says of its memory holds: free_typed frees it.
 * @error WRONG_TYPE, OUT_OF_RANGE, UNKNOWN_KEY, UNKNOWN_NAME, WRONG_LENGTH, UNCONVERTIBLE, TOO_DEEP, OUT_OF_MEMORY As
 *     read_typed.
 */
read_as :: fn[T](
    L : ptr[mut lua.lua_State],
    index : i32,
    options : ReadOptions = ReadOptions.{}
) -> Result[T, ConvertError] {
    converter :: prepare_in[T](convert_state_of(L))?
    value : T
    read_with(L, converter, index, cast[mut rawptr](&value), options)?
    return .Ok(value)
}

/** What a read keeps as it goes: the thread and the options. */
Reader :: struct #scoped {
    /** The thread read from. */
    L : ptr[mut lua.lua_State],
    /** How strings are read. */
    options : ReadOptions,
}

/**
 * Make the error for a Lua value of the wrong type.
 *
 * @param reader The read.
 * @param index Where the value is.
 * @param expected What was expected, like "string" or "AddNode (a table)".
 * @param path Where, for the message.
 * @return The error: "path: expected X, got Y", Y Lua's name for the value's type.
 */
wrong_type_error :: fn(reader : ptr[Reader], index : i32, expected : string, path : ptr[mut Path]) -> ConvertFault {
    got :: lua.luaL_typename(reader.L, index)
    return path_error(.WRONG_TYPE, path, "expected ", expected, ", got ", got)
}

/**
 * Make the error for a number that doesn't fit its field: "path: value 300 doesn't fit u8".
 *
 * @param path Where, for the message.
 * @param number The number read.
 * @param name The field's type's name.
 * @return The error.
 */
range_error :: fn(path : ptr[mut Path], number : i64, name : string) -> ConvertFault {
    text :: begin_message(path)
    message_add(text, "value ")
    message_add_integer(text, number)
    message_add(text, " doesn't fit ")
    message_add(text, name)
    return message_error(.OUT_OF_RANGE)
}

/**
 * Make the error for a name that's no enum member or union variant, listing the valid ones.
 *
 * @param path Where, for the message.
 * @param name The name read.
 * @param what What the name should have been, like "member of Kind".
 * @param valid The valid names, in order.
 * @return The error: "path: unknown name "x" for a member of Kind; valid: A, B, C".
 */
unknown_name_error :: fn(path : ptr[mut Path], name : string, what : string, valid : string[]) -> ConvertFault {
    text :: begin_message(path)
    message_add(text, "unknown name \"")
    message_add(text, name)
    message_add(text, "\" for a ")
    message_add(text, what)
    message_add(text, "; valid: ")
    for option, index in valid {
        if index > 0 {
            message_add(text, ", ")
        }
        message_add(text, option)
    }
    return message_error(.UNKNOWN_NAME)
}

/**
 * Start a value read where nothing held it before (an array's new element, an optional's or a union's payload): its
 * zeros, or its defaults where it has any.
 *
 * @param converter The value's converter.
 * @param data Where it goes, converter.size bytes, overwritten.
 * @param path Where it is, for messages.
 * @return Ok once it's started.
 * @error NEEDS_DEFAULTS It has fields' defaults, and they weren't recorded (prepare_type).
 */
start_value :: fn(converter : ptr[Converter], data : mut rawptr, path : ptr[mut Path]) -> Result[void, ConvertFault] {
    if converter.kind == .STRUCT && converter.needs_defaults {
        image :: converter.defaults or_else null
        if image == null {
            return .Error(
                path_error(
                    .NEEDS_DEFAULTS,
                    path,
                    "the defaults of ",
                    converter.name,
                    " aren't known: read it with read_as[T], or call prepare_type[T] first"
                )
            )
        }
        intrinsics.mem_copy(data, image, converter.size)
        return .Ok
    }
    if converter.kind == .ARRAY && converter.array_type == .STATIC && holds_defaults(converter) {
        element :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
        for index in 0..<converter.count {
            start_value(element, data + index * converter.element_size, path)?
        }
        return .Ok
    }
    intrinsics.mem_zero(data, converter.size)
    return .Ok
}

/**
 * Read the Lua value at an index into data by a converter: what read_typed does, at any depth.
 *
 * @param reader The read.
 * @param converter The value's converter.
 * @param index Where the Lua value is, an absolute index.
 * @param data Where to read into.
 * @param path Where it is, for messages; as it was after.
 * @return Ok once it's read; on an error, what this call read is freed and zeroed, and the stack may hold more.
 */
read_converted :: fn(
    reader : ptr[Reader],
    converter : ptr[Converter],
    index : i32,
    data : mut rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    L :: reader.L
    // A struct's read holds a key and a value, a sequence's an element, a union's a value: 4 slots cover any level
    if lift_count(lua.lua_checkstack(L, 4))? == 0 {
        return .Error(path_error(.TOO_DEEP, path, "the Lua stack can't grow"))
    }
    kind :: converter.kind
    type :: lua.lua_type(L, index)
    if kind == .BOOLEAN {
        if type != lua.LUA_TBOOLEAN {
            return .Error(wrong_type_error(reader, index, "boolean", path))
        }
        write_unsigned(data, converter.size, if lua.lua_toboolean(L, index) != 0 { 1 } else { 0 })
    }
    else if kind == .INTEGER {
        if type != lua.LUA_TNUMBER {
            return .Error(wrong_type_error(reader, index, "integer", path))
        }
        is_number : i32 = 0
        number :: lua.lua_tointegerx(L, index, &is_number)
        if is_number == 0 {
            return .Error(path_error(.OUT_OF_RANGE, path, "number has no integer representation"))
        }
        if !write_integer(data, converter.size, converter.is_signed, number) {
            return .Error(range_error(path, number, converter.name))
        }
    }
    else if kind == .FLOAT {
        if type != lua.LUA_TNUMBER {
            return .Error(wrong_type_error(reader, index, "number", path))
        }
        number :: lua.lua_tonumberx(L, index, null)
        if !write_float(data, converter.size, number) {
            text :: begin_message(path)
            message_add(text, "value ")
            message_add_number(text, number)
            message_add(text, if converter.size == 2 { " doesn't fit f16" } else { " doesn't fit f32" })
            return .Error(message_error(.OUT_OF_RANGE))
        }
    }
    else if kind == .STRING {
        if type != lua.LUA_TSTRING {
            return .Error(wrong_type_error(reader, index, "string", path))
        }
        // A view; copy_strings copies every string once the whole value is read (copy_strings_in)
        cast[ptr[mut string]](data)^ = lift_text(lua.lua_tolstring(L, index, null))?
    }
    else if kind == .ENUM {
        if type != lua.LUA_TSTRING {
            return .Error(wrong_type_error(reader, index, "string", path))
        }
        name :: lift_text(lua.lua_tolstring(L, index, null))?
        info :: cast[ptr[compiler.TypeInfoEnum]](converter.info)
        for member, at in info.members {
            if member == name && at < info.values.count {
                write_unsigned(data, converter.size, info.values[at])
                return .Ok
            }
        }
        what :: if converter.name.count > 0 { converter.name } else { "enum" }
        return .Error(unknown_name_error(path, name, what, info.members))
    }
    else if kind == .STRUCT {
        read_struct(reader, converter, index, data, path)?
    }
    else if kind == .OPTIONAL {
        payload :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
        if type == lua.LUA_TNIL || type == lua.LUA_TNONE {
            write_unsigned(data, converter.tag_size, 0)
            return .Ok
        }
        start_value(payload, data + converter.payload_offset, path)?
        read_converted(reader, payload, index, data + converter.payload_offset, path)?
        write_unsigned(data, converter.tag_size, 1)
    }
    else if kind == .ARRAY {
        read_array(reader, converter, index, data, path)?
    }
    else if kind == .UNION {
        read_union(reader, converter, index, data, path)?
    }
    else if kind == .HANDLE {
        if !is_handle_of(L, converter, index) {
            return .Error(wrong_type_error(reader, index, converter.name, path))
        }
        intrinsics.mem_copy(data, lua.lua_touserdata(L, index), converter.size)
    }
    else if kind == .TOKEN {
        // Unreachable, a raise: token_at reads a metatable raw
        found :: lift_token(token_at(L, index))?
        match found {
            case Some(token) => cast[ptr[mut Token]](data)^ = token
            case None => return .Error(wrong_type_error(reader, index, "Token", path))
        }
    }
    else if kind == .VALUE {
        read := read_value(L, index, context.allocator)
        match compiler.take(&read) {
            case Ok(value) => store_value(data, value)
            case Error(error) => {
                release_host_error(error)
                return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for a Value"))
            }
        }
    }
    else if kind == .REF {
        pinned := new_ref(L, index, context.allocator)
        match compiler.take(&pinned) {
            case Ok(ref) => store_ref(data, ref)
            case Error(error) => {
                release_host_error(error)
                return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for a Ref"))
            }
        }
    }
    return .Ok
}

/**
 * Tell whether a Ref in a converted value is one: a zero Ref, which a field nothing set holds, pins nothing.
 *
 * @param data Where the Ref is.
 * @return False for a zero Ref (its host null).
 */
ref_is_set :: fn(data : rawptr) -> bool {
    return cast[ptr[rawptr]](data)^ != null
}

/**
 * Move a Value into place, over whatever the bytes there held (not released: a read replaces what was there).
 *
 * @param data Where a Value goes.
 * @param value The value, owned by the place from then on.
 */
store_value :: fn(data : mut rawptr, value : Value) {
    cast[ptr[mut Value]](data)^ = value
}

/**
 * Move a Ref into place, over whatever the bytes there held (not released: a read replaces what was there).
 *
 * @param data Where a Ref goes.
 * @param ref The Ref, owned by the place from then on.
 */
store_ref :: fn(data : mut rawptr, ref : Ref) {
    cast[ptr[mut Ref]](data)^ = ref
}

/**
 * Add a float, as Hemera writes it, to a message.
 *
 * @param text The message, count advanced.
 * @param value The float.
 */
message_add_number :: fn(text : ptr[mut MessageText], value : f64) {
    storage : u8[40]
    written, valid :: reflection.as_text(value, storage)
    if valid {
        message_add(text, written)
    }
}

/**
 * Tell whether a Lua value is a handle of a converter's type: a full userdata with the type's metatable.
 *
 * @param L The thread.
 * @param converter A HANDLE converter.
 * @param index Where the value is.
 * @return True if it is; the stack is as it was either way.
 */
is_handle_of :: fn(L : ptr[mut lua.lua_State], converter : ptr[Converter], index : i32) -> bool {
    if lua.lua_type(L, index) != lua.LUA_TUSERDATA || lua.lua_getmetatable(L, index) == 0 {
        return false
    }
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[i64](converter.metatable))
    same :: lua.lua_rawequal(L, -1, -2) != 0
    restore_top(L, -3)
    return same
}

/**
 * Read a table into a struct, strictly: each key must be a field's name; fields it lacks keep their values, made the
 * read's own (own_value).
 *
 * @param reader The read.
 * @param converter The struct's converter.
 * @param index Where the table is, an absolute index.
 * @param data The struct.
 * @param path Where it is, for messages.
 * @return Ok once it's read; on an error, the fields this call read are freed and zeroed.
 */
read_struct :: fn(
    reader : ptr[Reader],
    converter : ptr[Converter],
    index : i32,
    data : mut rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    L :: reader.L
    if lua.lua_type(L, index) != lua.LUA_TTABLE {
        return .Error(wrong_type_error(reader, index, "table", path))
    }
    read_fields : u64[4]
    lua.lua_pushnil(L)
    loop {
        more :: match lift_count(lua.lua_next(L, index)) {
            case Ok(more) => more
            case Error(error) => {
                free_struct_fields(converter, data, &read_fields)
                return .Error(error)
            }
        }
        if more == 0 {
            break
        }
        key_index :: lua.lua_gettop(L) - 1
        failure :: read_struct_field(reader, converter, key_index, data, &read_fields, path)
        match failure {
            case Some(error) => {
                free_struct_fields(converter, data, &read_fields)
                return .Error(error)
            }
            case None => {}
        }
    }
    if !converter.owns {
        return .Ok
    }
    // The fields the table lacked keep what they held, which the read makes its own, so freeing it frees only copies
    copied := true
    for &field, at in converter.fields {
        if !field_was_read(&read_fields, at) && !own_value(field.converter, data + field.offset) {
            copied = false
        }
    }
    if !copied {
        for &field in converter.fields {
            free_converted(field.converter, data + field.offset, FreeWhat.ALL)
        }
        return .Error(path_error(.OUT_OF_MEMORY, path, "no memory to copy a missing field's arrays"))
    }
    return .Ok
}

/** Tell whether field at was read, by read_struct's bits. */
field_was_read :: fn(read_fields : ptr[u64[4]], at : usize) -> bool {
    word :: at / 64
    return word < read_fields.count && (read_fields[word] & (cast[u64](1) << cast[u64](at % 64))) != 0
}

/**
 * Read one key and value of a struct's table, with the key below the value on top, and pop the value.
 *
 * @param reader The read.
 * @param converter The struct's converter.
 * @param key_index Where the key is; the value is just above it, on top.
 * @param data The struct.
 * @param read_fields Which fields have been read, by index, set for this one.
 * @param path Where the struct is, for messages.
 * @return Null once it's read; otherwise why not.
 */
read_struct_field :: fn(
    reader : ptr[Reader],
    converter : ptr[Converter],
    key_index : i32,
    data : mut rawptr,
    read_fields : ptr[mut u64[4]],
    path : ptr[mut Path]
) -> ConvertFault? {
    L :: reader.L
    if lua.lua_type(L, key_index) != lua.LUA_TSTRING {
        return path_error(
            .UNKNOWN_KEY,
            path,
            "a key of type ",
            lua.luaL_typename(L, key_index),
            " isn't a field of ",
            converter.name
        )
    }
    key :: match lift_text(lua.lua_tolstring(L, key_index, null)) {
        case Ok(text) => text
        case Error(error) => return error
    }
    for &field, at in converter.fields {
        if field.name != key {
            continue
        }
        if !path_enter(path, field.name, 0) {
            path_leave(path)
            return too_deep_error(path)
        }
        read :: read_converted(reader, field.converter, key_index + 1, data + field.offset, path)
        path_leave(path)
        match read {
            case Ok => {}
            case Error(error) => return error
        }
        word :: at / 64
        if word < read_fields.count {
            read_fields[word] |= cast[u64](1) << cast[u64](at % 64)
        }
        restore_top(L, -2)
        return null
    }
    text :: begin_message(path)
    message_add(text, "unknown field \"")
    message_add(text, key)
    message_add(text, "\"; ")
    message_add(text, converter.name)
    message_add(text, "'s fields: ")
    for &field, at in converter.fields {
        if at > 0 {
            message_add(text, ", ")
        }
        message_add(text, field.name)
    }
    return message_error(.UNKNOWN_KEY)
}

/**
 * Free and zero the fields of a struct that a failed read read (their strings are still views of Lua's).
 *
 * @param converter The struct's converter.
 * @param data The struct.
 * @param read_fields Which fields were read, by index.
 */
free_struct_fields :: fn(converter : ptr[Converter], data : mut rawptr, read_fields : ptr[u64[4]]) {
    for &field, at in converter.fields {
        if field_was_read(read_fields, at) {
            free_converted(field.converter, data + field.offset, FreeWhat.ALL)
            intrinsics.mem_zero(data + field.offset, field.converter.size)
        }
    }
}

/** What a table read as a sequence holds (scan_sequence). */
SequenceShape :: struct {
    /** Its length: its n field when it has one, else its largest index, 0 for none. */
    count : u64,
    /** How many indexes hold a value. */
    entries : u64,
}

/**
 * Check that a table's keys are a sequence's, and measure it: each key an integer from 1, or (with allow_n) the field
 * n, an integer count no smaller than the largest index.
 *
 * @param reader The read.
 * @param index Where the table is, an absolute index.
 * @param allow_n Whether an n field may give the count, for a sequence of a type that can be nil.
 * @param path Where it is, for messages.
 * @return Its shape; the stack is as it was.
 * @error UNKNOWN_KEY A key that's neither.
 * @error WRONG_LENGTH An n that's no integer from 0, or smaller than an index.
 */
scan_sequence :: fn(
    reader : ptr[Reader],
    index : i32,
    allow_n : bool,
    path : ptr[mut Path]
) -> Result[SequenceShape, ConvertFault] {
    L :: reader.L
    entries : u64 = 0
    largest : i64 = 0
    counted : i64 = -1
    lua.lua_pushnil(L)
    loop {
        more :: lift_count(lua.lua_next(L, index))?
        if more == 0 {
            break
        }
        key_type :: lua.lua_type(L, -2)
        if key_type == lua.LUA_TNUMBER && lua.lua_isinteger(L, -2) != 0 && lua.lua_tointeger(L, -2) >= 1 {
            entries += 1
            at :: lua.lua_tointeger(L, -2)
            if at > largest {
                largest = at
            }
        }
        else if allow_n && key_type == lua.LUA_TSTRING && lift_text(lua.lua_tolstring(L, -2, null))? == "n" {
            if lua.lua_type(L, -1) != lua.LUA_TNUMBER || lua.lua_isinteger(L, -1) == 0 || lua.lua_tointeger(L, -1) < 0 {
                restore_top(L, -3)
                return .Error(path_error(.WRONG_LENGTH, path, "a sequence's n is its count: an integer from 0"))
            }
            counted = lua.lua_tointeger(L, -1)
        }
        else {
            text :: begin_message(path)
            message_add(text, "a sequence's keys are its indexes from 1; got ")
            if key_type == lua.LUA_TSTRING {
                message_add(text, "key \"")
                message_add(text, lift_text(lua.lua_tolstring(L, -2, null))?)
                message_add(text, "\"")
            }
            else if key_type == lua.LUA_TNUMBER && lua.lua_isinteger(L, -2) != 0 {
                message_add(text, "key ")
                message_add_integer(text, lua.lua_tointeger(L, -2))
            }
            else {
                message_add(text, "a key of type ")
                message_add(text, lua.luaL_typename(L, -2))
            }
            restore_top(L, -3)
            return .Error(message_error(.UNKNOWN_KEY))
        }
        restore_top(L, -2)
    }
    if counted >= 0 {
        if largest > counted {
            text :: begin_message(path)
            message_add(text, "index ")
            message_add_integer(text, largest)
            message_add(text, " is past the sequence's n, ")
            message_add_integer(text, counted)
            return .Error(message_error(.WRONG_LENGTH))
        }
        return .Ok(SequenceShape.{count = cast[u64](counted), entries = entries})
    }
    return .Ok(SequenceShape.{count = cast[u64](largest), entries = entries})
}

/**
 * Read a sequence into an array: a static array's elements in place, or a block of elements for a view or dynamic
 * array, from context.allocator, grown as elements read (so a long sequence of wrong elements costs little). Its
 * keys must be its indexes (scan_sequence). Its length must be a static array's count, or for one of a type that can
 * be nil at most that (the rest read as nil).
 *
 * @param reader The read.
 * @param converter The array dimension's converter.
 * @param index Where the table is, an absolute index.
 * @param data The array: its elements, or its header.
 * @param path Where it is, for messages.
 * @return Ok once it's read; on an error, what it read is freed, and a static array's elements read are zeroed.
 */
read_array :: fn(
    reader : ptr[Reader],
    converter : ptr[Converter],
    index : i32,
    data : mut rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    L :: reader.L
    if lua.lua_type(L, index) != lua.LUA_TTABLE {
        return .Error(wrong_type_error(reader, index, "table", path))
    }
    element :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
    nilable :: can_be_nil(element)
    shape :: scan_sequence(reader, index, nilable && converter.array_type != .STATIC, path)?
    step :: converter.element_size
    if converter.array_type == .STATIC {
        fits :: if nilable { shape.count <= cast[u64](converter.count) } else { shape.count == cast[u64](converter.count) }
        if !fits {
            text :: begin_message(path)
            message_add(text, "expected ")
            message_add_integer(text, converter.count)
            message_add(text, " elements, got ")
            message_add_integer(text, shape.count)
            return .Error(message_error(.WRONG_LENGTH))
        }
        for at in 0..<converter.count {
            failure :: read_element(reader, element, index, at, data + at * step, path)
            match failure {
                case Some(error) => {
                    for done in 0..<at {
                        free_converted(element, data + done * step, FreeWhat.ALL)
                    }
                    intrinsics.mem_zero(data, at * step)
                    return .Error(error)
                }
                case None => {}
            }
        }
        return .Ok
    }
    if shape.count > 0x7FFF_FFFF {
        return .Error(path_error(.OUT_OF_RANGE, path, "sequences of more than 2^31 - 1 elements can't be read"))
    }
    if nilable && shape.count - shape.entries > shape.entries + MAX_SEQUENCE_HOLES {
        return .Error(path_error(.OUT_OF_RANGE, path, "a sequence with more nils than values (and 256) can't be read"))
    }
    count :: cast[usize](shape.count)
    block : mut rawptr = null
    capacity : usize = 0
    for at in 0..<count {
        if at == capacity {
            wanted :: if capacity == 0 { min(count, 16) } else { min(count, capacity * 2) }
            grown :: allocate_block(wanted * step, element.alignment)
            if grown == null {
                free_elements(element, block, at, step)
                free_block(block, capacity * step, element.alignment)
                return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for the array's elements"))
            }
            if at > 0 {
                intrinsics.mem_copy(grown, block, at * step)
            }
            free_block(block, capacity * step, element.alignment)
            block = grown
            capacity = wanted
        }
        failure : ConvertFault? = null
        match start_value(element, block + at * step, path) {
            case Ok => failure = read_element(reader, element, index, at, block + at * step, path)
            case Error(error) => failure = error
        }
        match failure {
            case Some(error) => {
                free_elements(element, block, at, step)
                free_block(block, capacity * step, element.alignment)
                return .Error(error)
            }
            case None => {}
        }
    }
    if converter.array_type == .VIEW {
        // A view is freed by its count: its block is cut to it
        if capacity > count {
            exact :: allocate_block(count * step, element.alignment)
            if exact == null {
                free_elements(element, block, count, step)
                free_block(block, capacity * step, element.alignment)
                return .Error(path_error(.OUT_OF_MEMORY, path, "no memory for the array's elements"))
            }
            intrinsics.mem_copy(exact, block, count * step)
            free_block(block, capacity * step, element.alignment)
            block = exact
        }
        cast[ptr[mut runtime.ArrayView]](data)^ = runtime.ArrayView.{count = count, data = block}
    }
    else {
        cast[ptr[mut runtime.ResizableArray]](data)^ = runtime.ResizableArray.{
            count = count,
            data = block,
            capacity = capacity,
            allocator = if capacity > 0 { context.allocator } else { runtime.Allocator.{} },
        }
    }
    return .Ok
}

/**
 * Free what the first count elements of a block a failed read made hold.
 *
 * @param element The elements' converter.
 * @param block The elements; null when count is 0.
 * @param count How many were read.
 * @param step The bytes from one to the next.
 */
free_elements :: fn(element : ptr[Converter], block : mut rawptr, count : usize, step : usize) {
    for at in 0..<count {
        free_converted(element, block + at * step, FreeWhat.ALL)
    }
}

/**
 * Read one element of a sequence: push t[at + 1] (nil past its end), read it, pop it.
 *
 * @param reader The read.
 * @param element The element's converter.
 * @param index Where the table is.
 * @param at The element's index from 0.
 * @param data Where the element goes.
 * @param path Where the array is, for messages.
 * @return Null once it's read; otherwise why not.
 */
read_element :: fn(
    reader : ptr[Reader],
    element : ptr[Converter],
    index : i32,
    at : usize,
    data : mut rawptr,
    path : ptr[mut Path]
) -> ConvertFault? {
    L :: reader.L
    _ = lua.lua_rawgeti(L, index, cast[i64](at) + 1)
    if !path_enter(path, "", cast[i64](at) + 1) {
        path_leave(path)
        return too_deep_error(path)
    }
    read :: read_converted(reader, element, lua.lua_gettop(L), data, path)
    path_leave(path)
    match read {
        case Ok => {}
        case Error(error) => return error
    }
    restore_top(L, -2)
    return null
}

/**
 * Read a tagged union: a variant's bare name, or {kind = name, value = v}, with value a sequence when the variant has
 * several values and absent when it has none.
 *
 * @param reader The read.
 * @param converter The union's converter.
 * @param index Where the Lua value is, an absolute index.
 * @param data The union.
 * @param path Where it is, for messages.
 * @return Ok once it's read; on an error, the union's bytes may have changed, and what was read is freed.
 */
read_union :: fn(
    reader : ptr[Reader],
    converter : ptr[Converter],
    index : i32,
    data : mut rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    L :: reader.L
    type :: lua.lua_type(L, index)
    if type != lua.LUA_TSTRING && type != lua.LUA_TTABLE {
        return .Error(wrong_type_error(reader, index, "string or table", path))
    }
    name_index := index
    value_index : i32 = 0
    top :: lua.lua_gettop(L)
    if type == lua.LUA_TTABLE {
        check_union_keys(reader, converter, index, path)?
        lift_push(lua.lua_pushlstring(L, "kind", 4))?
        _ = lua.lua_rawget(L, index)
        name_index = top + 1
        lift_push(lua.lua_pushlstring(L, "value", 5))?
        _ = lua.lua_rawget(L, index)
        value_index = top + 2
        if lua.lua_type(L, name_index) != lua.LUA_TSTRING {
            path_enter(path, "kind", 0)
            error :: wrong_type_error(reader, name_index, "string", path)
            path_leave(path)
            return .Error(error)
        }
    }
    name :: lift_text(lua.lua_tolstring(L, name_index, null))?
    for &variant, tag in converter.variants {
        if variant.name != name {
            continue
        }
        read_variant(reader, converter, variant, value_index, data, path)?
        write_unsigned(data, converter.tag_size, cast[u128](tag))
        restore_top(L, top)
        return .Ok
    }
    names, failure :: runtime.new_array(string, converter.variants.count)
    if failure != null {
        return .Error(path_error(.UNKNOWN_NAME, path, "unknown variant \"", name, "\" of ", converter.name))
    }
    for &variant, at in converter.variants {
        if at < names.count {
            names[at] = variant.name
        }
    }
    error :: unknown_name_error(path, name, converter.name, names)
    runtime.free_array(names)
    return .Error(error)
}

/**
 * Check that a union's table holds no keys but kind and value.
 *
 * @param reader The read.
 * @param converter The union's converter, for the message.
 * @param index Where the table is.
 * @param path Where it is, for messages.
 * @return Ok when it doesn't; the stack is as it was.
 * @error UNKNOWN_KEY Another key.
 */
check_union_keys :: fn(
    reader : ptr[Reader],
    converter : ptr[Converter],
    index : i32,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    L :: reader.L
    lua.lua_pushnil(L)
    loop {
        more :: lift_count(lua.lua_next(L, index))?
        if more == 0 {
            return .Ok
        }
        key_index :: lua.lua_gettop(L) - 1
        if lua.lua_type(L, key_index) == lua.LUA_TSTRING {
            key :: lift_text(lua.lua_tolstring(L, key_index, null))?
            if key == "kind" || key == "value" {
                restore_top(L, -2)
                continue
            }
        }
        // A key the union's table may not hold; its own text isn't needed, so a number key isn't converted
        error :: path_error(.UNKNOWN_KEY, path, "a ", converter.name, " table holds only kind and value")
        restore_top(L, -3)
        return .Error(error)
    }
}

/**
 * Read a variant's values from a union's value. A value that can be nil (T?, Value, Ref) may be missing: a variant
 * whose one value can be nil reads a missing value, or a bare name, as nil; one with several reads a sequence's
 * missing trailing values that can be nil as nil.
 *
 * @param reader The read.
 * @param converter The union's converter.
 * @param variant The variant named.
 * @param value_index Where the value is (nil when absent); 0 when the union was a bare name.
 * @param data The union.
 * @param path Where it is, for messages.
 * @return Ok once its values are read; on an error, those read are freed.
 */
read_variant :: fn(
    reader : ptr[Reader],
    converter : ptr[Converter],
    variant : ptr[VariantConverter],
    value_index : i32,
    data : mut rawptr,
    path : ptr[mut Path]
) -> Result[void, ConvertFault] {
    L :: reader.L
    has_value :: value_index != 0 && lua.lua_type(L, value_index) != lua.LUA_TNIL
    values :: variant.values
    if values.count == 0 {
        if has_value {
            return .Error(path_error(.WRONG_LENGTH, path, "variant ", variant.name, " has no value"))
        }
        return .Ok
    }
    single_nilable :: values.count == 1 && can_be_nil(values[0].converter)
    if !has_value && !single_nilable {
        return .Error(path_error(.WRONG_LENGTH, path, "variant ", variant.name, " needs a value"))
    }
    if !path_enter(path, variant.name, 0) {
        path_leave(path)
        return .Error(too_deep_error(path))
    }
    defer path_leave(path)
    for &value in values {
        start_value(value.converter, data + value.offset, path)?
    }
    if values.count == 1 {
        value :: values[0]
        if !has_value {
            // A missing value that can be nil reads as nil
            lua.lua_pushnil(L)
            read :: read_converted(reader, value.converter, lua.lua_gettop(L), data + value.offset, path)
            restore_top(L, -2)
            return read
        }
        return read_converted(reader, value.converter, value_index, data + value.offset, path)
    }
    // Every value from the last that can't be nil on must be there
    least : usize = 0
    for &value, at in values {
        if !can_be_nil(value.converter) {
            least = at + 1
        }
    }
    shape_fits := lua.lua_type(L, value_index) == lua.LUA_TTABLE
    if shape_fits {
        shape :: scan_sequence(reader, value_index, false, path)?
        shape_fits = shape.count >= cast[u64](least) && shape.count <= cast[u64](values.count)
    }
    if !shape_fits {
        text :: begin_message(path)
        message_add(text, "expected a sequence of ")
        message_add_integer(text, values.count)
        message_add(text, " values")
        return .Error(message_error(.WRONG_LENGTH))
    }
    for &value, at in values {
        failure :: read_element(reader, value.converter, value_index, at, data + value.offset, path)
        match failure {
            case Some(error) => {
                for done in 0..<at {
                    if done < values.count {
                        free_converted(values[done].converter, data + values[done].offset, FreeWhat.ALL)
                    }
                }
                return .Error(error)
            }
            case None => {}
        }
    }
    return .Ok
}

/**
 * Make every string in a value a copy of itself in context.allocator's memory, for ReadOptions.copy_strings.
 *
 * @param converter The value's converter.
 * @param data Where the value is.
 * @return True when every string was copied; false when there wasn't the memory for one, and then every string not
 *     copied is set empty, so the value's strings are all copies or empty, as free_converted with copies expects.
 */
copy_strings_in :: fn(converter : ptr[Converter], data : mut rawptr) -> bool {
    kind :: converter.kind
    copied := true
    if kind == .STRING {
        text :: cast[ptr[mut string]](data)
        if text.count == 0 {
            return true
        }
        copy, failure :: runtime.new_array(u8, text.count)
        if failure != null || copy.count < text.count {
            text^ = ""
            return false
        }
        for byte, at in string_bytes(text^) {
            if at < copy.count {
                copy[at] = byte
            }
        }
        text^ = string_of_bytes(copy)
    }
    else if kind == .STRUCT {
        for &field in converter.fields {
            if !copy_strings_in(field.converter, data + field.offset) {
                copied = false
            }
        }
    }
    else if kind == .OPTIONAL {
        if reflection.read_unsigned(data, converter.tag_size) != 0 {
            payload :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
            copied = copy_strings_in(payload, data + converter.payload_offset)
        }
    }
    else if kind == .UNION {
        tag :: cast[usize](reflection.read_unsigned(data, converter.tag_size))
        if tag < converter.variants.count {
            for &value in converter.variants[tag].values {
                if !copy_strings_in(value.converter, data + value.offset) {
                    copied = false
                }
            }
        }
    }
    else if kind == .ARRAY {
        element :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
        elements, count :: array_elements(converter, data)
        for at in 0..<count {
            if !copy_strings_in(element, cast[mut rawptr](elements) + at * converter.element_size) {
                copied = false
            }
        }
    }
    return copied
}

/**
 * Make what a value holds that a read would own, but that the read didn't make, the value's own: each view's and
 * dynamic array's block copied (with what its elements hold, the same way), each Value and Ref copied. Strings are
 * left as they are (copy_strings_in copies them, when asked).
 *
 * Called with the read's allocator as context.allocator.
 *
 * @param converter The value's converter.
 * @param data Where the value is.
 * @return True when everything was copied; false when there wasn't the memory for something, which is then emptied
 *     (an empty array, a nil Value, a zero Ref), so the value holds only copies or nothing, as free_converted expects.
 */
own_value :: fn(converter : ptr[Converter], data : mut rawptr) -> bool {
    if !converter.owns {
        return true
    }
    kind :: converter.kind
    copied := true
    if kind == .STRUCT {
        for &field in converter.fields {
            if !own_value(field.converter, data + field.offset) {
                copied = false
            }
        }
    }
    else if kind == .OPTIONAL {
        if reflection.read_unsigned(data, converter.tag_size) != 0 {
            payload :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
            copied = own_value(payload, data + converter.payload_offset)
        }
    }
    else if kind == .UNION {
        tag :: cast[usize](reflection.read_unsigned(data, converter.tag_size))
        if tag < converter.variants.count {
            for &value in converter.variants[tag].values {
                if !own_value(value.converter, data + value.offset) {
                    copied = false
                }
            }
        }
    }
    else if kind == .ARRAY {
        element :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
        step :: converter.element_size
        if converter.array_type == .STATIC {
            for at in 0..<converter.count {
                if !own_value(element, data + at * step) {
                    copied = false
                }
            }
            return copied
        }
        elements, count :: array_elements(converter, data)
        block : mut rawptr = null
        if count > 0 {
            block = allocate_block(count * step, element.alignment)
            if block == null {
                intrinsics.mem_zero(data, converter.size)
                return false
            }
            intrinsics.mem_copy(block, elements, count * step)
            for at in 0..<count {
                if !own_value(element, block + at * step) {
                    copied = false
                }
            }
        }
        if converter.array_type == .VIEW {
            cast[ptr[mut runtime.ArrayView]](data)^ = runtime.ArrayView.{count = count, data = block}
        }
        else {
            cast[ptr[mut runtime.ResizableArray]](data)^ = runtime.ResizableArray.{
                count = count,
                data = block,
                capacity = count,
                allocator = if count > 0 { context.allocator } else { runtime.Allocator.{} },
            }
        }
    }
    else if kind == .VALUE {
        copy := copy_value(cast[ptr[Value]](data), context.allocator)
        match compiler.take(&copy) {
            case Ok(value) => store_value(data, value)
            case Error(error) => {
                release_host_error(error)
                intrinsics.mem_zero(data, converter.size)
                copied = false
            }
        }
    }
    else if kind == .REF {
        ref :: cast[ptr[Ref]](data)
        if ref_is_set(data) {
            copy := copy_ref(ref, context.allocator)
            match compiler.take(&copy) {
                case Ok(made) => store_ref(data, made)
                case Error(error) => {
                    release_host_error(error)
                    intrinsics.mem_zero(data, converter.size)
                    copied = false
                }
            }
        }
    }
    return copied
}

/** What free_converted frees. */
FreeWhat :: enum {
    /** Arrays' blocks, Values and Refs; strings are left (views of Lua's, or of what outlives the value). */
    ALL,
    /** Those and strings too, as copy_strings copied them. */
    ALL_COPIED,
    /** Only Values and Refs: arrays and strings are in memory freed as a whole (an action call's scratch). */
    OWNED,
}

/**
 * Free what a read put in a value: the blocks of arrays read as views and dynamic arrays, strings copied, Values and
 * Refs, all from context.allocator (a dynamic array's own allocator for its block), leaving each zero. What it frees
 * is all the read's own (read_typed), so nothing the read didn't make is freed.
 *
 * @param L Any thread of the Vm.
 * @param value A pointer to the value read (&value), of a type read_typed read it as; one whose type can't be
 *     converted, or that isn't a pointer, is left alone.
 * @param options The options it was read with: strings are freed only when copy_strings was set.
 */
free_typed :: fn(L : ptr[mut lua.lua_State], value : any, options : ReadOptions = ReadOptions.{}) {
    state :: convert_state_of(L)
    info :: pointed_type(value.type)
    target :: if info is_some { pointed_target(value) } else { null }
    if target == null {
        return void
    }
    match converter_for(state, info or_else type_info_of(value.type)) {
        case Ok(converter) => free_converted(converter, target, if options.copy_strings { .ALL_COPIED } else { .ALL })
        case Error => {}
    }
}

/**
 * Find the type a pointer type points to.
 *
 * @param pointer A type, ptr[T] or ptr[mut T] to give T.
 * @return T's description; None when the type isn't a pointer to a type (a relative pointer, rawptr or another type).
 */
pointed_type :: fn(pointer : type) -> ptr[compiler.TypeInfo]? {
    base :: reflection.unaliased(type_info_of(pointer))
    if base.variant != .POINTER {
        return null
    }
    pointer_info :: cast[ptr[compiler.TypeInfoPointer]](base)
    if pointer_info.is_relative {
        return null
    }
    return pointer_info.base_type
}

/**
 * Find where the pointer an any holds points.
 *
 * @param pointer An any holding a pointer.
 * @return The address it holds, which may be null.
 */
pointed_target :: fn(pointer : any) -> mut rawptr {
    return cast[mut rawptr](cast[ptr[rawptr]](pointer.data)^)
}

/**
 * Free what a read put in a value, by its converter: what free_typed does, at any depth.
 *
 * @param converter The value's converter.
 * @param data Where the value is; what's freed is zeroed.
 * @param what What to free.
 */
free_converted :: fn(converter : ptr[Converter], data : mut rawptr, what : FreeWhat) {
    if !converter.owns && (what != .ALL_COPIED || !converter.has_strings) {
        return void
    }
    kind :: converter.kind
    if kind == .STRING {
        text :: cast[ptr[mut string]](data)
        if what == .ALL_COPIED && text.count > 0 {
            runtime.free_array(string_bytes(text^))
        }
        text^ = ""
    }
    else if kind == .STRUCT {
        for &field in converter.fields {
            free_converted(field.converter, data + field.offset, what)
        }
    }
    else if kind == .OPTIONAL {
        if reflection.read_unsigned(data, converter.tag_size) != 0 {
            payload :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
            free_converted(payload, data + converter.payload_offset, what)
        }
    }
    else if kind == .UNION {
        tag :: cast[usize](reflection.read_unsigned(data, converter.tag_size))
        if tag < converter.variants.count {
            for &value in converter.variants[tag].values {
                free_converted(value.converter, data + value.offset, what)
            }
        }
    }
    else if kind == .ARRAY {
        element :: converter.element or_else bit_cast[ptr[mut Converter]](converter)
        elements, count :: array_elements(converter, data)
        for at in 0..<count {
            free_converted(element, cast[mut rawptr](elements) + at * converter.element_size, what)
        }
        if what == .OWNED {
            return void
        }
        if converter.array_type == .VIEW {
            free_block(elements, count * converter.element_size, element.alignment)
            cast[ptr[mut runtime.ArrayView]](data)^ = runtime.ArrayView.{}
        }
        else if converter.array_type == .DYNAMIC {
            array :: cast[ptr[mut runtime.ResizableArray]](data)
            if array.data != null && array.capacity > 0 {
                array.allocator.function(
                    array.allocator.data,
                    0,
                    element.alignment,
                    array.data,
                    array.capacity * converter.element_size
                )
            }
            array^ = runtime.ResizableArray.{}
        }
    }
    else if kind == .VALUE {
        release_value(compiler.take(cast[ptr[mut Value]](data)))
    }
    else if kind == .REF {
        if ref_is_set(data) {
            release_ref(compiler.take(cast[ptr[mut Ref]](data)))
        }
    }
}
