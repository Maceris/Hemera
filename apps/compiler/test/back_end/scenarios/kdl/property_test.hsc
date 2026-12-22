package kdl_test

import runtime from "base:runtime"
import kdl from "std:encoding/kdl"
import strings from "std:strings"
import testing from "std:testing"
import unicode from "std:unicode"

/** Pieces of KDL, whole and broken, that random text is put together from. */
PIECES :: string.[
    " ", "\n", "\r\n", "\r", "\t", "\u{a0}", "\u{2028}", "\u{c}", ";", "{", "}", "(", ")", "=", "\\", "\\\n", "/", "-",
    "/-",
    "//", "/*", "*/", "\"", "\"\"\"", "\"\"\"\n", "\n\"\"\"", "#", "#\"", "\"#", "#\"\"\"\n", "\n\"\"\"#", "\\n", "\\s",
    "\\u{41}",
    "\\u{", "\\\"", "a", "b", "node", "é", "😀", "k=", "a=1", "true", "#true", "#null", "#inf", "#-inf", "#nan", "nan",
    "0",
    "1", "12_3", "0x", "0xFf", "0o7", "0b1", ".", "e", "E", "+", "_", "1.5e-3", "/- kdl-version 2\n", "\u{feff}",
    "\u{0}"
]

/** Draw one of items, which has at least one. */
draw_item :: fn[T](source : ptr[mut testing.Source], items : T[]) -> T {
    index :: cast[usize](testing.draw_below(source, cast[u64](items.count)))
    runtime.assert(index < items.count, "a draw is below its bound")
    return items[index]
}

/** Tell whether a position is what counting from the text's start says, or zero, when nothing's there. */
position_holds :: fn(text : string, position : kdl.Position) -> bool {
    if position.line == 0 {
        return position == kdl.Position.{}
    }
    bytes :: string_bytes(text)
    line : usize = 1
    start : usize = if strings.starts_with(text, "\u{feff}") { 3 } else { 0 }
    for byte, index in bytes {
        if index >= position.offset {
            break
        }
        lone_return :: byte == cast[u8]('\r') && !strings.starts_with(strings.slice(text, index + 1, text.count), "\n")
        if byte == cast[u8]('\n') || lone_return {
            line += 1
            start = index + 1
        }
    }
    return position.offset <= bytes.count && position.line == line && position.column == position.offset - start + 1
}

/** Tell whether a value's positions hold. */
value_positions_hold :: fn(text : string, value : ptr[kdl.Value]) -> bool {
    return value.position.line > 0
        && position_holds(text, value.position)
        && position_holds(text, value.type_position)
        && (value.type_name is_some) == (value.type_position.line > 0)
}

/** Tell whether the positions of everything in nodes hold. */
positions_hold :: fn(text : string, nodes : kdl.Node[]) -> bool {
    for &node in nodes {
        if node.position.line == 0
            || !position_holds(text, node.position)
            || !position_holds(text, node.type_position) {
            return false
        }
        for &value in node.arguments {
            if !value_positions_hold(text, value) {
                return false
            }
        }
        for &item in node.properties {
            if !position_holds(text, item.position) || !value_positions_hold(text, &item.value) {
                return false
            }
        }
        if !positions_hold(text, node.children) {
            return false
        }
    }
    return true
}

/** Check what should hold of any text at all: it's refused somewhere in it, or it's read and means what it says. */
check_text :: fn(t : ptr[mut testing.T], text : string) -> testing.Outcome {
    match kdl.parse(text) {
        case Error(error) => {
            testing.expect(t, error.position.line > 0, "an error is somewhere")
            testing.expect(t, position_holds(text, error.position), "in the text, and counted right")
            testing.expect_ne(t, error.kind, kdl.ParseErrorKind.OutOfMemory, "there's the memory")
        }
        case Ok(parsed) => {
            document := parsed
            defer kdl.free_document(&document)
            testing.expect(t, positions_hold(text, document.nodes), "everything's where it says")
            first := strings.make_builder()
            defer strings.free_builder(&first)
            testing.require(t, kdl.write_document(&first, &document), "what's read can be written")?
            again := testing.require_ok(t, kdl.parse(strings.builder_string(&first)), "and read back")?
            defer kdl.free_document(&again)
            testing.expect(t, same_nodes(document.nodes, again.nodes), "as the same document")
            second := strings.make_builder()
            defer strings.free_builder(&second)
            testing.require(t, kdl.write_document(&second, &again), "and written again")?
            testing.expect_eq(t, strings.builder_string(&second), strings.builder_string(&first), "the same")
        }
    }
    return .Ok
}

/** Tell whether two types are the same, none and an empty one being different. */
same_type :: fn(a : string?, b : string?) -> bool {
    return (a is_some) == (b is_some) && strings.equal(a or_else "", b or_else "")
}

/** Tell whether two values are the same, whatever their positions and however their numbers are written. */
same_value :: fn(a : ptr[kdl.Value], b : ptr[kdl.Value]) -> bool {
    if a.kind != b.kind || !same_type(a.type_name, b.type_name) || a.boolean != b.boolean {
        return false
    }
    if a.kind == .Number {
        return bit_cast[u64](a.number) == bit_cast[u64](b.number) && kdl.as_u64(a) == kdl.as_u64(b)
    }
    return strings.equal(a.text, b.text)
}

