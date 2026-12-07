package json

import runtime from "base:runtime"
import hex from "std:encoding/hex"
import math from "std:math"
import slices from "std:slices"
import strings from "std:strings"
import unicode from "std:unicode"

/** How parse reads, beyond what RFC 8259 fixes. */
ParseOptions :: struct {
    /**
     * How deeply arrays and objects may nest: a value with more inside one another is TooDeep. parse calls itself for
     * each level, so this bounds the stack it takes, about a hundred bytes a level.
     */
    max_depth : usize = 128,
    /**
     * Whether an object may have two members with the same name, which RFC 8259 says should be unique. Refused by
     * default, since two readers of the text may take different ones; when allowed, get finds the first.
     */
    allow_duplicate_names : bool = false,
}

/** Why parse gave no value. */
ParseErrorKind :: enum {
    /** The text ended inside a value, or had none. */
    UnexpectedEnd,
    /**
     * A character where it can't be, like a ] closing an object, a missing comma, a + before a number, or a word that
     * isn't true, false or null.
     */
    UnexpectedCharacter,
    /** A number not written as JSON writes one: a 0 before more digits, or a -, . or e without digits after it. */
    InvalidNumber,
    /** A \ in a string not followed by one of "\/bfnrt or u and four hex digits, or a \u surrogate not in a pair. */
    InvalidEscape,
    /** A control character, U+0000 to U+001F, written in a string as itself rather than escaped. */
    ControlCharacter,
    /** Bytes that aren't well-formed UTF-8, a byte order mark among them. */
    InvalidUtf8,
    /** Arrays and objects nested more deeply than ParseOptions.max_depth. */
    TooDeep,
    /** An object with two members of the same name, when ParseOptions.allow_duplicate_names is false. */
    DuplicateName,
    /** Anything but whitespace after the value. */
    TrailingText,
    /** There wasn't the memory for the tree. */
    OutOfMemory,
}

/** Why parse gave no value, and where. */
ParseError :: struct {
    kind : ParseErrorKind,
    /**
     * The byte the problem's at, from 0, as many as the text has for UnexpectedEnd; for DuplicateName, the { of the
     * object with the names, and 0 for OutOfMemory.
     */
    offset : usize,
    /** offset's line, from 1, counting line feeds before it. */
    line : usize,
    /** offset's column on its line, in bytes, from 1. */
    column : usize,
}

/** Where parse is in the text, and what went wrong. */
Parser :: struct #scoped {
    text : u8[],
    /** The next byte to read. */
    at : usize,
    /** How many arrays and objects the value being read is inside. */
    depth : usize,
    options : ParseOptions,
    /** A string's bytes as they're unescaped, before they're copied to one of its own size; freed when parse ends. */
    scratch : ptr[mut u8[..]],
    /** What went wrong, once something has. */
    error : ParseErrorKind?,
    /** Where it went wrong. */
    error_at : usize,
}

/**
 * Read JSON text into a tree of Values, strictly, as RFC 8259's grammar has it.
 *
 * The text is one value, with whitespace (space, tab, line feed, carriage return) around it and nothing else. It has
 * to be UTF-8, with no byte order mark. Numbers are as JSON writes them: no +, no leading zeros, no NaN or infinity.
 * Strings escape control characters, and a \u surrogate has to be one of a pair.
 *
 * Its strings and lists come from context.allocator; on an error, whatever was made is given back.
 *
 * @param text The text; only read, and nothing in the result points into it.
 * @param options Its nesting limit and whether duplicate names are allowed.
 * @return The value, which free_value gives back with the same context.allocator; or why the text isn't JSON, and
 *     where.
 */
parse :: fn(text : string, options := ParseOptions.{}) -> Result[Value, ParseError] {
    scratch : u8[..]
    defer runtime.array_free(&scratch)
    parser := Parser.{text = string_bytes(text), options = options, scratch = &scratch}
    value : Value
    if read_value(&parser, &value) {
        skip_space(&parser)
        if parser.at < parser.text.count {
            fail(&parser, .TrailingText, parser.at)
        }
    }
    match parser.error {
        case Some(kind) => {
            free_value(&value)
            offset :: if kind == .OutOfMemory { cast[usize](0) } else { parser.error_at }
            line, column :: line_and_column(parser.text, offset)
            return .Error(ParseError.{kind = kind, offset = offset, line = line, column = column})
        }
        case None => return .Ok(value)
    }
}

