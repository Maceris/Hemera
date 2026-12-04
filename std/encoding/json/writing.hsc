package json

import math from "std:math"
import strings from "std:strings"
import unicode from "std:unicode"

/** The most arrays and objects a Writer has open inside one another; beginning one more is misuse. */
MAX_WRITE_DEPTH : usize : 512

/**
 * Writes JSON into a strings.Builder a value at a time, checking the calls make one JSON value.
 *
 * Calls out of order, like a value in an object without a name before it, an end that doesn't match the begin, a
 * second value at the top, a NaN or infinity, or a string that isn't UTF-8, write nothing and set misused, after which
 * nothing more is written; writer_ok checks it all at the end.
 */
Writer :: struct #scoped {
    /** Where the text goes; it has to outlive the writer. */
    builder : ptr[mut strings.Builder],
    /** What one level of nesting is indented by, after a line feed, like "  "; empty writes it all on one line. */
    indent : string,
    /** How many arrays and objects are open. */
    depth : usize,
    /** Each open level's bit, the outermost lowest: set for an object, clear for an array. */
    objects : u64[MAX_WRITE_DEPTH / 64],
    /** Whether the innermost open array or object has something in it already, so the next needs a comma. */
    has_items : bool,
    /** Whether a member's name was written, and its value is next. */
    after_name : bool,
    /** Whether the one top-level value is whole. */
    finished : bool,
    /** Whether a call was out of order or given what JSON can't hold; nothing is written once it's set. */
    misused : bool,
}

/**
 * Make a writer.
 *
 * @param builder Where the text goes, appended to what it holds; it has to outlive the writer.
 * @param indent What each level of nesting is indented by, like "  " or "\t", each element and member on its own
 *     line; empty, the default, writes it compactly, with no whitespace at all. It has to outlive the writer.
 * @return The writer, holding nothing that needs freeing.
 */
make_writer :: fn(builder : ptr[mut strings.Builder], indent := "") -> Writer {
    return Writer.{builder = builder, indent = indent}
}

/**
 * Tell whether a writer has written one whole JSON value.
 *
 * @param writer The writer; only read.
 * @return Whether the top-level value is finished, no call was misuse, and the builder had the memory for it all.
 */
writer_ok :: fn(writer : ptr[Writer]) -> bool {
    return writer.finished && !writer.misused && !writer.builder.failed
}

/**
 * Note misuse.
 *
 * @param writer The writer, misused from now on.
 * @return false, for the checks to return.
 */
misuse :: fn(writer : ptr[mut Writer]) -> bool {
    writer.misused = true
    return false
}

/**
 * Tell whether the innermost open level is an object.
 *
 * @param writer The writer, with at least one level open; only read.
 * @return Whether it's an object.
 */
in_object :: fn(writer : ptr[Writer]) -> bool {
    level :: writer.depth - 1
    word :: level / 64
    if word >= writer.objects.count {
        return false
    }
    return (writer.objects[word] >> cast[u64](level % 64)) & 1 == 1
}

/**
 * Start a new line at a nesting level, when the writer indents.
 *
 * @param writer The writer.
 * @param level How many indents.
 */
new_line :: fn(writer : ptr[mut Writer], level : usize) {
    if writer.indent.count == 0 {
        return void
    }
    strings.builder_append_byte(writer.builder, cast[u8]('\n'))
    for step in 0..<level {
        strings.builder_append(writer.builder, writer.indent)
    }
}

/**
 * Check a value may come next, and write what goes before it: a comma and a new line in an array.
 *
 * @param writer The writer.
 * @return Whether it may; when not, misused is set.
 */
before_value :: fn(writer : ptr[mut Writer]) -> bool {
    if writer.misused {
        return false
    }
    if writer.depth == 0 {
        if writer.finished {
            return misuse(writer)
        }
        return true
    }
    if in_object(writer) {
        if !writer.after_name {
            return misuse(writer)
        }
        writer.after_name = false
        return true
    }
    if writer.has_items {
        strings.builder_append_byte(writer.builder, cast[u8](','))
    }
    new_line(writer, writer.depth)
    writer.has_items = true
    return true
}

/**
 * Note a value was written, finishing the writer when it's the top-level one.
 *
 * @param writer The writer.
 */
after_value :: fn(writer : ptr[mut Writer]) {
    if writer.depth == 0 {
        writer.finished = true
    }
}

/**
 * Begin an array or object.
 *
 * @param writer The writer.
 * @param object Whether it's an object.
 */
