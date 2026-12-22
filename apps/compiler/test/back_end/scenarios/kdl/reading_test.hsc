package kdl_test

import kdl from "std:encoding/kdl"
import math from "std:math"
import memory from "std:memory"
import strings from "std:strings"
import testing from "std:testing"

/** Give why text doesn't parse, or null when it does. */
error_of :: fn(text : string, options := kdl.ParseOptions.{}) -> kdl.ParseError? {
    match kdl.parse(text, options) {
        case Ok(parsed) => {
            document := parsed
            kdl.free_document(&document)
            return null
        }
        case Error(error) => return error
    }
}

/** Check a position's line and column. */
expect_at :: fn(
    t : ptr[mut testing.T],
    position : kdl.Position,
    line : usize,
    column : usize,
    location := #caller_location
) {
    testing.expect_eq(t, position.line, line, "its line", location = location)
    testing.expect_eq(t, position.column, column, "its column", location = location)
}

/** Text that isn't KDL, why, and where. */
Refused :: struct {
    text   : string,
    kind   : kdl.ParseErrorKind,
    line   : usize,
    column : usize,
}

REFUSED :: Refused.[
    Refused.{text = "a\n}", kind = .ExpectedNode, line = 2, column = 1},
    Refused.{text = "a {\n  ;\n}", kind = .ExpectedNode, line = 2, column = 3},
    Refused.{text = "a b=]", kind = .ExpectedValue, line = 1, column = 5},
    Refused.{text = "a (t)}", kind = .ExpectedValue, line = 1, column = 6},
    Refused.{text = "a (t)(u)1", kind = .ExpectedValue, line = 1, column = 6},
    Refused.{text = "a (1)2", kind = .ExpectedString, line = 1, column = 4},
    Refused.{text = "#true", kind = .ExpectedString, line = 1, column = 1},
    Refused.{text = "a\n  12", kind = .ExpectedString, line = 2, column = 3},
    Refused.{text = "a (t 1", kind = .UnclosedType, line = 1, column = 6},
    Refused.{text = "a \"b\"\"c\"", kind = .MissingSpace, line = 1, column = 6},
    Refused.{text = "a\"b\"", kind = .MissingSpace, line = 1, column = 2},
    Refused.{text = "a { b; } c", kind = .EntryAfterChildren, line = 1, column = 10},
    Refused.{text = "a /-{ b; } /-c", kind = .EntryAfterChildren, line = 1, column = 14},
    Refused.{text = "a {} {}", kind = .SecondChildren, line = 1, column = 6},
    Refused.{text = "a ]", kind = .UnexpectedCharacter, line = 1, column = 3},
    Refused.{text = "a (t)b=1", kind = .UnexpectedCharacter, line = 1, column = 7},
    Refused.{text = "a /-;", kind = .UnexpectedCharacter, line = 1, column = 5},
    Refused.{text = "a /- /-b", kind = .UnexpectedCharacter, line = 1, column = 6},
    Refused.{text = "a b=", kind = .UnexpectedEnd, line = 1, column = 5},
    Refused.{text = "a (t", kind = .UnexpectedEnd, line = 1, column = 5},
    Refused.{text = "/-\n", kind = .UnexpectedEnd, line = 2, column = 1},
    Refused.{text = "a {\n  b {\n", kind = .UnclosedChildren, line = 2, column = 5},
    Refused.{text = "a \"b", kind = .UnclosedString, line = 1, column = 3},
    Refused.{text = "a ##\"b\"#", kind = .UnclosedString, line = 1, column = 3},
    Refused.{text = "a \"\"\"\n  b", kind = .UnclosedString, line = 1, column = 3},
    Refused.{text = "a /* /* */", kind = .UnclosedComment, line = 1, column = 3},
    Refused.{text = "a \\ b\n", kind = .InvalidContinuation, line = 1, column = 5},
    Refused.{text = "a 0x", kind = .InvalidNumber, line = 1, column = 3},
    Refused.{text = "a 1.", kind = .InvalidNumber, line = 1, column = 3},
    Refused.{text = "a .5", kind = .InvalidNumber, line = 1, column = 3},
    Refused.{text = "a -.5", kind = .InvalidNumber, line = 1, column = 3},
    Refused.{text = "a 12px", kind = .InvalidNumber, line = 1, column = 3},
    Refused.{text = "a 1e+_5", kind = .InvalidNumber, line = 1, column = 3},
    Refused.{text = "a b=true", kind = .BareKeyword, line = 1, column = 5},
    Refused.{text = "a -inf", kind = .BareKeyword, line = 1, column = 3},
    Refused.{text = "a #yes", kind = .UnknownKeyword, line = 1, column = 3},
    Refused.{text = "a #+inf", kind = .UnknownKeyword, line = 1, column = 3},
    Refused.{text = "a \"b\nc\"", kind = .NewlineInString, line = 1, column = 5},
    Refused.{text = "a \"\\/\"", kind = .InvalidEscape, line = 1, column = 4},
    Refused.{text = "a \"\\u{D800}\"", kind = .InvalidEscape, line = 1, column = 4},
    Refused.{text = "a \"\\u{110000}\"", kind = .InvalidEscape, line = 1, column = 4},
    Refused.{text = "a \"\\u{}\"", kind = .InvalidEscape, line = 1, column = 4},
    Refused.{text = "a \"\"\"b\"\"\"", kind = .MultilineOpening, line = 1, column = 3},
    Refused.{text = "a \"\"\"\n  b\n  c\"\"\"", kind = .MultilineClosing, line = 3, column = 1},
    Refused.{text = "a \"\"\"\n  b\n c\n\td\n  \"\"\"", kind = .MultilineIndent, line = 3, column = 1},
    Refused.{text = "a \"\"\"\n  b\n  \\q\n  \"\"\"", kind = .InvalidEscape, line = 3, column = 3},
    Refused.{text = "a // \u{1}", kind = .DisallowedCharacter, line = 1, column = 6},
    Refused.{text = "a \u{feff}", kind = .DisallowedCharacter, line = 1, column = 3}
]

