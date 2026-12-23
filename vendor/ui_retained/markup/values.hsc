package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import reflection from "std:reflection"
import strings from "std:strings"

/*
 * Values: what an expression is worked out to. They're read where the program keeps them, through its types'
 * descriptions, so nothing is copied but the value itself, and written into an action's parameters the same way.
 */

/** What a Value is. */
ValueKind :: enum #backed_by(u8) {
    /** Nothing: null, an empty optional, a null pointer, or anything got from one. */
    Null,
    /** true or false. */
    Bool,
    /** A whole number, as an i128. */
    Int,
    /** A number, as an f64. */
    Float,
    /** Text, or an enum's member's name. */
    Text,
    /** An array, a dynamic array or a view. */
    List,
    /** A struct. */
    Struct,
}

/** What's known of an expression as it's compiled. Whatever its kind, it may be null as it's worked out. */
Type :: struct {
    kind : ValueKind,
    /** A List's array or a Struct's struct; an enum, for Text that's a member's name; null for the rest. */
    info : ptr[compiler.TypeInfo]?,
    /** Which of an array's dimensions a List is, 0 for the outermost. */
    dimension : usize,
}

/** A value: only the fields its kind says are used. */
Value :: struct {
    kind : ValueKind,
    /** Whether a Float is only as exact as an f32: read from one, or a literal. It's compared and shown as one. */
    single  : bool,
    boolean : bool,
    integer : i128,
    float   : f64,
    /** Good while what it was read from is. */
    text : string,
    /** A Struct's address, or a List's first element's. */
    data : rawptr,
    /** How many elements a List has. */
    count : usize,
    /** A List's array. */
    info : ptr[compiler.TypeInfo]?,
    /** Which of the array's dimensions a List is. */
    dimension : usize,
}

/** Follow aliases to the type they're of. */
base_of :: fn(info : ptr[compiler.TypeInfo]) -> ptr[compiler.TypeInfo] {
    result := info
    loop {
        result = cast[ptr[compiler.TypeInfoAlias]](result).base_type
    }
    while result.variant == .ALIAS
    return result
}

/** What an optional holds when it isn't null, and how to tell; null for any other type. */
OptionalInfo :: struct {
    /** The value's type. */
    payload : ptr[compiler.TypeInfo],
    /** Where it is in the optional, in bytes. */
    offset : usize,
    /** The tag's size in bytes; 0 for an optional pointer, which has none. */
    tag_size : usize,
}

/** An optional's description; null if info isn't one's. */
optional_of :: fn(info : ptr[compiler.TypeInfo]) -> OptionalInfo? {
    if info.variant != .UNION {
        return null
    }
    union_info :: cast[ptr[compiler.TypeInfoUnion]](info)
    if !strings.starts_with(union_info.name, "Optional[") || union_info.variants.count != 2 {
        return null
    }
    some :: &union_info.variants[1]
    if some.types.count != 1 || some.offsets.count != 1 {
        return null
    }
    tag_size : usize = 0
    if !union_info.null_is_none {
        tag :: union_info.tag_type or_return null
        tag_size = tag.size
    }
    return OptionalInfo.{payload = some.types[0], offset = some.offsets[0], tag_size = tag_size}
}

/** Whether a number of this size and byte order is one values are read from. */
is_readable_number :: fn(info : ptr[compiler.TypeInfo]) -> bool {
    if info.variant == .INTEGER {
        return cast[ptr[compiler.TypeInfoInteger]](info).endianness == .SYSTEM
    }
    return (info.size == 4 || info.size == 8) && cast[ptr[compiler.TypeInfoFloat]](info).endianness == .SYSTEM
}

/**
 * What expressions see a type as: pointers and optionals as what they hold.
 *
 * @param given The type.
 * @param dimension Which of an array's dimensions is meant, when it's an array.
 * @return Null for a type they can't read: a number in a fixed byte order, a cstring, a char, a
 *     union that isn't an optional, a #union or #secret struct, a function, a rawptr, any, a vector or a matrix.
 */
