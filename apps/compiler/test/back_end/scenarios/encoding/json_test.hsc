package encoding_test

import json from "std:encoding/json"
import math from "std:math"
import memory from "std:memory"
import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"

/** Tell whether text parses, freeing what it gives. */
parses :: fn(text : string) -> bool {
    match json.parse(text) {
        case Ok(value) => {
            copy := value
            json.free_value(&copy)
            return true
        }
        case Error(error) => return false
    }
}

/** Give why text doesn't parse, or null when it does. */
error_of :: fn(text : string, options := json.ParseOptions.{}) -> json.ParseError? {
    match json.parse(text, options) {
        case Ok(value) => {
            copy := value
            json.free_value(&copy)
            return null
        }
        case Error(error) => return error
    }
}

/** Parse text and write it back compactly, giving the text written, or "" when either fails; free the result. */
rewritten :: fn(text : string, indent := "") -> string {
    match json.parse(text) {
        case Ok(value) => {
            copy := value
            defer json.free_value(&copy)
            builder := strings.make_builder()
            writer := json.make_writer(&builder, indent)
            json.write_value(&writer, &copy)
            if !json.writer_ok(&writer) {
                strings.free_builder(&builder)
                return ""
            }
            written :: strings.builder_to_string(&builder)
            strings.free_builder(&builder)
            match written {
                case Ok(text) => return text
                case Error(error) => return ""
            }
        }
        case Error(error) => return ""
    }
}

reads_every_kind #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    text :: " {\"name\": \"Ada\", \"age\": 36, \"ratio\": -0.5e1, \"tags\": [\"a\", true, false, null], \"empty\": {}, \"none\": []} "
    document := testing.require_ok(t, json.parse(text), "a document")?
    defer json.free_value(&document)
    testing.expect_eq(t, document.kind, json.Kind.Object, "an object")
    testing.expect_eq(t, json.count_of(&document), 6, "six members")
    name :: testing.require_some(t, json.get(&document, "name"), "name")?
    testing.expect_eq(t, json.as_string(name), "Ada", "its text")
    age :: testing.require_some(t, json.get(&document, "age"), "age")?
    testing.expect_eq(t, json.as_i64(age), 36, "a whole number")
    testing.expect_eq(t, json.as_u64(age), 36, "and unsigned")
    testing.expect_eq(t, json.as_f64(age), 36.0, "and a float")
    ratio :: testing.require_some(t, json.get(&document, "ratio"), "ratio")?
    testing.expect_eq(t, json.as_f64(ratio), -5.0, "with an exponent")
    testing.expect_none(t, json.as_i64(ratio), "written with an exponent, so not an integer")
    tags :: testing.require_some(t, json.get(&document, "tags"), "tags")?
    testing.expect_eq(t, json.count_of(tags), 4, "four elements")
    first :: testing.require_some(t, json.at(tags, 0), "the first")?
    testing.expect_eq(t, json.as_string(first), "a", "a string")
    second :: testing.require_some(t, json.at(tags, 1), "the second")?
    testing.expect_eq(t, json.as_bool(second), true, "true")
    third :: testing.require_some(t, json.at(tags, 2), "the third")?
    testing.expect_eq(t, json.as_bool(third), false, "false")
    fourth :: testing.require_some(t, json.at(tags, 3), "the fourth")?
    testing.expect(t, json.is_null(fourth), "null")
    testing.expect_none(t, json.at(tags, 4), "nothing past the end")
    testing.expect_none(t, json.get(&document, "missing"), "no such member")
    testing.expect_none(t, json.get(tags, "a"), "an array has no members")
    testing.expect_none(t, json.as_string(age), "a number isn't a string")
    empty :: testing.require_some(t, json.get(&document, "empty"), "empty")?
    testing.expect_eq(t, empty.kind, json.Kind.Object, "an empty object")
    none :: testing.require_some(t, json.get(&document, "none"), "none")?
    testing.expect_eq(t, json.count_of(none), 0, "an empty array")
    // Any value may be the whole text
    testing.expect(t, parses("3"), "a number alone")
    testing.expect(t, parses("\"x\""), "a string alone")
    testing.expect(t, parses("null"), "null alone")
    return .Ok
}