refuses_what_isnt_kdl #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for item in REFUSED {
        testing.note(t, "reading %", item.text)
        match error_of(item.text) {
            case Some(error) => {
                testing.expect_eq(t, error.kind, item.kind, "why it's refused")
                expect_at(t, error.position, item.line, item.column)
                testing.expect_gt(t, kdl.describe(error.kind).count, 0, "said in words")
            }
            case None => testing.fail(t, "it's refused")
        }
        testing.end_note(t)
    }
    lone :: u8.[0x61, 0x20, 0xff]
    error :: testing.require_some(t, error_of(string_of_bytes(lone[0..<3])), "a byte that isn't UTF-8")?
    testing.expect_eq(t, error.kind, kdl.ParseErrorKind.InvalidUtf8, "why it's refused")
    testing.expect_eq(t, error.position.offset, 2, "where")
    return .Ok
}

keeps_positions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // After a byte order mark, with CR LF, CR and LF, and a form feed, which ends a node but not a line
    text :: "\u{feff}é \"x\"\r\n(t)b (u)1 k = (v)2 {\r  c \"\"\"\n    z\n    \"\"\" d=1 d=3\n}\u{c}e"
    document := testing.require_ok(t, kdl.parse(text), "a document")?
    defer kdl.free_document(&document)
    first :: testing.require_some(t, kdl.find_node(document.nodes, "é"), "the first node")?
    expect_at(t, first.position, 1, 1)
    testing.expect_eq(t, first.position.offset, 3, "after the byte order mark")
    expect_at(t, (testing.require_some(t, kdl.argument(first, 0), "x")?).position, 1, 4)
    b :: testing.require_some(t, kdl.find_node(document.nodes, "b"), "the second")?
    testing.expect_eq(t, b.type_name or_else "", "t", "its type")
    expect_at(t, b.type_position, 2, 1)
    expect_at(t, b.position, 2, 4)
    one :: testing.require_some(t, kdl.argument(b, 0), "its argument")?
    expect_at(t, one.type_position, 2, 6)
    expect_at(t, one.position, 2, 9)
    testing.require_eq(t, b.properties.count, 1, "a property")?
    for &item in b.properties {
        expect_at(t, item.position, 2, 11)
        expect_at(t, item.value.type_position, 2, 15)
        expect_at(t, item.value.position, 2, 18)
    }
    c :: testing.require_some(t, kdl.find_node(b.children, "c"), "its child")?
    expect_at(t, c.position, 3, 3)
    expect_at(t, (testing.require_some(t, kdl.argument(c, 0), "z")?).position, 3, 5)
    testing.require_eq(t, c.properties.count, 1, "the last d alone")?
    for &item in c.properties {
        expect_at(t, item.position, 5, 13)
        testing.expect_eq(t, kdl.as_i64(&item.value), 3, "the last one's value")
    }
    e :: testing.require_some(t, kdl.find_node(document.nodes, "e"), "the last node")?
    expect_at(t, e.position, 6, 3)
    testing.expect_none(t, kdl.find_node(document.nodes, "c"), "a child isn't among its parent's siblings")
    testing.expect_none(t, kdl.argument(b, 1), "a property isn't an argument")
    return .Ok
}

