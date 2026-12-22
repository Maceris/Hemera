package kdl

import runtime from "base:runtime"
import hex from "std:encoding/hex"
import strings from "std:strings"

/** Where something is in the text a document was parsed from. */
Position :: struct {
    /** Its first byte, from 0, counting a byte order mark's 3. */
    offset : usize,
    /**
     * Its line, from 1; 0 in a zeroed Position, which is nowhere, like that of a node a program built. Lines end as
     * editors count them, at LF, CR LF or CR, not at the rest of what KDL ends a node at, like a form feed.
     */
    line : usize,
    /** Its column on that line, from 1, in bytes of UTF-8, not counting a byte order mark. */
    column : usize,
}

/** What a Value holds. */
Kind :: enum {
    /** #null; a zeroed Value is one. */
    Null,
    /** #true or #false, in boolean. */
    Bool,
    /** A number, in number and, nearly as written, in text; #inf, #-inf and #nan too. */
    Number,
    /** A string, however it was written, in text. */
    String,
}

/**
 * An argument, or a property's value.
 *
 * In a document from parse its strings are its own, from the context.allocator parse ran with, and free_document gives
 * them back. Only the fields its kind says are used; the rest are zero.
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
     * A String's text as UTF-8, its escapes and indentation worked out, which may hold U+0000. A Number's as it was
     * written less any + before it and every _, like 0x1F or -12.50e3, or "#inf", "#-inf" or "#nan", which as_i64 and
     * as_u64 read so integers past 2^53 keep every digit; empty for a Number of a program's own, whose number is it.
     */
    text : string,
    /** Its type annotation, "u8" for (u8)10; null without one, so ("")10's is empty rather than null. */
    type_name : string?,
    /** Where it starts, after any type annotation. */
    position : Position,
    /** Where its type annotation's ( is; zero without one. */
    type_position : Position,
}

/** One of a node's properties, like width=640. */
Property :: struct {
    /** The name, as UTF-8; it may be empty. */
    name : string,
    value : Value,
    /** Where the name starts. */
    position : Position,
}

/** A node: a name, then arguments and properties in any order, then children. */
Node :: struct {
    /** The name, as UTF-8; it may be empty. */
    name : string,
    /** Its type annotation, "published" for (published)date; null without one. */
    type_name : string?,
    /** Its arguments, in the order written. */
    arguments : Value[..],
    /**
     * Its properties, in the order written, each name once: of several with a name, only the last is kept, where it
     * was. How they're interleaved with the arguments is only in their positions, as KDL gives it no meaning.
     */
    properties : Property[..],
    /** The nodes in its children block, in order; empty both without one and for {}, which mean the same. */
    children : Node[..],
    /** Where the name starts, after any type annotation. */
    position : Position,
    /** Where its type annotation's ( is; zero without one. */
    type_position : Position,
}

/** What parse makes of a text: its nodes. */
Document :: struct {
    /** The nodes outside any other, in order. */
    nodes : Node[..],
    /**
     * The version the text said it was for, 1 or 2, with a first line of "/- kdl-version 2"; null when it didn't. It's
     * only a hint: parse reads KDL 2.0 whichever it is, and text that's both means the same in each.
     */
    version : u8?,
}

/**
 * Give back everything a document holds.
 *
 * @param document A document from parse, or one built the same way, with every string and list from context.allocator,
 *     which has to be the allocator it came from. It's left empty; any pointer into it is invalid afterwards.
 */
free_document :: fn(document : ptr[mut Document]) {
    free_nodes(&document.nodes)
    document^ = Document.{}
}

/**
 * Give back nodes and everything in them.
 *
 * It calls itself for each level of children, so nodes a program nests itself take stack for as deep as they go.
 *
 * @param nodes The nodes, each string and list in them from context.allocator; left empty.
 */
free_nodes :: fn(nodes : ptr[mut Node[..]]) {
    for &node in nodes^ {
        free_text(node.name)
        free_text(node.type_name or_else "")
        for &value in node.arguments {
            free_value(value)
        }
        runtime.array_free(&node.arguments)
        for &property in node.properties {
            free_text(property.name)
            free_value(&property.value)
        }
        runtime.array_free(&node.properties)
        free_nodes(&node.children)
    }
    runtime.array_free(nodes)
}

/**
 * Give back a value's strings.
 *
 * @param value The value, its strings from context.allocator; left a zeroed Null.
 */
free_value :: fn(value : ptr[mut Value]) {
    free_text(value.text)
    free_text(value.type_name or_else "")
    value^ = Value.{}
}

/**
 * Give back a string's memory.
 *
 * @param text The string, from context.allocator; an empty one has no memory, and nothing's done.
 */