/**
 * Say which line and column a byte is on.
 *
 * @param text The text.
 * @param offset The byte, from 0 to text.count.
 * @return line From 1, counting line feeds before offset.
 * @return column From 1, in bytes since the last line feed.
 */
line_and_column :: fn(text : u8[], offset : usize) -> (line : usize, column : usize) {
    line : usize = 1
    column : usize = 1
    for byte, index in text {
        if index >= offset {
            break
        }
        if byte == cast[u8]('\n') {
            line += 1
            column = 1
        }
        else {
            column += 1
        }
    }
    return line, column
}

/**
 * Note what went wrong, if nothing has yet.
 *
 * @param parser The parser.
 * @param kind What.
 * @param offset Where.
 * @return false, for read functions to return.
 */
fail :: fn(parser : ptr[mut Parser], kind : ParseErrorKind, offset : usize) -> bool {
    if parser.error == null {
        parser.error = kind
        parser.error_at = offset
    }
    return false
}

/**
 * Step past whitespace: spaces, tabs, line feeds and carriage returns.
 *
 * @param parser The parser, left at the first byte that isn't one, or the end.
 */
skip_space :: fn(parser : ptr[mut Parser]) {
    loop {
        if parser.at >= parser.text.count {
            return void
        }
        byte :: parser.text[parser.at]
        if byte != cast[u8](' ') && byte != cast[u8]('\t') && byte != cast[u8]('\n') && byte != cast[u8]('\r') {
            return void
        }
        parser.at += 1
    }
}

/**
 * Read one value, after any whitespace.
 *
 * @param parser The parser, left after the value.
 * @param value Where it goes; a zeroed Null, which on failure may hold part of the value, for free_value.
 * @return Whether it was read; when not, parser.error says why.
 */
read_value :: fn(parser : ptr[mut Parser], value : ptr[mut Value]) -> bool {
    skip_space(parser)
    if parser.at >= parser.text.count {
        return fail(parser, .UnexpectedEnd, parser.at)
    }
    byte :: parser.text[parser.at]
    if byte == cast[u8]('{') {
        return read_object(parser, value)
    }
    if byte == cast[u8]('[') {
        return read_array(parser, value)
    }
    if byte == cast[u8]('"') {
        value.kind = .String
        return read_string(parser, &value.text)
    }
    if byte == cast[u8]('-') || (byte >= cast[u8]('0') && byte <= cast[u8]('9')) {
        return read_number(parser, value)
    }
    if read_word(parser, "true") {
        value.kind = .Bool
        value.boolean = true
        return true
    }
    if read_word(parser, "false") {
        value.kind = .Bool
        return true
    }
    if read_word(parser, "null") {
        return true
    }
    return fail(parser, .UnexpectedCharacter, parser.at)
}

/**
 * Read a word, if it's next.
 *
 * @param parser The parser, moved past the word when it's there.
 * @param word The word, like true.
 * @return Whether it was there.
 */
read_word :: fn(parser : ptr[mut Parser], word : string) -> bool {
    if parser.text.count - parser.at < word.count {
        return false
    }
    for character, index in word {
        if parser.at + index >= parser.text.count || parser.text[parser.at + index] != cast[u8](character) {
            return false
        }
    }
    parser.at += word.count
    return true
}

/**
 * Step past ASCII digits.
 *
 * @param parser The parser, left at the first byte that isn't one.
 * @return How many there were.
 */
skip_digits :: fn(parser : ptr[mut Parser]) -> usize {
    start :: parser.at
    loop {
        if parser.at >= parser.text.count || !is_digit(parser.text[parser.at]) {
            return parser.at - start
        }
        parser.at += 1
    }
}