type_of_info :: fn(given : ptr[compiler.TypeInfo], dimension : usize = 0) -> Type? {
    info := given
    // A pointer to a pointer and so on; a type can't be only pointers to itself
    for each in 0..<16 {
        info = base_of(info)
        if info.variant == .POINTER {
            pointer :: cast[ptr[compiler.TypeInfoPointer]](info)
            if pointer.is_relative {
                return null
            }
            info = pointer.base_type or_return null
            continue
        }
        if info.variant == .UNION {
            optional :: optional_of(info) or_return null
            info = optional.payload
            continue
        }
        break
    }
    match info.variant {
        case .BOOLEAN => return Type.{kind = .Bool}
        case .INTEGER => return if is_readable_number(info) { Type.{kind = .Int} } else { null }
        case .FLOAT => return if is_readable_number(info) { Type.{kind = .Float} } else { null }
        case .ENUM => return if info.size <= 8 { Type.{kind = .Text, info = info} } else { null }
        case .STRING => {
            if cast[ptr[compiler.TypeInfoString]](info).is_raw {
                return null
            }
            return Type.{kind = .Text}
        }
        case .ARRAY => return Type.{kind = .List, info = info, dimension = dimension}
        case .STRUCT => {
            struct_info :: cast[ptr[compiler.TypeInfoStruct]](info)
            if struct_info.is_union || struct_info.is_secret {
                return null
            }
            return Type.{kind = .Struct, info = info}
        }
        case _ => return null
    }
}

/** The size in bytes of an element of one of an array's dimensions. */
stride_of :: fn(array : ptr[compiler.TypeInfoArray], dimension : usize) -> usize {
    // From the innermost out: a dynamic array's or a view's own size stops what's inside it from counting
    size := array.base_type.size
    at := array.dimensions.count
    loop {
        if at == 0 || at <= dimension + 1 {
            break
        }
        at -= 1
        if at >= array.dimensions.count {
            break
        }
        inner :: &array.dimensions[at]
        if inner.type == .STATIC {
            size *= inner.count
        }
        else if inner.type == .DYNAMIC {
            size = size_of(runtime.ResizableArray)
        }
        else {
            size = size_of(runtime.ArrayView)
        }
    }
    return size
}

/** What expressions see a List's element as; null for one they can't read. */
element_type :: fn(list : Type) -> Type? {
    info :: list.info or_return null
    if list.kind != .List {
        return null
    }
    array :: cast[ptr[compiler.TypeInfoArray]](info)
    if list.dimension + 1 < array.dimensions.count {
        return Type.{kind = .List, info = info, dimension = list.dimension + 1}
    }
    return type_of_info(array.base_type)
}

/** One of a List's elements; null past its end. */
element_at :: fn(list : Value, index : usize) -> Value {
    info :: list.info or_return Value.{}
    if list.kind != .List || index >= list.count || list.data == null {
        return Value.{}
    }
    array :: cast[ptr[compiler.TypeInfoArray]](info)
    at :: list.data + index * stride_of(array, list.dimension)
    if list.dimension + 1 < array.dimensions.count {
        return read_list(info, list.dimension + 1, at)
    }
    return read_value(array.base_type, at)
}

/** Read one of an array's dimensions. */
read_list :: fn(info : ptr[compiler.TypeInfo], dimension : usize, data : rawptr) -> Value {
    array :: cast[ptr[compiler.TypeInfoArray]](info)
    if dimension >= array.dimensions.count {
        return Value.{}
    }
    value := Value.{kind = .List, info = info, dimension = dimension, data = data}
    if array.dimensions[dimension].type == .STATIC {
        value.count = array.dimensions[dimension].count
        return value
    }
    // A dynamic array starts as a view does
    view :: cast[ptr[runtime.ArrayView]](data)
    value.count = view.count
    value.data = view.data
    return value
}