keeps_the_last_of_each_property #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    document := testing.require_ok(t, kdl.parse("n b=1 a=2 b=3 c=\"x\" a=4 b=5 \"\"=6 \"\"=7"), "a node")?
    defer kdl.free_document(&document)
    node :: testing.require_some(t, kdl.find_node(document.nodes, "n"), "it")?
    names :: string.["c", "a", "b", ""]
    testing.require_eq(t, node.properties.count, 4, "one of each")?
    for &item, index in node.properties {
        if index < 4 {
            testing.expect_eq(t, item.name, names[index], "where the last was")
        }
    }
    testing.expect_eq(t, kdl.as_i64(testing.require_some(t, kdl.property(node, "a"), "a")?), 4, "the last a")
    testing.expect_eq(t, kdl.as_i64(testing.require_some(t, kdl.property(node, "b"), "b")?), 5, "the last b")
    testing.expect_eq(t, kdl.as_i64(testing.require_some(t, kdl.property(node, ""), "no name")?), 7, "the last one")
    testing.expect_none(t, kdl.property(node, "d"), "no such property")
    return .Ok
}

/** Read a number alone as a node's argument, checking what it is as each type; null where it can't be one. */
expect_number :: fn(
    t : ptr[mut testing.T],
    text : string,
    float : f64,
    signed : i64?,
    unsigned : u64?,
    written : string,
    location := #caller_location
) {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    strings.builder_append(&builder, "n ")
    strings.builder_append(&builder, text)
    match kdl.parse(strings.builder_string(&builder)) {
        case Ok(parsed) => {
            document := parsed
            defer kdl.free_document(&document)
            for &node in document.nodes {
                for &value in node.arguments {
                    testing.expect_eq(t, kdl.as_f64(value), float, "as an f64", location = location)
                    testing.expect(t, kdl.as_i64(value) == signed, "as an i64", location = location)
                    testing.expect(t, kdl.as_u64(value) == unsigned, "as a u64", location = location)
                    strings.clear_builder(&builder)
                    kdl.write_value(&builder, value)
                    testing.expect_eq(t, strings.builder_string(&builder), written, "written", location = location)
                }
            }
        }
        case Error(error) => testing.fail(t, "it's a number", location = location)
    }
}

keeps_numbers_exact #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    least : i64 : -9223372036854775807 - 1
    expect_number(
        t,
        "9223372036854775807",
        9223372036854775807.0,
        9223372036854775807,
        9223372036854775807,
        "9223372036854775807"
    )
    expect_number(t, "-9223372036854775808", -9223372036854775808.0, least, null, "-9223372036854775808")
    expect_number(t, "-0x8000_0000_0000_0000", -9223372036854775808.0, least, null, "-9223372036854775808")
    expect_number(t, "-9223372036854775809", -9223372036854775808.0, null, null, "-9223372036854775809")
    expect_number(t, "0xffffffffffffffff", 18446744073709551616.0, null, 18446744073709551615, "18446744073709551615")
    expect_number(t, "0x10000000000000000", 18446744073709551616.0, null, null, "18446744073709551616")
    expect_number(t, "+00_7", 7.0, 7, 7, "7")
    expect_number(t, "-0", -0.0, 0, null, "-0")
    expect_number(t, "0b101", 5.0, 5, 5, "5")
    expect_number(t, "-0o17", -15.0, -15, null, "-15")
    expect_number(t, "1.0", 1.0, null, null, "1.0")
    expect_number(t, "001.50e007", 1.5e7, null, null, "1.50E+7")
    expect_number(t, "1e400", math.infinity_64(), null, null, "1E+400")
    expect_number(t, "#-inf", -math.infinity_64(), null, null, "#-inf")
    // Ties go to even, and a bit past what 64 hold still breaks one
    expect_number(t, "0x20000000000001", 9007199254740992.0, 9007199254740993, 9007199254740993, "9007199254740993")
    expect_number(t, "0x200000000000010000001", 2417851639229258886283264.0, null, null, "2417851639229258617847809")
    return .Ok
}