free_text :: fn(text : string) {
    if text.count > 0 {
        runtime.free_array(string_bytes(text))
    }
}

/**
 * Find a node by name, among a document's nodes or a node's children.
 *
 * @param nodes The nodes to look through, not those inside them; only read.
 * @param name The name, compared byte for byte.
 * @return The first node with that name, a pointer into nodes that freeing the document invalidates; null when there's
 *     none.
 */
find_node :: fn(nodes : Node[], name : string) -> ptr[Node]? {
    for &node in nodes {
        if strings.equal(node.name, name) {
            return node
        }
    }
    return null
}

/**
 * Give one of a node's arguments.
 *
 * @param node The node; only read.
 * @param index Which argument, from 0, not counting properties between them.
 * @return The argument, a pointer into the node that freeing the document invalidates; null when the node has index
 *     arguments or fewer.
 */
argument :: fn(node : ptr[Node], index : usize) -> ptr[Value]? {
    if index >= node.arguments.count {
        return null
    }
    return &node.arguments[index]
}

/**
 * Find the value of one of a node's properties.
 *
 * @param node The node; only read.
 * @param name The property's name, compared byte for byte.
 * @return Its value, a pointer into the node that freeing the document invalidates; null when the node has no such
 *     property, which one given as #null isn't.
 */
property :: fn(node : ptr[Node], name : string) -> ptr[Value]? {
    for &item in node.properties {
        if strings.equal(item.name, name) {
            return &item.value
        }
    }
    return null
}

/**
 * Tell whether a value is #null.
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
 * @return Its text, a view of value's own that freeing the document frees; null when it isn't a String.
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
 * @return The nearest f64 to it, as Value.number says, so ±infinity for one too large or for #inf and #-inf, and NaN
 *     for #nan; null when it isn't a Number.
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
 *     fraction or an exponent (1.0 and 1e2 among them), is #inf, #-inf or #nan, has no text, or doesn't fit.
 */
as_i64 :: fn(value : ptr[Value]) -> i64? {
    if value.kind != .Number {
        return null
    }
    negative, radix, digits :: split_number(value.text)
    magnitude :: whole_number(digits, radix) or_return null
    largest : u64 : 0x7fffffffffffffff
    if negative {
        if magnitude > largest + 1 {
            return null
        }
        return cast[i64](0 - magnitude)
    }
    if magnitude > largest {
        return null
    }
    return cast[i64](magnitude)
}

/**
 * Give a number as a u64, exactly.
 *
 * @param value The value; only read.
 * @return Its value, from 0 to the largest u64; null when it isn't a Number, was written with a -, even -0, or for
 *     as_i64's other reasons.
 */
as_u64 :: fn(value : ptr[Value]) -> u64? {
    if value.kind != .Number {
        return null
    }
    negative, radix, digits :: split_number(value.text)
    if negative {
        return null
    }
    return whole_number(digits, radix)
}

/**
 * Split a number's text, as Value.text holds it, into its parts.
 *
 * @param text The text.
 * @return negative Whether it starts with a -.
 * @return radix What its digits are in: 16 after 0x, 8 after 0o, 2 after 0b, and otherwise 10.
 * @return digits The rest, after the sign and prefix, a view of text; with radix 10, any fraction and exponent too.
 */
split_number :: fn(text : string) -> (negative : bool, radix : u64, digits : string) {
    bytes :: string_bytes(text)
    negative :: byte_at(bytes, 0) == cast[u8]('-')
    start : usize : if negative { 1 } else { 0 }
    radix : u64 = 10
    if byte_at(bytes, start) == cast[u8]('0') {
        prefix :: byte_at(bytes, start + 1)
        if prefix == cast[u8]('x') {
            radix = 16
        }
        else if prefix == cast[u8]('o') {
            radix = 8
        }
        else if prefix == cast[u8]('b') {
            radix = 2
        }
    }
    return negative, radix, strings.slice(text, if radix == 10 { start } else { start + 2 }, text.count)
}

/**
 * Read digits as a whole number.
 *
 * @param digits The digits, in either case past 9; leading zeros don't matter.
 * @param radix What they're in, 2 to 16.
 * @return The number; null when there are none, one isn't a digit of radix, or it's past the largest u64.
 */
whole_number :: fn(digits : string, radix : u64) -> u64? {
    if digits.count == 0 {
        return null
    }
    result : u64 = 0
    for byte in string_bytes(digits) {
        digit :: cast[u64](hex.digit_value(byte) or_return null)
        if digit >= radix || result > (0xffffffffffffffff - digit) / radix {
            return null
        }
        result = result * radix + digit
    }
    return result
}
