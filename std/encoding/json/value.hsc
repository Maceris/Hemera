package json

import runtime from "base:runtime"
import strings from "std:strings"

/** What a Value holds. */
Kind :: enum {
    /** null; a zeroed Value is one. */
    Null,
    /** true or false, in boolean. */
    Bool,
    /** A number, in number and, as written, in text. */
    Number,
    /** A string, unescaped, in text. */
    String,
    /** An array, its elements in items. */
    Array,
    /** An object, its members in members, in the order written. */
    Object,
}

/**
 * A JSON value, and everything in it.
 *
 * Every string and list in a value from parse is its own, from the context.allocator parse ran with, and free_value
 * gives them back. Only the fields its kind says are used; the rest are zero.
 */
Value :: struct {
    kind : Kind,
    /** A Bool's value. */
    boolean : bool,
    /**
     * A Number's value as the nearest f64, ties to even: ±infinity for one past the largest f64, like 1e400, and ±0 for
     * one below the least subnormal's half; text has it exactly.
     */
    number : f64,
    /**
     * A String's text, unescaped, as UTF-8, which may hold U+0000. A Number's text as it was written, like -12.50e3,
     * which as_i64 and as_u64 read so integers past 2^53 keep every digit.
     */
    text : string,
    /** An Array's elements, in order. */
    items : Value[..],
    /** An Object's members, in the order written; no two have the same name unless parse was told to allow it. */
    members : Member[..],
}

/** One of an object's members: a name and its value. */
Member :: struct {
    /** The name, unescaped, as UTF-8; it may be empty. */
    name : string,
    value : Value,
}

/**
 * Give back everything a value holds: its text, and its elements and members, all the way down.
 *
 * @param value A value from parse, or one built the same way, with every string and list from context.allocator,
 *     which has to be the allocator it came from. It's left a zeroed Null; any pointer into it, like one get gave, is
 *     invalid afterwards.
 */
free_value :: fn(value : ptr[mut Value]) {
    if value.text.count > 0 {
        runtime.free_array(string_bytes(value.text))
    }
    for &item in value.items {
        free_value(item)
    }
    runtime.array_free(&value.items)
    for &member in value.members {
        if member.name.count > 0 {
            runtime.free_array(string_bytes(member.name))
        }
        free_value(&member.value)
    }
    runtime.array_free(&value.members)
    value^ = Value.{}
}

/**
 * Find an object's member by name.
 *
 * @param value The object; only read.
 * @param name The member's name, compared byte for byte with the unescaped names, so "A" was written for "A".
 * @return The first member with that name's value, a pointer into value that free_value invalidates; null when
 *     value isn't an Object or has no such member.
 */
get :: fn(value : ptr[Value], name : string) -> ptr[Value]? {
    if value.kind != .Object {
        return null
    }
    for &member in value.members {
        if strings.equal(member.name, name) {
            return &member.value
        }
    }
    return null
}

/**
 * Find one of an array's elements.
 *
 * @param value The array; only read.
 * @param index Which element, from 0.
 * @return The element, a pointer into value that free_value invalidates; null when value isn't an Array, or index is
 *     its count or past it.
 */
at :: fn(value : ptr[Value], index : usize) -> ptr[Value]? {
    if value.kind != .Array || index >= value.items.count {
        return null
    }
    return &value.items[index]
}

/**
 * Say how many elements or members a value has.
 *
 * @param value The value; only read.
 * @return An Array's element count or an Object's member count; 0 for any other kind.
 */
count_of :: fn(value : ptr[Value]) -> usize {
    if value.kind == .Array {
        return value.items.count
    }
    if value.kind == .Object {
        return value.members.count
    }
    return 0
}

/**
 * Tell whether a value is null.
 *
 * @param value The value; only read.
 * @return Whether it's a Null.
 */
is_null :: fn(value : ptr[Value]) -> bool {
    return value.kind == .Null
}

/**
 * Give a string's text.
 *
 * @param value The value; only read.
 * @return Its text, unescaped, a view of value's own that free_value frees; null when it isn't a String.
 */
as_string :: fn(value : ptr[Value]) -> string? {
    if value.kind != .String {
        return null
    }
    return value.text
}

/**
 * Give a boolean's value.
 *
 * @param value The value; only read.
 * @return true or false; null when it isn't a Bool.
 */
as_bool :: fn(value : ptr[Value]) -> bool? {
    if value.kind != .Bool {
        return null
    }
    return value.boolean
}

/**
 * Give a number as an f64.
 *
 * @param value The value; only read.
 * @return The nearest f64 to it, as Value.number says, so ±infinity for one too large; null when it isn't a Number.
 */
as_f64 :: fn(value : ptr[Value]) -> f64? {
    if value.kind != .Number {
        return null
    }
    return value.number
}

/**
 * Give a number as an i64, exactly.
 *
 * @param value The value; only read.
 * @return Its value, from the most negative i64 to the largest; null when it isn't a Number, was written with a
 *     fraction or an exponent (1.0 and 1e2 among them), or doesn't fit.
 */
as_i64 :: fn(value : ptr[Value]) -> i64? {
    if value.kind != .Number || !is_integer_text(value.text) {
        return null
    }
    return strings.parse_signed(value.text)
}

/**
 * Give a number as a u64, exactly.
 *
 * @param value The value; only read.
 * @return Its value, from 0 to the largest u64; null when it isn't a Number, was written with a fraction or an
 *     exponent, is negative (-0 too), or doesn't fit.
 */
as_u64 :: fn(value : ptr[Value]) -> u64? {
    if value.kind != .Number || !is_integer_text(value.text) || strings.starts_with(value.text, "-") {
        return null
    }
    return strings.parse_unsigned(value.text)
}

/**
 * Tell whether a number's text, as parse keeps it, is a whole number written without a fraction or an exponent.
 *
 * @param text A Number's text.
 * @return Whether it has no ., e or E.
 */
is_integer_text :: fn(text : string) -> bool {
    for character in text {
        if character == '.' || character == 'e' || character == 'E' {
            return false
        }
    }
    return true
}

/**
 * Make a number Value from an f64, for building values to write.
 *
 * @param number The number; NaN and infinities can't be written as JSON, and write_value refuses them.
 * @return A Number with that value and no text, so it owns nothing and free_value has nothing to give back.
 */
number_value :: fn(number : f64) -> Value {
    return Value.{kind = .Number, number = number}
}