limits_nesting #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for opening in string.["a{", "/-a{", "a/-{"] {
        builder := strings.make_builder()
        defer strings.free_builder(&builder)
        for level in 0..<129 {
            strings.builder_append(&builder, opening)
        }
        for level in 0..<129 {
            strings.builder_append(&builder, "}")
        }
        text :: strings.builder_string(&builder)
        error :: testing.require_some(t, error_of(text), "129 levels, past the default 128")?
        testing.expect_eq(t, error.kind, kdl.ParseErrorKind.TooDeep, "too deep")
        testing.expect_eq(t, error.position.offset, 129 * opening.count - 1, "at the 129th {")
        testing.expect_none(t, error_of(text, kdl.ParseOptions.{max_depth = 129}), "allowed 129, it's read")
    }
    // Comments nest without taking stack
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    for level in 0..<200000 {
        strings.builder_append(&builder, "/*")
    }
    error :: testing.require_some(t, error_of(strings.builder_string(&builder)), "200000 comments open")?
    testing.expect_eq(t, error.kind, kdl.ParseErrorKind.UnclosedComment, "none closed")
    testing.expect_eq(t, error.position.offset, 0, "the outermost")
    return .Ok
}

reads_the_version #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    texts :: string.[
        "/- kdl-version 2\na",
        "\u{feff}/-kdl-version  1 \r\na",
        "/- kdl-version 3\na",
        "/- kdl-version 2 b\na",
        "a"
    ]
    versions :: u8.[2, 1, 0, 0, 0]
    for text, index in texts {
        document := testing.require_ok(t, kdl.parse(text), "it's read whichever it is")?
        defer kdl.free_document(&document)
        testing.expect_eq(t, document.version or_else 0, versions[index], "the version")
        testing.expect_eq(t, document.nodes.count, 1, "the marker makes no node")
    }
    return .Ok
}

parses_without_memory #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text :: "(t)a (u)1 \"two\" k=(v)#inf k=3 {\n  b \"\"\"\n    x\\n\n    \"\"\" #\"r\"#\n  /- c d=1 { e; }\n}\nf /-g=1 /-\"h\""
    // Fail each allocation in turn, until parsing and writing need no more than they're given
    fail_at : u64 = 1
    loop {
        failing :: testing.require_some(t, memory.make_failing(fail_at), "a failing allocator")?
        defer memory.free_failing(failing)
        error : kdl.ParseError? = null
        push_context refused (allocator = memory.failing_allocator(failing)) {
            builder := strings.make_builder()
            error = canonical(text, &builder)
            strings.free_builder(&builder)
        }
        testing.expect_eq(t, failing.live, 0, "everything given back")
        if !failing.failed {
            testing.expect_none(t, error, "read and written with all the memory it asked for")
            break
        }
        match error {
            case Some(why) => testing.expect_eq(t, why.kind, kdl.ParseErrorKind.OutOfMemory, "out of memory")
            case None => testing.fail(t, "an allocation failed, so it isn't read or isn't written")
        }
        fail_at += 1
    }
    testing.expect_ge(t, fail_at, 20, "it allocated many times")
    return .Ok
}

/** What the compiler makes of menu.kdl, in parts a constant can hold. */
MenuFacts :: struct {
    version         : u8,
    width           : i64,
    buttons         : usize,
    icon            : u64,
    icon_line       : usize,
    key_type_is_key : bool,
}

read_menu :: fn() -> MenuFacts {
    facts : MenuFacts
    document := kdl.parse(string_of_bytes(MENU)) or_else kdl.Document.{}
    defer kdl.free_document(&document)
    facts.version = document.version or_else 0
    menu :: kdl.find_node(document.nodes, "menu") or_return facts
    facts.width = kdl.as_i64(kdl.property(menu, "width") or_return facts) or_else 0
    facts.buttons = menu.children.count
    for &button in menu.children {
        icon :: kdl.find_node(button.children, "icon") or_continue
        facts.icon = kdl.as_u64(kdl.argument(icon, 0) or_return facts) or_else 0
        facts.icon_line = icon.position.line
        key :: kdl.property(button, "key") or_return facts
        facts.key_type_is_key = strings.equal(key.type_name or_else "", "key")
    }
    return facts
}

MENU :: #file_data("menu.kdl")
MENU_FACTS : MenuFacts : #run read_menu()

reads_markup_at_compile_time #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, MENU_FACTS.version, 2, "its version marker")
    testing.expect_eq(t, MENU_FACTS.width, 640, "a property")
    testing.expect_eq(t, MENU_FACTS.buttons, 2, "without the one commented out")
    testing.expect_eq(t, MENU_FACTS.icon, 0xe8bb, "a hexadecimal argument, two levels in")
    testing.expect_eq(t, MENU_FACTS.icon_line, 6, "where it is")
    testing.expect(t, MENU_FACTS.key_type_is_key, "a property's type")
    return .Ok
}