/**
 * Tell whether the next byte is one of two.
 *
 * @param parser The parser; only read.
 * @param a One byte.
 * @param b The other, which may be the same.
 * @return Whether there's a next byte and it's a or b.
 */
next_is :: fn(parser : ptr[Parser], a : char, b : char) -> bool {
    if parser.at >= parser.text.count {
        return false
    }
    byte :: parser.text[parser.at]
    return byte == cast[u8](a) || byte == cast[u8](b)
}

/**
 * Read a number: -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)?
 *
 * @param parser The parser, at a - or a digit, left after the number.
 * @param value Where it goes, its text copied.
 * @return Whether it was read.
 */
read_number :: fn(parser : ptr[mut Parser], value : ptr[mut Value]) -> bool {
    start :: parser.at
    if next_is(parser, '-', '-') {
        parser.at += 1
    }
    if next_is(parser, '0', '0') {
        parser.at += 1
        if parser.at < parser.text.count && is_digit(parser.text[parser.at]) {
            return fail(parser, .InvalidNumber, start)
        }
    }
    else if skip_digits(parser) == 0 {
        return fail(parser, .InvalidNumber, start)
    }
    if next_is(parser, '.', '.') {
        parser.at += 1
        if skip_digits(parser) == 0 {
            return fail(parser, .InvalidNumber, start)
        }
    }
    if next_is(parser, 'e', 'E') {
        parser.at += 1
        if next_is(parser, '+', '-') {
            parser.at += 1
        }
        if skip_digits(parser) == 0 {
            return fail(parser, .InvalidNumber, start)
        }
    }
    end :: parser.at
    if end > parser.text.count || start > end {
        return fail(parser, .InvalidNumber, start)
    }
    written :: string_of_bytes(parser.text[start..<end])
    match strings.clone(written) {
        case Ok(copy) => value.text = copy
        case Error(error) => return fail(parser, .OutOfMemory, 0)
    }
    value.kind = .Number
    // The grammar above is a part of what parse_64 reads, so it always gives a number
    value.number = math.parse_64(written) or_else 0
    return true
}

/**
 * Read four hex digits, as after \u.
 *
 * @param parser The parser; only read.
 * @param from Where the first digit is.
 * @return Their value, 0 to 0xffff; null if there aren't four hex digits there.
 */
read_hex_4 :: fn(parser : ptr[Parser], from : usize) -> u32? {
    if from > parser.text.count || parser.text.count - from < 4 {
        return null
    }
    result : u32 = 0
    for index in from..<from + 4 {
        if index >= parser.text.count {
            return null
        }
        digit :: hex.digit_value(parser.text[index]) or_return null
        result = result * 16 + cast[u32](digit)
    }
    return result
}

/**
 * Add a byte to the parser's scratch.
 *
 * @param parser The parser.
 * @param byte The byte.
 * @return Whether there was the memory; when not, parser.error is OutOfMemory.
 */
add_scratch :: fn(parser : ptr[mut Parser], byte : u8) -> bool {
    if runtime.array_try_add(parser.scratch, byte) != null {
        return fail(parser, .OutOfMemory, 0)
    }
    return true
}

/**
 * Read a string, unescaping it.
 *
 * @param parser The parser, at its opening ", left after its closing one.
 * @param into Where its text goes, a copy of its own from context.allocator; empty for "".
 * @return Whether it was read.
 */