/** Tell whether two lists of nodes are the same, whatever order their properties are in. */
same_nodes :: fn(a : kdl.Node[], b : kdl.Node[]) -> bool {
    if a.count != b.count {
        return false
    }
    for index in 0..<a.count {
        if index >= b.count {
            return false
        }
        left :: &a[index]
        right :: &b[index]
        if !strings.equal(left.name, right.name)
            || !same_type(left.type_name, right.type_name)
            || left.arguments.count != right.arguments.count
            || left.properties.count != right.properties.count {
            return false
        }
        for &value, at in left.arguments {
            other :: kdl.argument(right, at) or_return false
            if !same_value(value, other) {
                return false
            }
        }
        for &item in left.properties {
            other :: kdl.property(right, item.name) or_return false
            if !same_value(&item.value, other) {
                return false
            }
        }
        if !same_nodes(left.children, right.children) {
            return false
        }
    }
    return true
}

reads_any_bytes #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    return check_text(t, string_of_bytes(testing.draw_bytes(source, 400)))
}

reads_any_pieces #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    for piece in 0..<testing.draw_count(source, 40) {
        strings.builder_append(&builder, draw_item(source, PIECES))
    }
    return check_text(t, strings.builder_string(&builder))
}

/** Append text of up to 12 code points, those KDL treats specially more often than the rest. */
draw_text :: fn(source : ptr[mut testing.Source], builder : ptr[mut strings.Builder]) {
    special :: u32.[
        0x22, 0x5c, 0x0a, 0x0d, 0x20, 0x09, 0x23, 0x2f, 0x7b, 0x3d, 0x2d, 0x2e, 0x31, 0x85, 0x2028, 0xfeff, 0x00, 0x7f,
        0x0b, 0x3000
    ]
    for index in 0..<testing.draw_count(source, 12) {
        point := testing.draw_between[u32](source, 0x61, 0x7a)
        choice :: testing.draw_below(source, 4)
        if choice == 1 {
            point = draw_item(source, special)
        }
        else if choice == 2 {
            point = testing.draw_between[u32](source, 0, 0xd7ff)
        }
        encoded : u8[4]
        length :: unicode.encode(point, encoded)
        for byte, at in encoded {
            if at < length {
                strings.builder_append_byte(builder, byte)
            }
        }
    }
}

reads_a_string_however_its_written #test :: fn(
    t : ptr[mut testing.T],
    source : ptr[mut testing.Source]
) -> testing.Outcome {
    wanted := strings.make_builder()
    defer strings.free_builder(&wanted)
    draw_text(source, &wanted)
    text :: strings.builder_string(&wanted)
    written := strings.make_builder()
    defer strings.free_builder(&written)
    // As write_string has it; every code point escaped; and in triple quotes, indented, with the least escaped
    strings.builder_append(&written, "n ")
    testing.require(t, kdl.write_string(&written, text), "it can be written")?
    strings.builder_append(&written, " \"")
    bytes :: string_bytes(text)
    at : usize = 0
    loop {
        point, length :: unicode.decode(bytes, at)
        if length == 0 {
            break
        }
        strings.builder_append_format(&written, "\\u{%{x}}\\  ", point)
        at += length
    }
    strings.builder_append(&written, "\" \"\"\"\n \t")
    at = 0
    loop {
        point, length :: unicode.decode(bytes, at)
        if length == 0 {
            break
        }
        if point == 0x0a {
            strings.builder_append(&written, "\r\n \t")
        }
        else if point > 0x20 && point < 0x7f && point != 0x22 && point != 0x5c {
            strings.builder_append_byte(&written, cast[u8](point))
        }
        else {
            strings.builder_append_format(&written, "\\u{%{06x}}", point)
        }
        at += length
    }
    strings.builder_append(&written, "\n \t\"\"\"")
    document := testing.require_ok(t, kdl.parse(strings.builder_string(&written)), "each way")?
    defer kdl.free_document(&document)
    for &node in document.nodes {
        testing.expect_eq(t, node.arguments.count, 3, "three strings")
        for &value in node.arguments {
            testing.expect_eq(t, kdl.as_string(value) or_else "none", text, "each the same")
        }
    }
    return .Ok
}

reads_whole_numbers_in_every_base #test :: fn(
    t : ptr[mut testing.T],
    source : ptr[mut testing.Source]
) -> testing.Outcome {
    number :: testing.draw[u64](source)
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    strings.builder_append_format(&builder, "n %1 0x%1{x} 0x%1{X} 0o%1{o} 0b%1{b}", number)
    document := testing.require_ok(t, kdl.parse(strings.builder_string(&builder)), "each is a number")?
    defer kdl.free_document(&document)
    decimal := strings.make_builder()
    defer strings.free_builder(&decimal)
    strings.builder_append_format(&decimal, "%", number)
    for &node in document.nodes {
        testing.expect_eq(t, node.arguments.count, 5, "all five")
        for &value in node.arguments {
            testing.expect_eq(t, kdl.as_u64(value), number, "exactly")
            testing.expect_eq(t, kdl.as_f64(value), cast[f64](number), "the nearest f64")
            strings.clear_builder(&builder)
            kdl.write_value(&builder, value)
            testing.expect_eq(t, strings.builder_string(&builder), strings.builder_string(&decimal), "in decimal")
        }
    }
    return .Ok
}

writes_floats_back #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    // A node a program built: its strings are constants, so only its lists are given back
    node := kdl.Node.{name = "n"}
    defer runtime.array_free(&node.arguments)
    number :: testing.draw[f64](source)
    runtime.array_add(&node.arguments, kdl.Value.{kind = .Number, number = number})
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    testing.require(t, kdl.write_node(&builder, &node, 0), "it's written")?
    document := testing.require_ok(t, kdl.parse(strings.builder_string(&builder)), "and read")?
    defer kdl.free_document(&document)
    for &read in document.nodes {
        for &value in read.arguments {
            back :: kdl.as_f64(value) or_else 0.0
            same :: bit_cast[u64](back) == bit_cast[u64](number) || (back != back && number != number)
            testing.expect(t, same, "the same number")
        }
    }
    return .Ok
}