begin :: fn(writer : ptr[mut Writer], object : bool) {
    if !before_value(writer) {
        return void
    }
    if writer.depth >= MAX_WRITE_DEPTH {
        misuse(writer)
        return void
    }
    level :: writer.depth
    word :: level / 64
    if word < writer.objects.count {
        bit :: cast[u64](1) << cast[u64](level % 64)
        writer.objects[word] = if object { writer.objects[word] | bit } else { writer.objects[word] & ~bit }
    }
    writer.depth += 1
    writer.has_items = false
    strings.builder_append_byte(writer.builder, if object { cast[u8]('{') } else { cast[u8]('[') })
}

/**
 * End the innermost array or object.
 *
 * @param writer The writer.
 * @param object Whether it's to be an object.
 */
end :: fn(writer : ptr[mut Writer], object : bool) {
    if writer.misused {
        return void
    }
    if writer.depth == 0 || in_object(writer) != object || writer.after_name {
        misuse(writer)
        return void
    }
    if writer.has_items {
        new_line(writer, writer.depth - 1)
    }
    strings.builder_append_byte(writer.builder, if object { cast[u8]('}') } else { cast[u8](']') })
    writer.depth -= 1
    writer.has_items = true
    after_value(writer)
}

/**
 * Begin an object: its members follow, each a write_name then a value, and end_object ends it.
 *
 * @param writer The writer, where a value may come.
 */
begin_object :: fn(writer : ptr[mut Writer]) {
    begin(writer, true)
}

/**
 * End the object begin_object began.
 *
 * @param writer The writer, whose innermost open level is an object, with no name waiting for its value.
 */
end_object :: fn(writer : ptr[mut Writer]) {
    end(writer, true)
}

/**
 * Begin an array: its elements follow, each a value, and end_array ends it.
 *
 * @param writer The writer, where a value may come.
 */
begin_array :: fn(writer : ptr[mut Writer]) {
    begin(writer, false)
}

/**
 * End the array begin_array began.
 *
 * @param writer The writer, whose innermost open level is an array.
 */
end_array :: fn(writer : ptr[mut Writer]) {
    end(writer, false)
}

/**
 * Write a member's name, which its value follows.
 *
 * @param writer The writer, in an object, after begin_object or a member's value.
 * @param name The name, as UTF-8, escaped as write_string escapes it; it may be empty.
 */
write_name :: fn(writer : ptr[mut Writer], name : string) {
    if writer.misused {
        return void
    }
    if writer.depth == 0 || !in_object(writer) || writer.after_name || !unicode_valid(name) {
        misuse(writer)
        return void
    }
    if writer.has_items {
        strings.builder_append_byte(writer.builder, cast[u8](','))
    }
    new_line(writer, writer.depth)
    writer.has_items = true
    append_quoted(writer, name)
    strings.builder_append(writer.builder, if writer.indent.count > 0 { ": " } else { ":" })
    writer.after_name = true
}

/**
 * Write a string.
 *
 * " and \ are escaped, and so are control characters, U+0000 to U+001F: as \b, \f, \n, \r and \t, and the rest as
 * \u00XX. The rest of the text is written as it is, so U+007F and beyond aren't escaped.
 *
 * @param writer The writer, where a value may come.
 * @param text The string, which has to be well-formed UTF-8, or it's misuse.
 */
write_string :: fn(writer : ptr[mut Writer], text : string) {
    if !unicode_valid(text) {
        misuse(writer)
        return void
    }
    if !before_value(writer) {
        return void
    }
    append_quoted(writer, text)
    after_value(writer)
}

/**
 * Write a signed integer.
 *
 * @param writer The writer, where a value may come.
 * @param value Any i64, written exactly; a reader keeping numbers as f64 rounds those past 2^53.
 */
write_integer :: fn(writer : ptr[mut Writer], value : i64) {
    if !before_value(writer) {
        return void
    }
    strings.builder_append_format(writer.builder, "%", value)
    after_value(writer)
}

/**
 * Write an unsigned integer.
 *
 * @param writer The writer, where a value may come.
 * @param value Any u64, written exactly.
 */
write_unsigned :: fn(writer : ptr[mut Writer], value : u64) {
    if !before_value(writer) {
        return void
    }
    strings.builder_append_format(writer.builder, "%", value)
    after_value(writer)
}

