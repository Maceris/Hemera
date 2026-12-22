package kdl

import runtime from "base:runtime"
import hex from "std:encoding/hex"
import math from "std:math"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import unicode from "std:unicode"

/** What each level of children is indented by. */
INDENT :: "    "

/**
 * The most digits of a number in base 16, 8 or 2 that write_document turns into decimal, as that takes time in
 * proportion to their square; a longer one is written in its own base.
 */
MAX_CONVERTED_DIGITS :: 1024

/** How many base 10^9 digits the largest number of MAX_CONVERTED_DIGITS, 2^4096 - 1, takes: 1234 decimal ones. */
CONVERTED_LIMBS :: 138

/**
 * Write a document in the canonical form the KDL project's tests expect, which parse reads back as the same document.
 *
 * Each node is on a line of its own, its arguments first, then its properties in the order of their names' bytes, then
 * its children, indented 4 spaces, if there are any. Strings are without quotes where they can be, and otherwise in
 * one quotation mark, with newlines, control characters and the like escaped. Numbers are decimal, without leading
 * zeros, an exponent written as E and a sign, their digits otherwise as they were: 0x10 is 16, 1.50e3 is 1.50E+3. A
 * Number without text is written from its f64, as the shortest decimal that reads back as it. A document without nodes
 * is one empty line. Comments, positions and the version aren't written.
 *
 * It calls itself for each level of children, so nodes a program nests itself take stack for as deep as they go.
 *
 * @param builder Where the text goes, appended to what it holds. When false is returned it may have part of it.
 * @param document The document; only read. A Number's text has to be one Value.text describes, as parse's are.
 * @return Whether it was all written: false when a string isn't well-formed UTF-8, or there wasn't the memory, for the
 *     builder or, from context.allocator, for putting properties in order.
 */
write_document :: fn(builder : ptr[mut strings.Builder], document : ptr[Document]) -> bool {
    if document.nodes.count == 0 {
        strings.builder_append(builder, "\n")
    }
    return write_nodes(builder, document.nodes) && !builder.failed
}

/**
 * Write nodes in canonical form, as write_document does.
 *
 * @param builder Where the text goes, appended to what it holds.
 * @param nodes The nodes; only read. Nothing is written for none.
 * @param depth How many levels to indent them by.
 * @return Whether they were all written, as write_document says.
 */
write_nodes :: fn(builder : ptr[mut strings.Builder], nodes : Node[], depth : usize = 0) -> bool {
    for &node in nodes {
        if !write_node(builder, node, depth) {
            return false
        }
    }
    return !builder.failed
}

/**
 * Write a node and what's in it, and the newline that ends it.
 *
 * @param builder Where the text goes.
 * @param node The node; only read.
 * @param depth How many levels it's indented by.
 * @return Whether it was all written, as write_document says.
 */
write_node :: fn(builder : ptr[mut strings.Builder], node : ptr[Node], depth : usize) -> bool {
    for level in 0..<depth {
        strings.builder_append(builder, INDENT)
    }
    if !write_type(builder, node.type_name) || !write_string(builder, node.name) {
        return false
    }
    for &value in node.arguments {
        strings.builder_append(builder, " ")
        if !write_value(builder, value) {
            return false
        }
    }
    if node.properties.count > 0 {
        order, error :: sorted_properties(node.properties)
        if error != null {
            return false
        }
        defer runtime.free_array(order)
        for entry in order {
            if entry.index >= node.properties.count {
                continue
            }
            item :: &node.properties[entry.index]
            strings.builder_append(builder, " ")
            if !write_string(builder, item.name) {
                return false
            }
            strings.builder_append(builder, "=")
            if !write_value(builder, &item.value) {
                return false
            }
        }
    }
    if node.children.count > 0 {
        strings.builder_append(builder, " {\n")
        if !write_nodes(builder, node.children, depth + 1) {
            return false
        }
        for level in 0..<depth {
            strings.builder_append(builder, INDENT)
        }
        strings.builder_append(builder, "}")
    }
    strings.builder_append(builder, "\n")
    return true
}

