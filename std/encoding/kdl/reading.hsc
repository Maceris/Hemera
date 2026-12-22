package kdl

import runtime from "base:runtime"
import hex from "std:encoding/hex"
import slices from "std:slices"
import strings from "std:strings"
import unicode from "std:unicode"

/** How parse reads, beyond what the specification fixes. */
ParseOptions :: struct {
    /**
     * How deeply children blocks may nest, those commented out with /- too: one more inside one another is TooDeep.
     * parse calls itself for each level, so this bounds the stack it takes, about a kilobyte a level. Block comments,
     * which may nest as well, take none, and aren't limited.
     */
    max_depth : usize = 128,
}

/** Why parse gave no document; describe says each in words. */
ParseErrorKind :: enum {
    /** A node was to start, and what's there can't start one, like a } that closes nothing. */
    ExpectedNode,
    /**
     * A value was to start, after a property's = or an argument's type annotation, and what's there can't start one.
     */
    ExpectedValue,
    /** A name or type annotation was to be there, and what's there isn't a string: a number, a keyword or neither. */
    ExpectedString,
    /** A ( with a string after it that no ) follows. */
    UnclosedType,
    /** An argument or property right after what's before it, like "a""b", with no whitespace between. */
    MissingSpace,
    /** An argument or property after a children block, even one commented out. */
    EntryAfterChildren,
    /** A second children block. */
    SecondChildren,
    /** Something after a children block that doesn't end the node, or in a node, that can't be there, like a ]. */
    UnexpectedCharacter,
    /** The text ended where something had to follow: after a /-, a type annotation or a property's =. */
    UnexpectedEnd,
    /** A { without its }; it's at the {. */
    UnclosedChildren,
    /** A string without its closing quotes; it's at the string's start. */
    UnclosedString,
    /** A block comment without its closing one; it's at the outermost one's start. */
    UnclosedComment,
    /** A \ outside a string with something other than whitespace and comments between it and the line's end. */
    InvalidContinuation,
    /** A number not written as KDL writes one, like 0x without digits, 1., .5 or 12ab. */
    InvalidNumber,
    /** true, false, null, inf, -inf or nan without its #, which has to be quoted to be a string. */
    BareKeyword,
    /** A # that starts neither a raw string nor one of KDL's keywords. */
    UnknownKeyword,
    /** A line's end in a string in single quotation marks, which only one in triple ones may have. */
    NewlineInString,
    /**
     * A \ in a string followed by none of "\bfnrts, whitespace, or u{ with 1 to 6 hex digits of a scalar value and }.
     */
    InvalidEscape,
    /** Three quotation marks opening a string, not followed by a new line. */
    MultilineOpening,
    /** A multi-line string with something other than whitespace before its closing quotation marks on their line. */
    MultilineClosing,
    /** A line of a multi-line string that doesn't start with the whitespace its last line has. */
    MultilineIndent,
    /** A code point KDL allows nowhere as itself, like a control character or a byte order mark past the start. */
    DisallowedCharacter,
    /** Bytes that aren't well-formed UTF-8. */
    InvalidUtf8,
    /** Children blocks nested more deeply than ParseOptions.max_depth. */
    TooDeep,
    /** There wasn't the memory for the document. */
    OutOfMemory,
}

/** Why parse gave no document, and where. */
ParseError :: struct {
    kind : ParseErrorKind,
    /** What the problem's at: the text's end for UnexpectedEnd, and its start for OutOfMemory. */
    position : Position,
}

/** Where parse is in the text, and what went wrong. */
Parser :: struct #scoped {
    text : u8[],
    /** The next byte to read. */
    at : usize,
    /** How many children blocks the node being read is inside. */
    depth : usize,
    options : ParseOptions,
    /** Where positions have been worked out up to, so each goes on from the one before. */
    located : Position,
    /** A string's or number's bytes as they're worked out, before they're copied to one of its own size. */
    scratch : ptr[mut u8[..]],
    /** A multi-line string's lines before their indentation is taken off, each ended by a line feed. */
    lines : ptr[mut u8[..]],
    /** Where in the text each of lines' lines starts. */
    line_starts : ptr[mut usize[..]],
    /** What went wrong, once something has. */
    error : ParseErrorKind?,
    /** Where it went wrong. */
    error_at : usize,
}

/**
 * Read KDL 2.0 text into a document, strictly, as the specification's grammar has it.
 *
 * The text is UTF-8, with or without a byte order mark. What /- comments out is read as strictly as the rest, then
 * dropped. Of a node's properties with the same name, only the last is kept. Text of any size and any bytes is safe to
 * give it: it takes time in proportion to the text (more for the properties of one node, which are sorted), and stack
 * for no more levels than options allows.
 *
 * Its strings and lists come from context.allocator; on an error, whatever was made is given back.
 *
 * @param text The text; only read, and nothing in the result points into it.
 * @param options Its nesting limit.
 * @return The document, which free_document gives back with the same context.allocator; or why the text isn't KDL 2.0,
 *     and where, of the first problem in it.
 */