/**
 * Write a float, as the shortest decimal that reads back as it, like 0.1, 1e+21 or -0.
 *
 * @param writer The writer, where a value may come.
 * @param value The number, which has to be finite: JSON has no NaN or infinity, and either is misuse.
 */
write_float :: fn(writer : ptr[mut Writer], value : f64) {
    if !math.is_finite(value) {
        misuse(writer)
        return void
    }
    if !before_value(writer) {
        return void
    }
    strings.builder_append_format(writer.builder, "%", value)
    after_value(writer)
}

/**
 * Write true or false.
 *
 * @param writer The writer, where a value may come.
 * @param value Which.
 */
write_bool :: fn(writer : ptr[mut Writer], value : bool) {
    if !before_value(writer) {
        return void
    }
    strings.builder_append(writer.builder, if value { "true" } else { "false" })
    after_value(writer)
}

/**
 * Write null.
 *
 * @param writer The writer, where a value may come.
 */
write_null :: fn(writer : ptr[mut Writer]) {
    if !before_value(writer) {
        return void
    }
    strings.builder_append(writer.builder, "null")
    after_value(writer)
}

/**
 * Write a Value and everything in it.
 *
 * A Number is written as its text when it has some, as parse keeps it, so a number read and written again keeps
 * every digit; one without text, like number_value makes, is written as write_float writes it.
 *
 * @param writer The writer, where a value may come.
 * @param value The value; only read. A Number's text has to be a JSON number, as parse's are.
 */
write_value :: fn(writer : ptr[mut Writer], value : ptr[Value]) {
    if value.kind == .Null {
        write_null(writer)
    }
    else if value.kind == .Bool {
        write_bool(writer, value.boolean)
    }
    else if value.kind == .Number {
        if value.text.count == 0 {
            write_float(writer, value.number)
        }
        else if before_value(writer) {
            strings.builder_append(writer.builder, value.text)
            after_value(writer)
        }
    }
    else if value.kind == .String {
        write_string(writer, value.text)
    }
    else if value.kind == .Array {
        begin_array(writer)
        for &item in value.items {
            write_value(writer, item)
        }
        end_array(writer)
    }
    else {
        begin_object(writer)
        for &member in value.members {
            write_name(writer, member.name)
            write_value(writer, &member.value)
        }
        end_object(writer)
    }
}

/**
 * Tell whether text is well-formed UTF-8.
 *
 * @param text The text.
 * @return Whether every code point in it is, as unicode.decode accepts them.
 */
unicode_valid :: fn(text : string) -> bool {
    bytes :: string_bytes(text)
    at : usize = 0
    loop {
        if at >= bytes.count {
            return true
        }
        if bytes[at] < 0x80 {
            at += 1
            continue
        }
        point, length :: unicode.decode(bytes, at)
        if length == 0 {
            return false
        }
        at += length
    }
}

/**
 * Append text in quotes, escaped as write_string says.
 *
 * @param writer The writer.
 * @param text The text, already checked to be UTF-8.
 */
append_quoted :: fn(writer : ptr[mut Writer], text : string) {
    builder :: writer.builder
    strings.builder_append_byte(builder, cast[u8]('"'))
    for byte in string_bytes(text) {
        if byte == cast[u8]('"') {
            strings.builder_append(builder, "\\\"")
        }
        else if byte == cast[u8]('\\') {
            strings.builder_append(builder, "\\\\")
        }
        else if byte == 0x08 {
            strings.builder_append(builder, "\\b")
        }
        else if byte == 0x0c {
            strings.builder_append(builder, "\\f")
        }
        else if byte == 0x0a {
            strings.builder_append(builder, "\\n")
        }
        else if byte == 0x0d {
            strings.builder_append(builder, "\\r")
        }
        else if byte == 0x09 {
            strings.builder_append(builder, "\\t")
        }
        else if byte < 0x20 {
            strings.builder_append(builder, "\\u00")
            strings.builder_append_byte(builder, escape_digit(byte >> 4))
            strings.builder_append_byte(builder, escape_digit(byte & 0x0f))
        }
        else {
            strings.builder_append_byte(builder, byte)
        }
    }
    strings.builder_append_byte(builder, cast[u8]('"'))
}

/**
 * Give a hex digit for \u00XX.
 *
 * @param value 0 to 15.
 * @return Its lowercase digit.
 */
escape_digit :: fn(value : u8) -> u8 {
    if value < 10 {
        return cast[u8]('0') + value
    }
    return cast[u8]('a') + value - 10
}