read_string :: fn(parser : ptr[mut Parser], into : ptr[mut string]) -> bool {
    parser.at += 1
    runtime.array_reset(parser.scratch)
    loop {
        if parser.at >= parser.text.count {
            return fail(parser, .UnexpectedEnd, parser.at)
        }
        byte :: parser.text[parser.at]
        if byte == cast[u8]('"') {
            parser.at += 1
            break
        }
        if byte < 0x20 {
            return fail(parser, .ControlCharacter, parser.at)
        }
        if byte == cast[u8]('\\') {
            if !read_escape(parser) {
                return false
            }
            continue
        }
        if byte < 0x80 {
            if !add_scratch(parser, byte) {
                return false
            }
            parser.at += 1
            continue
        }
        point, length :: unicode.decode(parser.text, parser.at)
        if length == 0 {
            return fail(parser, .InvalidUtf8, parser.at)
        }
        for index in parser.at..<parser.at + length {
            if index < parser.text.count && !add_scratch(parser, parser.text[index]) {
                return false
            }
        }
        parser.at += length
    }
    if parser.scratch.count == 0 {
        return true
    }
    held :: parser.scratch^
    match strings.clone(string_of_bytes(held[0..<held.count])) {
        case Ok(copy) => into^ = copy
        case Error(error) => return fail(parser, .OutOfMemory, 0)
    }
    return true
}

/**
 * Read an escape in a string, adding what it stands for to the scratch as UTF-8.
 *
 * @param parser The parser, at the \, left after the escape (both of a surrogate pair's).
 * @return Whether it was read.
 */
read_escape :: fn(parser : ptr[mut Parser]) -> bool {
    start :: parser.at
    next :: start + 1
    if next >= parser.text.count {
        return fail(parser, .UnexpectedEnd, parser.text.count)
    }
    kind :: parser.text[next]
    simple : u8 = 0
    if kind == cast[u8]('"') || kind == cast[u8]('\\') || kind == cast[u8]('/') {
        simple = kind
    }
    else if kind == cast[u8]('b') {
        simple = 0x08
    }
    else if kind == cast[u8]('f') {
        simple = 0x0c
    }
    else if kind == cast[u8]('n') {
        simple = 0x0a
    }
    else if kind == cast[u8]('r') {
        simple = 0x0d
    }
    else if kind == cast[u8]('t') {
        simple = 0x09
    }
    else if kind != cast[u8]('u') {
        return fail(parser, .InvalidEscape, start)
    }
    if kind != cast[u8]('u') {
        parser.at += 2
        return add_scratch(parser, simple)
    }
    point := read_hex_4(parser, start + 2) or_return fail(parser, .InvalidEscape, start)
    parser.at += 6
    if point >= 0xdc00 && point <= 0xdfff {
        return fail(parser, .InvalidEscape, start)
    }
    if point >= 0xd800 && point <= 0xdbff {
        // A high surrogate, which has to have a \u low one after it
        if !read_word(parser, "\\u") {
            return fail(parser, .InvalidEscape, start)
        }
        low :: read_hex_4(parser, parser.at) or_return fail(parser, .InvalidEscape, start)
        if low < 0xdc00 || low > 0xdfff {
            return fail(parser, .InvalidEscape, start)
        }
        parser.at += 4
        point = 0x10000 + ((point - 0xd800) << 10) + (low - 0xdc00)
    }
    encoded : u8[4]
    length :: unicode.encode(point, encoded[0..<4])
    for index in 0..<length {
        if index < 4 && !add_scratch(parser, encoded[index]) {
            return false
        }
    }
    return true
}

/**
 * Step into an array or object, if it's not too deep.
 *
 * @param parser The parser, at the [ or {, left after it.
 * @return Whether it may be read; when not, parser.error is TooDeep.
 */
enter :: fn(parser : ptr[mut Parser]) -> bool {
    if parser.depth >= parser.options.max_depth {
        return fail(parser, .TooDeep, parser.at)
    }
    parser.depth += 1
    parser.at += 1
    return true
}

/**
 * After an element or member, step past whitespace and the , or closing bracket that follows it.
 *
 * @param parser The parser, left after the , or bracket.
 * @param closing ] or }.
 * @return 1 after a ,, 0 after the closing bracket, -1 for anything else, with parser.error set.
 */
after_item :: fn(parser : ptr[mut Parser], closing : char) -> int {
    skip_space(parser)
    if parser.at >= parser.text.count {
        fail(parser, .UnexpectedEnd, parser.at)
        return -1
    }
    byte :: parser.text[parser.at]
    parser.at += 1
    if byte == cast[u8](',') {
        return 1
    }
    if byte == cast[u8](closing) {
        return 0
    }
    fail(parser, .UnexpectedCharacter, parser.at - 1)
    return -1
}