/**
 * Read a value.
 *
 * @param given Its type, one type_of_info gives a Type for; any other reads as null.
 * @param at Its address.
 * @return The value: a view of the program's memory, where it's text, a list or a struct.
 */
read_value :: fn(given : ptr[compiler.TypeInfo], at : rawptr) -> Value {
    info := given
    data := at
    for each in 0..<16 {
        info = base_of(info)
        if data == null {
            return Value.{}
        }
        if info.variant == .POINTER {
            info = cast[ptr[compiler.TypeInfoPointer]](info).base_type or_return Value.{}
            data = cast[ptr[rawptr]](data)^
            continue
        }
        if info.variant == .UNION {
            optional :: optional_of(info) or_return Value.{}
            if optional.tag_size > 0 && reflection.read_unsigned(data, optional.tag_size) != 1 {
                return Value.{}
            }
            info = optional.payload
            data = data + optional.offset
            continue
        }
        break
    }
    match info.variant {
        case .BOOLEAN => return Value.{kind = .Bool, boolean = reflection.read_unsigned(data, info.size) != 0}
        case .INTEGER => {
            if !is_readable_number(info) {
                return Value.{}
            }
            raw :: reflection.read_unsigned(data, info.size)
            if cast[ptr[compiler.TypeInfoInteger]](info).is_signed {
                shift :: 128 - cast[u32](info.size) * 8
                return Value.{kind = .Int, integer = bit_cast[i128](raw << shift) >> shift}
            }
            // One past an i128's largest, about 1.7e38, reads as that
            return Value.{kind = .Int, integer = bit_cast[i128](min(raw, ~cast[u128](0) >> 1))}
        }
        case .FLOAT => {
            if !is_readable_number(info) {
                return Value.{}
            }
            if info.size == 4 {
                return Value.{kind = .Float, single = true, float = cast[f64](cast[ptr[f32]](data)^)}
            }
            return Value.{kind = .Float, float = cast[ptr[f64]](data)^}
        }
        case .ENUM => {
            raw :: reflection.read_unsigned(data, info.size)
            enum_info :: cast[ptr[compiler.TypeInfoEnum]](info)
            for member, i in enum_info.values {
                if member == raw && i < enum_info.members.count {
                    return Value.{kind = .Text, text = enum_info.members[i]}
                }
            }
            return Value.{}
        }
        case .STRING => {
            if cast[ptr[compiler.TypeInfoString]](info).is_raw {
                return Value.{}
            }
            return Value.{kind = .Text, text = cast[ptr[string]](data)^}
        }
        case .ARRAY => return read_list(info, 0, data)
        case .STRUCT => return Value.{kind = .Struct, data = data}
        case _ => return Value.{}
    }
}

/** A field, found by its name. */
FoundField :: struct {
    /** Its type. */
    info : ptr[compiler.TypeInfo],
    /** Where it is in the struct, in bytes. */
    offset : usize,
}

/** Find a struct's field, or one of a struct it's using; null if it has none of the name. */
find_field :: fn(info : ptr[compiler.TypeInfo], name : string) -> FoundField? {
    if info.variant != .STRUCT {
        return null
    }
    for &member in cast[ptr[compiler.TypeInfoStruct]](info).members {
        if strings.equal(member.name, name) {
            return FoundField.{info = member.member_type, offset = member.offset}
        }
        if member.is_using {
            match find_field(base_of(member.member_type), name) {
                case Some(inner) => return FoundField.{info = inner.info, offset = member.offset + inner.offset}
                case None => {}
            }
        }
    }
    return null
}

/** Whether an enum has a member of a name. */
has_member :: fn(info : ptr[compiler.TypeInfo], name : string) -> bool {
    for member in cast[ptr[compiler.TypeInfoEnum]](info).members {
        if strings.equal(member, name) {
            return true
        }
    }
    return false
}

/**
 * Whether an action's parameter can be given values of a kind: a bool, an integer, an f32 or f64, a
 * string, an enum (by its member's name), or an optional of one.
 *
 * @param given The parameter's type.
 * @param kind The value's kind; Null fits only an optional.
 */