unescapes_strings #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    text :: "[\"\\\"\\\\\\/\\b\\f\\n\\r\\t\", \"\\u0041\\u00e9\\u20ac\", \"\\ud83d\\ude00\", \"é€😀\", \"\\u0000\"]"
    document := testing.require_ok(t, json.parse(text), "strings")?
    defer json.free_value(&document)
    simple :: testing.require_some(t, json.at(&document, 0), "the simple escapes")?
    testing.expect_eq(t, json.as_string(simple), "\"\\/\u{8}\u{c}\n\r\t", "each one")
    unicode :: testing.require_some(t, json.at(&document, 1), "\\u escapes")?
    testing.expect_eq(t, json.as_string(unicode), "Aé€", "as UTF-8")
    pair :: testing.require_some(t, json.at(&document, 2), "a surrogate pair")?
    testing.expect_eq(t, json.as_string(pair), "😀", "one code point")
    raw :: testing.require_some(t, json.at(&document, 3), "UTF-8 as it is")?
    testing.expect_eq(t, json.as_string(raw), "é€😀", "kept")
    zero :: testing.require_some(t, json.at(&document, 4), "U+0000")?
    testing.expect_eq(t, (json.as_string(zero) or_else "").count, 1, "one byte, zero")
    return .Ok
}

keeps_numbers_exact #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    text :: "[9223372036854775807, -9223372036854775808, 18446744073709551615, 18446744073709551616, 0.1, 1e400, -0, 1.0]"
    document := testing.require_ok(t, json.parse(text), "numbers")?
    defer json.free_value(&document)
    largest :: testing.require_some(t, json.at(&document, 0), "the largest i64")?
    testing.expect_eq(t, json.as_i64(largest), 9223372036854775807, "exactly")
    least :: testing.require_some(t, json.at(&document, 1), "the least i64")?
    testing.expect_eq(t, json.as_i64(least), -9223372036854775807 - 1, "exactly")
    testing.expect_none(t, json.as_u64(least), "not unsigned")
    unsigned :: testing.require_some(t, json.at(&document, 2), "the largest u64")?
    testing.expect_eq(t, json.as_u64(unsigned), 18446744073709551615, "exactly")
    testing.expect_none(t, json.as_i64(unsigned), "too large for an i64")
    past :: testing.require_some(t, json.at(&document, 3), "past the largest u64")?
    testing.expect_none(t, json.as_u64(past), "too large for a u64")
    testing.expect_eq(t, json.as_f64(past), 18446744073709551616.0, "but a float")
    tenth :: testing.require_some(t, json.at(&document, 4), "0.1")?
    testing.expect_eq(t, json.as_f64(tenth), 0.1, "correctly rounded")
    huge :: testing.require_some(t, json.at(&document, 5), "1e400")?
    testing.expect(t, math.is_infinite(json.as_f64(huge) or_else 0.0), "past the largest f64")
    testing.expect_eq(t, huge.text, "1e400", "its text kept")
    whole :: testing.require_some(t, json.at(&document, 7), "1.0")?
    testing.expect_none(t, json.as_i64(whole), "written with a fraction")
    // Written back, each number is its text, so nothing's lost
    testing.expect_eq(t, rewritten(text), "[9223372036854775807,-9223372036854775808,18446744073709551615,18446744073709551616,0.1,1e400,-0,1.0]", "rewritten")
    return .Ok
}

/** Check text is refused for a reason, at a place. */
expect_refused :: fn(
    t : ptr[mut testing.T],
    text : string,
    kind : json.ParseErrorKind,
    offset : usize,
    location := #caller_location
) {
    match error_of(text) {
        case Some(error) => {
            testing.expect_eq(t, error.kind, kind, "why it's refused", location = location)
            testing.expect_eq(t, error.offset, offset, "where", location = location)
        }
        case None => testing.expect(t, false, "it's refused", location = location)
    }
}