/**
 * Write a type annotation, if there's one.
 *
 * @param builder Where the text goes.
 * @param name Its name; null for none.
 * @return Whether the name is UTF-8.
 */
write_type :: fn(builder : ptr[mut strings.Builder], name : string?) -> bool {
    match name {
        case Some(text) => {
            strings.builder_append(builder, "(")
            if !write_string(builder, text) {
                return false
            }
            strings.builder_append(builder, ")")
        }
        case None => {}
    }
    return true
}

/**
 * Write a value with its type annotation, in canonical form.
 *
 * @param builder Where the text goes, appended to what it holds.
 * @param value The value; only read.
 * @return Whether its strings are UTF-8; builder.failed says whether there was the memory.
 */
write_value :: fn(builder : ptr[mut strings.Builder], value : ptr[Value]) -> bool {
    if !write_type(builder, value.type_name) {
        return false
    }
    match value.kind {
        case .Null => strings.builder_append(builder, "#null")
        case .Bool => strings.builder_append(builder, if value.boolean { "#true" } else { "#false" })
        case .Number => write_number(builder, value)
        case .String => return write_string(builder, value.text)
    }
    return true
}

/**
 * Write a string, without quotes where it can be.
 *
 * @param builder Where the text goes, appended to what it holds.
 * @param text The string.
 * @return Whether it's well-formed UTF-8; when not, part of it may have been written.
 */
write_string :: fn(builder : ptr[mut strings.Builder], text : string) -> bool {
    if is_identifier(text) {
        strings.builder_append(builder, text)
        return true
    }
    bytes :: string_bytes(text)
    strings.builder_append(builder, "\"")
    at : usize = 0
    loop {
        if at >= bytes.count {
            break
        }
        point, length :: unicode.decode(bytes, at)
        if length == 0 {
            return false
        }
        if point == cast[u32]('"') {
            strings.builder_append(builder, "\\\"")
        }
        else if point == cast[u32]('\\') {
            strings.builder_append(builder, "\\\\")
        }
        else if point == 0x08 {
            strings.builder_append(builder, "\\b")
        }
        else if point == 0x09 {
            strings.builder_append(builder, "\\t")
        }
        else if point == 0x0a {
            strings.builder_append(builder, "\\n")
        }
        else if point == 0x0c {
            strings.builder_append(builder, "\\f")
        }
        else if point == 0x0d {
            strings.builder_append(builder, "\\r")
        }
        else if is_newline(point) || is_disallowed(point) {
            strings.builder_append_format(builder, "\\u{%{x}}", point)
        }
        else {
            strings.builder_append(builder, strings.slice(text, at, at + length))
        }
        at += length
    }
    strings.builder_append(builder, "\"")
    return true
}

/**
 * Tell whether a string can be written without quotes.
 *
 * @param text The string.
 * @return Whether it's well-formed UTF-8 that parse would read back as this string: not empty, not like a number, not
 *     a keyword, and with nothing in it that would end it.
 */
is_identifier :: fn(text : string) -> bool {
    bytes :: string_bytes(text)
    number, pointed :: starts_number(bytes, 0)
    if bytes.count == 0 || number || pointed || is_bare_keyword(text) {
        return false
    }
    at : usize = 0
    loop {
        if at >= bytes.count {
            return true
        }
        point, length :: unicode.decode(bytes, at)
        if length == 0 || !is_identifier_point(point) {
            return false
        }
        at += length
    }
}

/**
 * Write a number in canonical form.
 *
 * @param builder Where the text goes.
 * @param value The Number; only read.
 */