parse :: fn(text : string, options := ParseOptions.{}) -> Result[Document, ParseError] #unrestricted {
    scratch : u8[..]
    defer runtime.array_free(&scratch)
    lines : u8[..]
    defer runtime.array_free(&lines)
    line_starts : usize[..]
    defer runtime.array_free(&line_starts)
    bytes :: string_bytes(text)
    parser := Parser.{
        text = bytes,
        options = options,
        located = Position.{line = 1, column = 1},
        scratch = &scratch,
        lines = &lines,
        line_starts = &line_starts,
    }
    if byte_at(bytes, 0) == 0xef && byte_at(bytes, 1) == 0xbb && byte_at(bytes, 2) == 0xbf {
        parser.at = 3
        parser.located.offset = 3
    }
    first :: parser.located
    document := Document.{version = version_marker(bytes, parser.at)}
    if read_nodes(&parser, &document.nodes) && parser.at < bytes.count {
        // Only a } ends nodes before the text does
        fail(&parser, .ExpectedNode, parser.at)
    }
    match parser.error {
        case Some(kind) => {
            free_document(&document)
            // It may be before what's been located, like an unclosed string's start
            parser.located = first
            offset :: if kind == .OutOfMemory { cast[usize](0) } else { parser.error_at }
            return .Error(ParseError.{kind = kind, position = locate(&parser, offset)})
        }
        case None => return .Ok(document)
    }
}

/**
 * Say in words why text isn't KDL, for whoever wrote it.
 *
 * @param kind Why.
 * @return One clause without a capital or full stop, like "this string is never closed"; a constant, nothing to free.
 */
describe :: fn(kind : ParseErrorKind) -> string {
    match kind {
        case .ExpectedNode => return "expected a node, which starts with its name"
        case .ExpectedValue => return "expected a value: a string, a number, #true, #false or #null"
        case .ExpectedString => return "expected a string here; a number or keyword has to be quoted to be one"
        case .UnclosedType => return "expected a ) after the type annotation's name"
        case .MissingSpace => return "expected whitespace before this argument or property"
        case .EntryAfterChildren => return "arguments and properties have to come before the node's children"
        case .SecondChildren => return "a node can have only one children block"
        case .UnexpectedCharacter => return "expected a new line, a ; or a } to end the node"
        case .UnexpectedEnd => return "the document ended in the middle of a node"
        case .UnclosedChildren => return "this { is never closed"
        case .UnclosedString => return "this string is never closed"
        case .UnclosedComment => return "this comment is never closed"
        case .InvalidContinuation => return "only whitespace and comments can follow a \\ that continues a line"
        case .InvalidNumber => return "this isn't a valid number; quote it if it's a string"
        case .BareKeyword => return "this keyword needs a # before it, or quotes if it's a string"
        case .UnknownKeyword => return "unknown keyword; they're #true, #false, #null, #inf, #-inf and #nan"
        case .NewlineInString => return "a string can't go over lines unless it's in triple quotes"
        case .InvalidEscape => return "invalid escape; they're \\n \\r \\t \\s \\b \\f \\\" \\\\ and \\u{1F600}"
        case .MultilineOpening => return "a multi-line string has to start on the line after its opening quotes"
        case .MultilineClosing => return "a multi-line string's closing quotes have to be on a line of their own"
        case .MultilineIndent => return "this line has to start with the same whitespace as the closing quotes' line"
        case .DisallowedCharacter => return "this character can't be in a document; \\u{...} writes it in a string"
        case .InvalidUtf8 => return "the document isn't valid UTF-8 here"
        case .TooDeep => return "children are nested too deeply"
        case .OutOfMemory => return "there wasn't enough memory for the document"
    }
}

/**
 * Read the version the text's first line says it's for: /- kdl-version and 1 or 2, and nothing else on the line.
 *
 * It's written as a node commented out, so parse still reads it as one, and it makes none.
 *
 * @param bytes The text; only read.
 * @param start Where the first line starts: 0, or after a byte order mark.
 * @return 1 or 2; null when the text doesn't start with such a line, spelled exactly so.
 */
version_marker :: fn(bytes : u8[], start : usize) -> u8? {
    if byte_at(bytes, start) != cast[u8]('/') || byte_at(bytes, start + 1) != cast[u8]('-') {
        return null
    }
    at := after_spaces(bytes, start + 2)
    for byte in string_bytes("kdl-version") {
        if byte_at(bytes, at) != byte {
            return null
        }
        at += 1
    }
    number :: after_spaces(bytes, at)
    version :: byte_at(bytes, number)
    if number == at || (version != cast[u8]('1') && version != cast[u8]('2')) {
        return null
    }
    if newline_length(bytes, after_spaces(bytes, number + 1)) == 0 {
        return null
    }
    return version - cast[u8]('0')
}

/**
 * Step past whitespace on a line.
 *
 * @param bytes The text; only read.
 * @param start Where to start; any number.
 * @return Where the first code point that isn't whitespace is, start itself when that's one.
 */
after_spaces :: fn(bytes : u8[], start : usize) -> usize {
    at := start
    loop {
        point, length :: unicode.decode(bytes, at)
        if length == 0 || !is_space(point) {
            return at
        }
        at += length
    }
}

/**
 * Say how many bytes the newline at a place takes.
 *
 * @param bytes The text; only read.
 * @param at Where to look; any number.
 * @return 1 to 3, 2 for CR LF, which is one newline; 0 when there isn't one there.
 */