refuses_what_isnt_json #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    expect_refused(t, "", .UnexpectedEnd, 0)
    expect_refused(t, "  ", .UnexpectedEnd, 2)
    expect_refused(t, "[1, 2", .UnexpectedEnd, 5)
    expect_refused(t, "\"open", .UnexpectedEnd, 5)
    expect_refused(t, "[1 2]", .UnexpectedCharacter, 3)
    expect_refused(t, "[1,]", .UnexpectedCharacter, 3)
    expect_refused(t, "{\"a\" 1}", .UnexpectedCharacter, 5)
    expect_refused(t, "{a: 1}", .UnexpectedCharacter, 1)
    expect_refused(t, "{\"a\": 1]", .UnexpectedCharacter, 7)
    expect_refused(t, "tru", .UnexpectedCharacter, 0)
    expect_refused(t, "True", .UnexpectedCharacter, 0)
    expect_refused(t, "'a'", .UnexpectedCharacter, 0)
    expect_refused(t, "+1", .UnexpectedCharacter, 0)
    expect_refused(t, "NaN", .UnexpectedCharacter, 0)
    expect_refused(t, "01", .InvalidNumber, 0)
    expect_refused(t, "-", .InvalidNumber, 0)
    expect_refused(t, "1.", .InvalidNumber, 0)
    expect_refused(t, ".5", .UnexpectedCharacter, 0)
    expect_refused(t, "1e", .InvalidNumber, 0)
    expect_refused(t, "[-01]", .InvalidNumber, 1)
    expect_refused(t, "\"\\x\"", .InvalidEscape, 1)
    expect_refused(t, "\"\\u12\"", .InvalidEscape, 1)
    expect_refused(t, "\"\\ud800\"", .InvalidEscape, 1)
    expect_refused(t, "\"\\udc00\"", .InvalidEscape, 1)
    expect_refused(t, "\"\\ud800\\u0041\"", .InvalidEscape, 1)
    expect_refused(t, "\"a\tb\"", .ControlCharacter, 2)
    lone :: u8.[0x22, 0xff, 0x22]
    expect_refused(t, string_of_bytes(lone[0..<3]), .InvalidUtf8, 1)
    overlong :: u8.[0x22, 0xc0, 0xaf, 0x22]
    expect_refused(t, string_of_bytes(overlong[0..<4]), .InvalidUtf8, 1)
    // A byte order mark is refused like any other character before the value
    expect_refused(t, "\u{feff}1", .UnexpectedCharacter, 0)
    expect_refused(t, "1 2", .TrailingText, 2)
    expect_refused(t, "{} x", .TrailingText, 3)
    expect_refused(t, "{\"a\": 1, \"b\": 2, \"a\": 3}", .DuplicateName, 0)
    expect_refused(t, "[{\"\": 1, \"\": 2}]", .DuplicateName, 1)
    allowed :: error_of("{\"a\": 1, \"a\": 2}", json.ParseOptions.{allow_duplicate_names = true})
    testing.expect_none(t, allowed, "duplicates, when they're allowed")
    // Where an error is, as a line and column
    error :: testing.require_some(t, error_of("{\n  \"a\": [1,\n   x]}"), "an error on line 3")?
    testing.expect_eq(t, error.line, 3, "its line")
    testing.expect_eq(t, error.column, 4, "its column")
    return .Ok
}

refuses_nesting_too_deep #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    for i in 0..<200 {
        strings.builder_append(&builder, "[")
    }
    for i in 0..<200 {
        strings.builder_append(&builder, "]")
    }
    text :: strings.builder_string(&builder)
    error :: testing.require_some(t, error_of(text), "200 levels, past the default 128")?
    testing.expect_eq(t, error.kind, json.ParseErrorKind.TooDeep, "too deep")
    testing.expect_eq(t, error.offset, 128, "at the 129th [")
    testing.expect_none(t, error_of(text, json.ParseOptions.{max_depth = 200}), "allowed 200, it's read")
    return .Ok
}