/**
 * Read an array.
 *
 * @param parser The parser, at its [, left after its ].
 * @param value Where it goes, its elements added as they're read.
 * @return Whether it was read.
 */
read_array :: fn(parser : ptr[mut Parser], value : ptr[mut Value]) -> bool {
    if !enter(parser) {
        return false
    }
    value.kind = .Array
    skip_space(parser)
    if next_is(parser, ']', ']') {
        parser.at += 1
        parser.depth -= 1
        return true
    }
    loop {
        if runtime.array_try_add(&value.items, Value.{}) != null {
            return fail(parser, .OutOfMemory, 0)
        }
        last :: value.items.count - 1
        if last >= value.items.count || !read_value(parser, &value.items[last]) {
            return false
        }
        next :: after_item(parser, ']')
        if next < 0 {
            return false
        }
        if next == 0 {
            break
        }
    }
    parser.depth -= 1
    return true
}

/**
 * Read an object.
 *
 * @param parser The parser, at its {, left after its }.
 * @param value Where it goes, its members added as they're read.
 * @return Whether it was read, and its names are unique when they have to be.
 */
read_object :: fn(parser : ptr[mut Parser], value : ptr[mut Value]) -> bool {
    start :: parser.at
    if !enter(parser) {
        return false
    }
    value.kind = .Object
    skip_space(parser)
    if next_is(parser, '}', '}') {
        parser.at += 1
        parser.depth -= 1
        return true
    }
    loop {
        skip_space(parser)
        if parser.at >= parser.text.count {
            return fail(parser, .UnexpectedEnd, parser.at)
        }
        if parser.text[parser.at] != cast[u8]('"') {
            return fail(parser, .UnexpectedCharacter, parser.at)
        }
        if runtime.array_try_add(&value.members, Member.{}) != null {
            return fail(parser, .OutOfMemory, 0)
        }
        last :: value.members.count - 1
        if last >= value.members.count {
            return false
        }
        member :: &value.members[last]
        if !read_string(parser, &member.name) {
            return false
        }
        skip_space(parser)
        if parser.at >= parser.text.count {
            return fail(parser, .UnexpectedEnd, parser.at)
        }
        if parser.text[parser.at] != cast[u8](':') {
            return fail(parser, .UnexpectedCharacter, parser.at)
        }
        parser.at += 1
        if !read_value(parser, &member.value) {
            return false
        }
        next :: after_item(parser, '}')
        if next < 0 {
            return false
        }
        if next == 0 {
            break
        }
    }
    parser.depth -= 1
    if !parser.options.allow_duplicate_names && has_duplicate_names(parser, value) {
        return fail(parser, .DuplicateName, start)
    }
    return parser.error == null
}

/**
 * Tell whether an object has two members with the same name, by sorting a list of its names, so it takes
 * O(n log n) whatever the names are.
 *
 * @param parser The parser, whose error is OutOfMemory when there isn't the memory for the list.
 * @param value The object; only read.
 * @return Whether two names are the same; false when there wasn't the memory to check.
 */
has_duplicate_names :: fn(parser : ptr[mut Parser], value : ptr[Value]) -> bool {
    count :: value.members.count
    if count < 2 {
        return false
    }
    names, error :: runtime.new_array(string, count)
    if error != null {
        fail(parser, .OutOfMemory, 0)
        return false
    }
    defer runtime.free_array(names)
    for &member, index in value.members {
        if index < names.count {
            names[index] = member.name
        }
    }
    slices.sort_by(names, name_less)
    for index in 1..<names.count {
        if strings.equal(names[index - 1], names[index]) {
            return true
        }
    }
    return false
}

/**
 * Order names by their bytes, for has_duplicate_names' sort.
 *
 * @param a One name.
 * @param b The other.
 * @return Whether a comes before b.
 */
name_less :: fn(a : string, b : string) -> bool {
    return strings.compare(a, b) < 0
}