newline_length :: fn(bytes : u8[], at : usize) -> usize {
    point, length :: unicode.decode(bytes, at)
    if length == 0 || !is_newline(point) {
        return 0
    }
    if point == 0x0d && byte_at(bytes, at + 1) == 0x0a {
        return 2
    }
    return length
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
 * Note that what's at a place isn't what should be: the text's end, or something that can't be in a document at all,
 * or else what the caller says.
 *
 * @param parser The parser, at the place.
 * @param kind What it is when there's an ordinary character there.
 * @return false, for read functions to return.
 */
fail_here :: fn(parser : ptr[mut Parser], kind : ParseErrorKind) -> bool {
    if parser.at >= parser.text.count {
        return fail(parser, .UnexpectedEnd, parser.at)
    }
    start :: parser.at
    if !step(parser) {
        return false
    }
    return fail(parser, kind, start)
}

/**
 * Work out a place's line and column, going on from the last one asked for.
 *
 * @param parser The parser.
 * @param offset The place, at or after the last one asked for, and at most the text's count.
 * @return Its position.
 */
locate :: fn(parser : ptr[mut Parser], offset : usize) -> Position {
    position := parser.located
    for index in position.offset..<max(offset, position.offset) {
        byte :: byte_at(parser.text, index)
        if byte == 0x0a || (byte == 0x0d && byte_at(parser.text, index + 1) != 0x0a) {
            position.line += 1
            position.column = 1
        }
        else {
            position.column += 1
        }
    }
    position.offset = max(offset, position.offset)
    parser.located = position
    return position
}

/**
 * Step past one code point, checking it may be in a document.
 *
 * @param parser The parser, not at the text's end; left after the code point.
 * @return Whether it may; when not, parser.error is InvalidUtf8 or DisallowedCharacter, and the parser stays.
 */
step :: fn(parser : ptr[mut Parser]) -> bool {
    point, length :: unicode.decode(parser.text, parser.at)
    if length == 0 {
        return fail(parser, .InvalidUtf8, parser.at)
    }
    if is_disallowed(point) {
        return fail(parser, .DisallowedCharacter, parser.at)
    }
    parser.at += length
    return true
}

/**
 * Tell whether two characters are next.
 *
 * @param parser The parser; only read.
 * @param first The one at the parser's place.
 * @param second The one after it.
 * @return Whether both are there.
 */
next_are :: fn(parser : ptr[Parser], first : char, second : char) -> bool {
    return byte_at(parser.text, parser.at) == cast[u8](first) && byte_at(parser.text, parser.at + 1) == cast[u8](second)
}

/**
 * Tell whether a character is next.
 *
 * @param parser The parser; only read.
 * @param character The character.
 * @return Whether it's there.
 */
next_is :: fn(parser : ptr[Parser], character : char) -> bool {
    return byte_at(parser.text, parser.at) == cast[u8](character)
}

/**
 * Add bytes to one of the parser's buffers.
 *
 * @param parser The parser, whose error is OutOfMemory when there isn't the memory.
 * @param into Which buffer.
 * @param bytes The bytes, not in that buffer.
 * @return Whether there was the memory.
 */
add_bytes :: fn(parser : ptr[mut Parser], into : ptr[mut u8[..]], bytes : u8[]) -> bool {
    for byte in bytes {
        if runtime.array_try_add(into, byte) != null {
            return fail(parser, .OutOfMemory, 0)
        }
    }
    return true
}

/**
 * Add part of the text to one of the parser's buffers.
 *
 * @param parser The parser, whose error is OutOfMemory when there isn't the memory.
 * @param into Which buffer.
 * @param start The first byte.
 * @param end The byte past the last.
 * @return Whether there was the memory.
 */
add_text :: fn(parser : ptr[mut Parser], into : ptr[mut u8[..]], start : usize, end : usize) -> bool {
    return add_bytes(parser, into, string_bytes(strings.slice(string_of_bytes(parser.text), start, end)))
}

/**
 * Copy bytes to a string of its own.
 *
 * @param parser The parser, whose error is OutOfMemory when there isn't the memory.
 * @param bytes The bytes, well-formed UTF-8.
 * @param into Where the string goes, from context.allocator; empty, without memory, for no bytes.
 * @return Whether there was the memory.
 */
copy_out :: fn(parser : ptr[mut Parser], bytes : u8[], into : ptr[mut string]) -> bool {
    if bytes.count == 0 {
        into^ = ""
        return true
    }
    match strings.clone(string_of_bytes(bytes)) {
        case Ok(copy) => into^ = copy
        case Error(error) => return fail(parser, .OutOfMemory, 0)
    }
    return true
}

/**
 * Step past a // comment, up to its line's end.
 *
 * @param parser The parser, at the //, left at the newline or the text's end.
 * @return Whether everything in it may be in a document.
 */
skip_line_comment :: fn(parser : ptr[mut Parser]) -> bool {
    loop {
        if parser.at >= parser.text.count || newline_length(parser.text, parser.at) > 0 {
            return true
        }
        if !step(parser) {
            return false
        }
    }
}

/**
 * Step past a block comment, and those nested in it.
 *
 * @param parser The parser, at its opening, left after its closing.
 * @return Whether it was closed, and everything in it may be in a document.
 */
skip_block_comment :: fn(parser : ptr[mut Parser]) -> bool {
    start :: parser.at
    open : usize = 0
    loop {
        if parser.at >= parser.text.count {
            return fail(parser, .UnclosedComment, start)
        }
        if next_are(parser, '/', '*') {
            open += 1
            parser.at += 2
        }
        else if next_are(parser, '*', '/') {
            open -= 1
            parser.at += 2
            if open == 0 {
                return true
            }
        }
        else if !step(parser) {
            return false
        }
    }
}

/**
 * Step past whitespace and block comments, which a line can go on after.
 *
 * @param parser The parser, left at the first thing that's neither, or where a comment went wrong.
 * @return Whether every comment was read.
 */
skip_blanks :: fn(parser : ptr[mut Parser]) -> bool {
    loop {
        parser.at = after_spaces(parser.text, parser.at)
        if !next_are(parser, '/', '*') {
            return true
        }
        if !skip_block_comment(parser) {
            return false
        }
    }
}

/**
 * Step past what may separate the parts of a node: whitespace, block comments, and lines continued with a \.
 *
 * @param parser The parser, left at the first thing that's none of them.
 * @return Whether each was read.
 */
skip_node_space :: fn(parser : ptr[mut Parser]) -> bool {
    loop {
        if !skip_blanks(parser) {
            return false
        }
        if !next_is(parser, '\\') {
            return true
        }
        parser.at += 1
        if !skip_blanks(parser) || (next_are(parser, '/', '/') && !skip_line_comment(parser)) {
            return false
        }
        length :: newline_length(parser.text, parser.at)
        if length == 0 && parser.at < parser.text.count {
            return fail_here(parser, .InvalidContinuation)
        }
        parser.at += length
    }
}

/**
 * Step past what may be between nodes: what may be in one, newlines and // comments.
 *
 * @param parser The parser, left at the first thing that's none of them.
 * @return Whether each was read.
 */
skip_line_space :: fn(parser : ptr[mut Parser]) -> bool {
    loop {
        if !skip_node_space(parser) {
            return false
        }
        if next_are(parser, '/', '/') {
            if !skip_line_comment(parser) {
                return false
            }
            continue
        }
        length :: newline_length(parser.text, parser.at)
        if length == 0 {
            return true
        }
        parser.at += length
    }
}

/**
 * Step past a /-, if there's one, and the whitespace, newlines and comments that may follow it.
 *
 * @param parser The parser, left at what's commented out, or where it was without one.
 * @return Whether there was one; parser.error says when something after it went wrong.
 */
skip_slashdash :: fn(parser : ptr[mut Parser]) -> bool {
    if !next_are(parser, '/', '-') {
        return false
    }
    parser.at += 2
    skip_line_space(parser)
    return true
}

/**
 * Read nodes up to the text's end or a }.
 *
 * @param parser The parser, left at the end or the }.
 * @param nodes Where they go, added as they're read; on failure they may have part of one, for free_nodes.
 * @return Whether they were read; when not, parser.error says why.
 */
read_nodes :: fn(parser : ptr[mut Parser], nodes : ptr[mut Node[..]]) -> bool {
    loop {
        if !skip_line_space(parser) {
            return false
        }
        if parser.at >= parser.text.count || next_is(parser, '}') {
            return true
        }
        dropped :: skip_slashdash(parser)
        if parser.error != null {
            return false
        }
        if dropped {
            commented : Node[..]
            read :: read_node(parser, &commented)
            free_nodes(&commented)
            if !read {
                return false
            }
        }
        else if !read_node(parser, nodes) {
            return false
        }
    }
}

/**
 * Read a node, and the newline, ; or // comment that ends it.
 *
 * @param parser The parser, at its name or type annotation, left after what ends it, or at the text's end or the } of
 *     the block it's in.
 * @param nodes Where it goes, added at the end before it's read, so on failure it's there in part.
 * @return Whether it was read.
 */
read_node :: fn(parser : ptr[mut Parser], nodes : ptr[mut Node[..]]) -> bool {
    if runtime.array_try_add(nodes, Node.{}) != null {
        return fail(parser, .OutOfMemory, 0)
    }
    last :: nodes.count - 1
    if last >= nodes.count {
        return false
    }
    node :: &nodes[last]
    if !read_type(parser, &node.type_name, &node.type_position) {
        return false
    }
    first :: byte_at(parser.text, parser.at)
    if first == cast[u8]('{') || first == cast[u8]('}') || first == cast[u8](';') || first == cast[u8]('=') {
        return fail(parser, .ExpectedNode, parser.at)
    }
    node.position = locate(parser, parser.at)
    if !read_string(parser, &node.name) {
        return false
    }
    // Once there's a children block, one that's commented out too, only others that are may follow
    after_children := false
    has_children := false
    loop {
        before :: parser.at
        if !skip_node_space(parser) {
            return false
        }
        spaced :: parser.at > before
        dropped :: skip_slashdash(parser)
        if parser.error != null {
            return false
        }
        if next_is(parser, '{') {
            if has_children && !dropped {
                return fail(parser, .SecondChildren, parser.at)
            }
            after_children = true
            if dropped {
                commented : Node[..]
                read :: read_children(parser, &commented)
                free_nodes(&commented)
                if !read {
                    return false
                }
            }
            else {
                has_children = true
                if !read_children(parser, &node.children) {
                    return false
                }
            }
            continue
        }
        if !dropped {
            if parser.at >= parser.text.count || next_is(parser, '}') {
                break
            }
            if next_is(parser, ';') {
                parser.at += 1
                break
            }
            if next_are(parser, '/', '/') {
                if !skip_line_comment(parser) {
                    return false
                }
                parser.at += newline_length(parser.text, parser.at)
                break
            }
            length :: newline_length(parser.text, parser.at)
            if length > 0 {
                parser.at += length
                break
            }
        }
        if !starts_entry(parser) {
            return fail_here(parser, .UnexpectedCharacter)
        }
        if after_children {
            return fail(parser, .EntryAfterChildren, parser.at)
        }
        if !spaced && !dropped {
            return fail(parser, .MissingSpace, parser.at)
        }
        if dropped {
            commented : Node
            read :: read_entry(parser, &commented)
            free_entries(&commented)
            if !read {
                return false
            }
        }
        else if !read_entry(parser, node) {
            return false
        }
    }
    return drop_overridden(parser, node)
}

/**
 * Give back the arguments and properties of a node with nothing else in it.
 *
 * @param node The node; left empty.
 */
free_entries :: fn(node : ptr[mut Node]) {
    for &value in node.arguments {
        free_value(value)
    }
    runtime.array_free(&node.arguments)
    for &item in node.properties {
        free_text(item.name)
        free_value(&item.value)
    }
    runtime.array_free(&node.properties)
}

/**
 * Tell whether an argument or property could start here.
 *
 * @param parser The parser; only read.
 * @return Whether there's a (, a quotation mark, a # or something a string without quotes or a number may have.
 */
starts_entry :: fn(parser : ptr[Parser]) -> bool {
    if next_is(parser, '(') || next_is(parser, '"') || next_is(parser, '#') {
        return true
    }
    point, length :: unicode.decode(parser.text, parser.at)
    return length > 0 && is_identifier_point(point)
}

/**
 * Read a children block.
 *
 * @param parser The parser, at its {, left after its }.
 * @param nodes Where its nodes go.
 * @return Whether it was read, not nested too deeply, and closed.
 */
read_children :: fn(parser : ptr[mut Parser], nodes : ptr[mut Node[..]]) -> bool {
    start :: parser.at
    if parser.depth >= parser.options.max_depth {
        return fail(parser, .TooDeep, start)
    }
    parser.depth += 1
    parser.at += 1
    if !read_nodes(parser, nodes) {
        return false
    }
    if !next_is(parser, '}') {
        return fail(parser, .UnclosedChildren, start)
    }
    parser.at += 1
    parser.depth -= 1
    return true
}

/**
 * Read a type annotation, if there's one, and what may follow it.
 *
 * @param parser The parser, left at what's annotated.
 * @param name Where its name goes; as it was without one.
 * @param position Where the position of its ( goes; as it was without one.
 * @return Whether there was none or it was read, and something follows it.
 */
read_type :: fn(parser : ptr[mut Parser], name : ptr[mut string?], position : ptr[mut Position]) -> bool {
    if !next_is(parser, '(') {
        return true
    }
    position^ = locate(parser, parser.at)
    parser.at += 1
    if !skip_node_space(parser) {
        return false
    }
    text := ""
    if !read_string(parser, &text) {
        return false
    }
    name^ = text
    if !skip_node_space(parser) {
        return false
    }
    if !next_is(parser, ')') {
        return fail_here(parser, .UnclosedType)
    }
    parser.at += 1
    return skip_node_space(parser)
}

/**
 * Read an argument or a property.
 *
 * @param parser The parser, at a type annotation or the first character, left after the value.
 * @param node Whose it is, where it's added at the end before it's all read, so on failure it's there in part.
 * @return Whether it was read.
 */
read_entry :: fn(parser : ptr[mut Parser], node : ptr[mut Node]) -> bool {
    value : Value
    if !read_value(parser, &value) {
        free_value(&value)
        return false
    }
    if value.kind == .String && value.type_name == null {
        after :: parser.at
        if !skip_node_space(parser) {
            free_value(&value)
            return false
        }
        if next_is(parser, '=') {
            parser.at += 1
            item := Property.{name = value.text, position = value.position}
            if !skip_node_space(parser) || !read_value(parser, &item.value) {
                free_text(item.name)
                free_value(&item.value)
                return false
            }
            if runtime.array_try_add(&node.properties, item) != null {
                free_text(item.name)
                free_value(&item.value)
                return fail(parser, .OutOfMemory, 0)
            }
            return true
        }
        // The space is what separates it from what's next
        parser.at = after
    }
    if runtime.array_try_add(&node.arguments, value) != null {
        free_value(&value)
        return fail(parser, .OutOfMemory, 0)
    }
    return true
}

/** A property's name and where it is among its node's, for finding those with the same. */
NamedIndex :: struct {
    name : string,
    index : usize,
}

/**
 * Order properties by name, then by where they are, for sorting.
 *
 * @param a One property.
 * @param b The other.
 * @return Whether a's name is before b's, by their bytes, or it's the same and a was written first.
 */
named_before :: fn(a : NamedIndex, b : NamedIndex) -> bool {
    order :: strings.compare(a.name, b.name)
    return order < 0 || (order == 0 && a.index < b.index)
}

/**
 * List a node's properties in the order of their names.
 *
 * @param properties The properties; only read, and the names in the list are theirs.
 * @return names The list, of properties.count, from context.allocator, for runtime.free_array.
 * @return error Null, or why there wasn't the memory; names has nothing to free then.
 */
sorted_properties :: fn(properties : Property[]) -> (names : mut NamedIndex[], error : runtime.AllocatorError?) {
    names, error :: runtime.new_array(NamedIndex, properties.count)
    if error != null {
        return names, error
    }
    for &item, index in properties {
        if index < names.count {
            names[index] = NamedIndex.{name = item.name, index = index}
        }
    }
    slices.sort_by(names, named_before)
    return names, null
}

/**
 * Drop each of a node's properties that a later one with the same name overrides, by sorting their names, so it takes
 * O(n log n) whatever they are.
 *
 * @param parser The parser, whose error is OutOfMemory when there isn't the memory for the list of names.
 * @param node The node.
 * @return Whether there was the memory.
 */
drop_overridden :: fn(parser : ptr[mut Parser], node : ptr[mut Node]) -> bool {
    if node.properties.count < 2 {
        return true
    }
    names, error := sorted_properties(node.properties)
    if error != null {
        return fail(parser, .OutOfMemory, 0)
    }
    defer runtime.free_array(names)
    // In order, so a property the next has the name of is overridden, and its own name isn't looked at again
    overridden := false
    for index in 1..<names.count {
        at :: names[index - 1].index
        if strings.equal(names[index - 1].name, names[index].name) && at < node.properties.count {
            item :: &node.properties[at]
            free_text(item.name)
            free_value(&item.value)
            // Nothing read from text is on line 0
            item.position.line = 0
            overridden = true
        }
    }
    if !overridden {
        return true
    }
    kept : usize = 0
    for index in 0..<node.properties.count {
        item :: node.properties[index]
        if item.position.line > 0 && kept < node.properties.count {
            node.properties[kept] = item
            kept += 1
        }
    }
    if kept <= node.properties.count {
        runtime.array_remove_range(&node.properties, kept, node.properties.count)
    }
    return true
}

/**
 * Read a value, with its type annotation if it has one.
 *
 * @param parser The parser, at its start, left after it.
 * @param value Where it goes; a zeroed Null, which on failure may hold part of the value, for free_value.
 * @return Whether it was read.
 */
read_value :: fn(parser : ptr[mut Parser], value : ptr[mut Value]) -> bool {
    if !read_type(parser, &value.type_name, &value.type_position) {
        return false
    }
    if !starts_entry(parser) || next_is(parser, '(') {
        return fail_here(parser, .ExpectedValue)
    }
    value.position = locate(parser, parser.at)
    number, pointed :: starts_number(parser.text, parser.at)
    if number {
        return read_number(parser, value)
    }
    if next_is(parser, '#') && !starts_raw_string(parser) {
        return read_keyword(parser, value)
    }
    value.kind = .String
    return read_string(parser, &value.text)
}

/**
 * Tell whether a raw string starts here.
 *
 * @param parser The parser, at a #; only read.
 * @return Whether a quotation mark follows the #s.
 */
starts_raw_string :: fn(parser : ptr[Parser]) -> bool {
    return byte_at(parser.text, parser.at + count_hashes(parser.text, parser.at)) == cast[u8]('"')
}

/**
 * Count the #s in a row at a place.
 *
 * @param bytes The text; only read.
 * @param at Where they start; any number.
 * @return How many there are.
 */
count_hashes :: fn(bytes : u8[], at : usize) -> usize {
    count : usize = 0
    loop {
        if byte_at(bytes, at + count) != cast[u8]('#') {
            return count
        }
        count += 1
    }
}

/**
 * Read a keyword: #true, #false, #null, #inf, #-inf or #nan.
 *
 * @param parser The parser, at its #, left after it.
 * @param value Where it goes, #inf, #-inf and #nan as Numbers.
 * @return Whether it was one of them.
 */
read_keyword :: fn(parser : ptr[mut Parser], value : ptr[mut Value]) -> bool {
    start :: parser.at
    parser.at += 1
    if !skip_identifier(parser) {
        return false
    }
    word :: strings.slice(string_of_bytes(parser.text), start, parser.at)
    if strings.equal(word, "#null") {
        return true
    }
    if strings.equal(word, "#true") || strings.equal(word, "#false") {
        value.kind = .Bool
        value.boolean = strings.equal(word, "#true")
        return true
    }
    number :: keyword_number(word) or_return fail(parser, .UnknownKeyword, start)
    value.kind = .Number
    value.number = number
    return copy_out(parser, string_bytes(word), &value.text)
}

/**
 * Step past code points that may be in a string without quotes.
 *
 * @param parser The parser, left at the first that may not, or the text's end.
 * @return Whether it was stopped by something that may be in a document.
 */
skip_identifier :: fn(parser : ptr[mut Parser]) -> bool {
    loop {
        if parser.at >= parser.text.count {
            return true
        }
        start :: parser.at
        point, length :: unicode.decode(parser.text, start)
        if !step(parser) {
            return false
        }
        if !is_identifier_point(point) {
            parser.at = start
            return true
        }
    }
}

/**
 * Read a string, however it's written: without quotes, in one or three quotation marks, or raw.
 *
 * @param parser The parser, at its start, left after it.
 * @param into Where its text goes, a copy of its own from context.allocator; empty, without memory, for "".
 * @return Whether it was read.
 */
read_string :: fn(parser : ptr[mut Parser], into : ptr[mut string]) -> bool {
    start :: parser.at
    if !next_is(parser, '"') && !next_is(parser, '#') {
        return read_identifier(parser, into)
    }
    hashes :: count_hashes(parser.text, start)
    parser.at += hashes
    if !next_is(parser, '"') {
        return fail(parser, .ExpectedString, start)
    }
    if closes(parser, 3, 0) {
        parser.at += 3
        return read_lines(parser, start, hashes) && take_indentation_off(parser, start, hashes > 0, into)
    }
    parser.at += 1
    return read_quoted(parser, start, hashes, into)
}

/**
 * Tell whether a string's closing is next.
 *
 * @param parser The parser; only read.
 * @param quotes How many quotation marks it has.
 * @param hashes How many #s follow them.
 * @return Whether they're all there; more #s after them don't matter.
 */
closes :: fn(parser : ptr[Parser], quotes : usize, hashes : usize) -> bool {
    for index in 0..<quotes {
        if byte_at(parser.text, parser.at + index) != cast[u8]('"') {
            return false
        }
    }
    for index in 0..<hashes {
        if byte_at(parser.text, parser.at + quotes + index) != cast[u8]('#') {
            return false
        }
    }
    return true
}

/**
 * Read a string without quotes.
 *
 * @param parser The parser, at its start, left after it.
 * @param into Where its text goes, a copy of its own.
 * @return Whether there was one, and it's neither like a number nor a keyword.
 */
read_identifier :: fn(parser : ptr[mut Parser], into : ptr[mut string]) -> bool {
    start :: parser.at
    number, pointed :: starts_number(parser.text, start)
    if number {
        return fail(parser, .ExpectedString, start)
    }
    if pointed {
        return fail(parser, .InvalidNumber, start)
    }
    if !skip_identifier(parser) {
        return false
    }
    if parser.at == start {
        return fail_here(parser, .ExpectedString)
    }
    word :: strings.slice(string_of_bytes(parser.text), start, parser.at)
    if is_bare_keyword(word) {
        return fail(parser, .BareKeyword, start)
    }
    return copy_out(parser, string_bytes(word), into)
}

/**
 * Tell whether a word is a keyword without its #, which only quotes make a string.
 *
 * @param word The word.
 * @return Whether it's true, false, null, inf, -inf or nan.
 */
is_bare_keyword :: fn(word : string) -> bool {
    return strings.equal(word, "true")
        || strings.equal(word, "false")
        || strings.equal(word, "null")
        || strings.equal(word, "inf")
        || strings.equal(word, "-inf")
        || strings.equal(word, "nan")
}

/**
 * Read the rest of a string on one line.
 *
 * @param parser The parser, after its opening quotation mark, left after its closing.
 * @param start Where the string starts, its #s included.
 * @param hashes How many #s it has on each side; 0 when it isn't raw, and has escapes.
 * @param into Where its text goes, a copy of its own.
 * @return Whether it was read.
 */
read_quoted :: fn(parser : ptr[mut Parser], start : usize, hashes : usize, into : ptr[mut string]) -> bool {
    runtime.array_reset(parser.scratch)
    loop {
        at :: parser.at
        if at >= parser.text.count {
            return fail(parser, .UnclosedString, start)
        }
        if closes(parser, 1, hashes) {
            parser.at += 1 + hashes
            break
        }
        if newline_length(parser.text, at) > 0 {
            return fail(parser, .NewlineInString, at)
        }
        if hashes == 0 && next_is(parser, '\\') {
            if skip_escaped_space(parser) {
                continue
            }
            length :: add_escape(parser, parser.text, at)
            if length == 0 {
                return fail(parser, .InvalidEscape, at)
            }
            parser.at += length
            continue
        }
        if !step(parser) || !add_text(parser, parser.scratch, at, parser.at) {
            return false
        }
    }
    return copy_out(parser, parser.scratch^, into)
}

/**
 * Step past a \ in a string and the whitespace and newlines after it, which stand for nothing.
 *
 * @param parser The parser, at the \, left after the whitespace, or where it was when there's none.
 * @return Whether there was any.
 */
skip_escaped_space :: fn(parser : ptr[mut Parser]) -> bool {
    at := parser.at + 1
    loop {
        next :: after_spaces(parser.text, at) + newline_length(parser.text, after_spaces(parser.text, at))
        if next == at {
            break
        }
        at = next
    }
    if at == parser.at + 1 {
        return false
    }
    parser.at = at
    return true
}

/**
 * Read an escape other than whitespace's.
 *
 * @param bytes The text it's in; only read.
 * @param at Where its \ is.
 * @return point The code point it stands for.
 * @return length How many bytes it takes, the \ included, 2 to 10; 0 when it isn't an escape.
 */
read_escape :: fn(bytes : u8[], at : usize) -> (point : u32, length : usize) {
    kind :: byte_at(bytes, at + 1)
    if kind == cast[u8]('"') || kind == cast[u8]('\\') {
        return cast[u32](kind), 2
    }
    if kind == cast[u8]('n') {
        return 0x0a, 2
    }
    if kind == cast[u8]('r') {
        return 0x0d, 2
    }
    if kind == cast[u8]('t') {
        return 0x09, 2
    }
    if kind == cast[u8]('s') {
        return 0x20, 2
    }
    if kind == cast[u8]('b') {
        return 0x08, 2
    }
    if kind == cast[u8]('f') {
        return 0x0c, 2
    }
    if kind != cast[u8]('u') || byte_at(bytes, at + 2) != cast[u8]('{') {
        return 0, 0
    }
    point : u32 = 0
    for digits in 0..<7 {
        byte :: byte_at(bytes, at + 3 + cast[usize](digits))
        if byte == cast[u8]('}') && digits > 0 {
            surrogate :: point >= 0xd800 && point <= 0xdfff
            if surrogate || point > unicode.MAX_CODE_POINT {
                return 0, 0
            }
            return point, 4 + cast[usize](digits)
        }
        digit :: cast[u32](hex.digit_value(byte) or_else 16)
        if digit == 16 {
            return 0, 0
        }
        point = point * 16 + digit
    }
    return 0, 0
}

/**
 * Add what an escape stands for to the parser's scratch, as UTF-8.
 *
 * @param parser The parser, whose error is OutOfMemory when there isn't the memory.
 * @param bytes The text the escape's in: the parser's, or its lines.
 * @param at Where its \ is.
 * @return How many bytes the escape takes; 0 when it isn't one, or there wasn't the memory.
 */
add_escape :: fn(parser : ptr[mut Parser], bytes : u8[], at : usize) -> usize {
    point, length :: read_escape(bytes, at)
    if length == 0 {
        return 0
    }
    encoded : u8[4]
    count :: unicode.encode(point, encoded)
    for index in 0..<min(count, 4) {
        if runtime.array_try_add(parser.scratch, encoded[index]) != null {
            fail(parser, .OutOfMemory, 0)
            return 0
        }
    }
    return length
}

/**
 * Read the rest of a multi-line string into the parser's lines, with escaped whitespace gone, each newline a line
 * feed, and other escapes checked but as they were, as indentation is taken off before they're worked out.
 *
 * @param parser The parser, after its opening quotation marks, left after its closing.
 * @param start Where the string starts, its #s included.
 * @param hashes How many #s it has on each side; 0 when it isn't raw, and has escapes.
 * @return Whether it was read.
 */
read_lines :: fn(parser : ptr[mut Parser], start : usize, hashes : usize) -> bool {
    runtime.array_reset(parser.lines)
    runtime.array_reset(parser.line_starts)
    opening :: newline_length(parser.text, parser.at)
    if opening == 0 {
        return fail(parser, if parser.at >= parser.text.count { .UnclosedString } else { .MultilineOpening }, start)
    }
    parser.at += opening
    if runtime.array_try_add(parser.line_starts, parser.at) != null {
        return fail(parser, .OutOfMemory, 0)
    }
    loop {
        at :: parser.at
        if at >= parser.text.count {
            return fail(parser, .UnclosedString, start)
        }
        if closes(parser, 3, hashes) {
            parser.at += 3 + hashes
            return true
        }
        newline :: newline_length(parser.text, at)
        if newline > 0 {
            parser.at += newline
            if runtime.array_try_add(parser.lines, cast[u8]('\n')) != null
                || runtime.array_try_add(parser.line_starts, parser.at) != null {
                return fail(parser, .OutOfMemory, 0)
            }
            continue
        }
        if hashes == 0 && next_is(parser, '\\') {
            if skip_escaped_space(parser) {
                continue
            }
            point, length :: read_escape(parser.text, at)
            if length == 0 {
                return fail(parser, .InvalidEscape, at)
            }
            parser.at += length
        }
        else if !step(parser) {
            return false
        }
        if !add_text(parser, parser.lines, at, parser.at) {
            return false
        }
    }
}

/**
 * Take the last line's whitespace off the start of each of the parser's lines, work out their escapes, and copy out
 * all but the last.
 *
 * @param parser The parser, its lines from read_lines.
 * @param start Where the string starts, for errors with no better place.
 * @param raw Whether a \ is only a \.
 * @param into Where the text goes, a copy of its own.
 * @return Whether the last line is only whitespace, and each other that isn't starts with it.
 */
take_indentation_off :: fn(parser : ptr[mut Parser], start : usize, raw : bool, into : ptr[mut string]) -> bool {
    runtime.array_reset(parser.scratch)
    lines :: parser.lines^
    // Where the last line starts
    last := lines.count
    loop {
        if last == 0 || byte_at(lines, last - 1) == cast[u8]('\n') {
            break
        }
        last -= 1
    }
    if after_spaces(lines, last) < lines.count {
        last_line :: parser.line_starts.count - 1
        return fail(parser, .MultilineClosing, line_start(parser, last_line, start))
    }
    indent :: strings.slice(string_of_bytes(lines), last, lines.count)
    at : usize = 0
    line : usize = 0
    loop {
        if at >= last {
            break
        }
        // One of only whitespace is empty, however it's indented
        content :: after_spaces(lines, at)
        if byte_at(lines, content) == cast[u8]('\n') {
            at = content
        }
        else if strings.equal(strings.slice(string_of_bytes(lines), at, at + indent.count), indent) {
            at += indent.count
        }
        else {
            return fail(parser, .MultilineIndent, line_start(parser, line, start))
        }
        loop {
            byte :: byte_at(lines, at)
            if at >= last || byte == cast[u8]('\n') {
                break
            }
            if byte == cast[u8]('\\') && !raw {
                length :: add_escape(parser, lines, at)
                if length == 0 {
                    // read_lines checked it's an escape, so there wasn't the memory
                    return fail(parser, .OutOfMemory, 0)
                }
                at += length
                continue
            }
            if runtime.array_try_add(parser.scratch, byte) != null {
                return fail(parser, .OutOfMemory, 0)
            }
            at += 1
        }
        at += 1
        line += 1
        // The newline before the last line isn't part of the text
        if at < last && runtime.array_try_add(parser.scratch, cast[u8]('\n')) != null {
            return fail(parser, .OutOfMemory, 0)
        }
    }
    return copy_out(parser, parser.scratch^, into)
}

/**
 * Say where in the text one of a multi-line string's lines starts.
 *
 * @param parser The parser; only read.
 * @param line Which line, from 0, the one after the opening quotation marks.
 * @param otherwise What to give when there's no such line.
 * @return The offset of its first byte.
 */
line_start :: fn(parser : ptr[Parser], line : usize, otherwise : usize) -> usize {
    starts :: parser.line_starts^
    if line >= starts.count {
        return otherwise
    }
    return starts[line]
}