takes_kind :: fn(given : ptr[compiler.TypeInfo], kind : ValueKind) -> bool {
    info := base_of(given)
    match optional_of(info) {
        case Some(optional) => {
            if optional.tag_size == 0 {
                return false
            }
            if kind == .Null {
                return true
            }
            info = base_of(optional.payload)
        }
        case None => {}
    }
    match info.variant {
        case .BOOLEAN => return kind == .Bool
        case .INTEGER => return kind == .Int && is_readable_number(info)
        case .FLOAT => return (kind == .Int || kind == .Float) && is_readable_number(info)
        case .ENUM => return kind == .Text && info.size <= 8
        case .STRING => return kind == .Text && !cast[ptr[compiler.TypeInfoString]](info).is_raw
        case _ => return false
    }
}

/** Write the low bytes of a value. */
write_unsigned :: fn(data : rawptr, size : usize, value : u128) {
    if size == 1 {
        cast[ptr[mut u8]](data)^ = cast[u8](value & 0xff)
    }
    else if size == 2 {
        cast[ptr[mut u16]](data)^ = cast[u16](value & 0xffff)
    }
    else if size == 4 {
        cast[ptr[mut u32]](data)^ = cast[u32](value & 0xffff_ffff)
    }
    else if size == 8 {
        cast[ptr[mut u64]](data)^ = cast[u64](value & 0xffff_ffff_ffff_ffff)
    }
    else {
        cast[ptr[mut u128]](data)^ = value
    }
}

/**
 * Write a value into a parameter.
 *
 * @param given The parameter's type.
 * @param at Its address.
 * @param value The value. Its text isn't copied.
 * @return Whether it was written: not if the parameter's type doesn't take it (takes_kind), it's a whole number the
 *     type can't hold, or it's the name of none of an enum's members.
 */
write_value :: fn(given : ptr[compiler.TypeInfo], at : rawptr, value #escaping : Value) -> bool {
    info := base_of(given)
    data := at
    if !takes_kind(info, value.kind) {
        return false
    }
    match optional_of(info) {
        case Some(optional) => {
            write_unsigned(data, optional.tag_size, if value.kind == .Null { cast[u128](0) } else { cast[u128](1) })
            if value.kind == .Null {
                return true
            }
            data = data + optional.offset
            info = base_of(optional.payload)
        }
        case None => {}
    }
    match info.variant {
        case .BOOLEAN => write_unsigned(data, info.size, if value.boolean { cast[u128](1) } else { cast[u128](0) })
        case .INTEGER => {
            bits :: cast[u32](info.size) * 8
            if cast[ptr[compiler.TypeInfoInteger]](info).is_signed {
                shift :: 128 - bits
                if (value.integer << shift) >> shift != value.integer {
                    return false
                }
            }
            else if value.integer < 0 || (bits < 128 && bit_cast[u128](value.integer) >> bits != 0) {
                return false
            }
            write_unsigned(data, info.size, bit_cast[u128](value.integer))
        }
        case .FLOAT => {
            number :: float_of(value)
            if info.size == 4 {
                cast[ptr[mut f32]](data)^ = cast[f32](number)
            }
            else {
                cast[ptr[mut f64]](data)^ = number
            }
        }
        case .ENUM => {
            enum_info :: cast[ptr[compiler.TypeInfoEnum]](info)
            for member, i in enum_info.members {
                if strings.equal(member, value.text) && i < enum_info.values.count {
                    write_unsigned(data, info.size, enum_info.values[i])
                    return true
                }
            }
            return false
        }
        case .STRING => cast[ptr[mut string]](data)^ = value.text
        case _ => return false
    }
    return true
}

/** An Int or a Float as an f64; 0 for the rest. */
float_of :: fn(value : Value) -> f64 {
    if value.kind == .Int {
        return cast[f64](value.integer)
    }
    return if value.kind == .Float { value.float } else { 0 }
}