write_number :: fn(builder : ptr[mut strings.Builder], value : ptr[Value]) {
    if value.text.count == 0 {
        if math.is_nan(value.number) {
            strings.builder_append(builder, "#nan")
        }
        else if !math.is_finite(value.number) {
            strings.builder_append(builder, if value.number > 0.0 { "#inf" } else { "#-inf" })
        }
        else {
            // The shortest decimal, 24 bytes at most, but with an exponent like e+21
            storage : u8[64]
            shortest := text_buffer.make(storage)
            text_buffer.append_format(&shortest, "%", value.number)
            write_decimal(builder, text_buffer.as_string(&shortest))
        }
        return void
    }
    negative, radix, digits :: split_number(value.text)
    if keyword_number(value.text) is_some {
        strings.builder_append(builder, value.text)
    }
    else if radix == 10 {
        write_decimal(builder, value.text)
    }
    else if digits.count > MAX_CONVERTED_DIGITS {
        strings.builder_append(builder, value.text)
    }
    else {
        strings.builder_append(builder, if negative { "-" } else { "" })
        write_converted(builder, digits, radix)
    }
}

/**
 * Write a decimal number without leading zeros, and with an E and a sign before its exponent.
 *
 * @param builder Where the text goes.
 * @param text The number: an optional -, digits, an optional fraction, and an optional exponent, e or E.
 */
write_decimal :: fn(builder : ptr[mut strings.Builder], text : string) {
    bytes :: string_bytes(text)
    start : usize : if byte_at(bytes, 0) == cast[u8]('-') { 1 } else { 0 }
    exponent := bytes.count
    for byte, index in bytes {
        if byte == cast[u8]('e') || byte == cast[u8]('E') {
            exponent = index
            break
        }
    }
    strings.builder_append(builder, strings.slice(text, 0, start))
    strings.builder_append(builder, without_leading_zeros(strings.slice(text, start, exponent)))
    if exponent >= bytes.count {
        return void
    }
    sign :: byte_at(bytes, exponent + 1)
    signed :: sign == cast[u8]('+') || sign == cast[u8]('-')
    strings.builder_append(builder, if sign == cast[u8]('-') { "E-" } else { "E+" })
    digits :: strings.slice(text, if signed { exponent + 2 } else { exponent + 1 }, bytes.count)
    strings.builder_append(builder, without_leading_zeros(digits))
}

/**
 * Take the zeros off a number's start, all but one that no digit follows.
 *
 * @param digits The digits, and any fraction.
 * @return The rest, a view of digits.
 */
without_leading_zeros :: fn(digits : string) -> string {
    bytes :: string_bytes(digits)
    start : usize = 0
    loop {
        if byte_at(bytes, start) != cast[u8]('0') || !is_digit(byte_at(bytes, start + 1)) {
            return strings.slice(digits, start, digits.count)
        }
        start += 1
    }
}

/**
 * Write digits in base 16, 8 or 2 in decimal.
 *
 * @param builder Where the text goes.
 * @param digits The digits, at most MAX_CONVERTED_DIGITS.
 * @param radix What they're in.
 */
write_converted :: fn(builder : ptr[mut strings.Builder], digits : string, radix : u64) {
    // The number in base 10^9, lowest first
    limbs : u32[CONVERTED_LIMBS]
    used : usize = 1
    for byte in string_bytes(digits) {
        carry := cast[u64](hex.digit_value(byte) or_else 0)
        for index in 0..<min(used, CONVERTED_LIMBS) {
            next :: cast[u64](limbs[index]) * radix + carry
            limbs[index] = cast[u32](next % 1000000000)
            carry = next / 1000000000
        }
        if carry > 0 && used < CONVERTED_LIMBS {
            limbs[used] = cast[u32](carry)
            used += 1
        }
    }
    for step in 0..<min(used, CONVERTED_LIMBS) {
        limb :: limbs[min(used, CONVERTED_LIMBS) - 1 - step]
        if step == 0 {
            strings.builder_append_format(builder, "%", limb)
        }
        else {
            strings.builder_append_format(builder, "%{09}", limb)
        }
    }
}