writes_compact_and_indented #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    writer := json.make_writer(&builder)
    json.begin_object(&writer)
    json.write_name(&writer, "name")
    json.write_string(&writer, "A \"quote\"\n\u{1}é")
    json.write_name(&writer, "list")
    json.begin_array(&writer)
    json.write_integer(&writer, -3)
    json.write_unsigned(&writer, 18446744073709551615)
    json.write_float(&writer, 0.1)
    json.write_float(&writer, 1e21)
    json.write_bool(&writer, true)
    json.write_null(&writer)
    json.begin_object(&writer)
    json.end_object(&writer)
    json.begin_array(&writer)
    json.end_array(&writer)
    json.end_array(&writer)
    json.end_object(&writer)
    testing.expect(t, json.writer_ok(&writer), "one whole value")
    compact :: "{\"name\":\"A \\\"quote\\\"\\n\\u0001é\",\"list\":[-3,18446744073709551615,0.1,1e+21,true,null,{},[]]}"
    testing.expect_eq(t, strings.builder_string(&builder), compact, "compactly")
    // Read back and indented
    indented :: rewritten(compact, "  ")
    defer runtime.free_array(string_bytes(indented))
    wanted :: "{\n  \"name\": \"A \\\"quote\\\"\\n\\u0001é\",\n  \"list\": [\n    -3,\n    18446744073709551615,\n    0.1,\n    1e+21,\n    true,\n    null,\n    {},\n    []\n  ]\n}"
    testing.expect_eq(t, indented, wanted, "indented two spaces")
    again :: rewritten(indented)
    defer runtime.free_array(string_bytes(again))
    testing.expect_eq(t, again, compact, "and back")
    return .Ok
}

refuses_misuse #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    // Each a writer used wrongly, from fresh
    for case_index in 0..<9 {
        strings.clear_builder(&builder)
        writer := json.make_writer(&builder)
        if case_index == 0 {
            // Nothing written
        }
        else if case_index == 1 {
            json.begin_object(&writer)
            json.write_integer(&writer, 1)
        }
        else if case_index == 2 {
            json.begin_array(&writer)
            json.write_name(&writer, "a")
        }
        else if case_index == 3 {
            json.begin_array(&writer)
            json.end_object(&writer)
        }
        else if case_index == 4 {
            json.write_null(&writer)
            json.write_null(&writer)
        }
        else if case_index == 5 {
            json.write_float(&writer, math.nan_64())
        }
        else if case_index == 6 {
            invalid :: u8.[0xff]
            json.write_string(&writer, string_of_bytes(invalid[0..<1]))
        }
        else if case_index == 7 {
            json.begin_object(&writer)
            json.write_name(&writer, "a")
            json.end_object(&writer)
        }
        else {
            json.end_array(&writer)
        }
        testing.expect(t, !json.writer_ok(&writer), "not one value")
    }
    return .Ok
}

parses_without_memory #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    text :: "{\"a\": [1, \"two\", {\"three\": 3.0, \"four\": [true, null]}], \"b\": \"\\u00e9\", \"c\": {}, \"d\": [], \"e\": -1}"
    // Fail each allocation in turn, until parsing needs no more than it's given
    fail_at : u64 = 1
    loop {
        failing :: testing.require_some(t, memory.make_failing(fail_at), "a failing allocator")?
        defer memory.free_failing(failing)
        result : Result[json.Value, json.ParseError] = .Error(json.ParseError.{})
        push_context refused (allocator = memory.failing_allocator(failing)) {
            result = json.parse(text)
            match result {
                case Ok(value) => {
                    copy := value
                    json.free_value(&copy)
                }
                case Error(error) => {}
            }
        }
        testing.expect_eq(t, failing.live, 0, "everything given back")
        if !failing.failed {
            testing.expect_ok(t, result, "parsed with all the memory it asked for")
            break
        }
        match result {
            case Ok(value) => testing.expect(t, false, "an allocation failed, so it isn't parsed")
            case Error(error) => testing.expect_eq(t, error.kind, json.ParseErrorKind.OutOfMemory, "out of memory")
        }
        fail_at += 1
    }
    testing.expect_ge(t, fail_at, 10, "it allocated many times")
    return .Ok
}
