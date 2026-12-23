package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import kdl from "std:encoding/kdl"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import ui_retained from "vendor:ui_retained"

/*
 * What markup is compiled to: everything in one Code, checked, naming nothing of the document it's from. And text
 * with values in it, like "Hello, {player.name}".
 */

/** Something wrong in markup. */
Issue :: struct {
    /** Where, as an editor counts: the line from 1, or 0 for nowhere in the text. */
    line : usize,
    /** The column in bytes, from 1. */
    column : usize,
    /** What, for people. */
    message : string,
    /** The name of the imported file it's in, as Markup.import_file gave it; empty for the text loaded. */
    file : string,
}

/** A part of a Text: words, or a value. */
Part :: struct {
    /** The words, when expr is NO_EXPR. */
    literal : string,
    /** The value's expression. */
    expr : u32 = NO_EXPR,
    /** How many decimals a number's shown with; below 0 for as many as it needs. */
    decimals : i32 = -1,
}

/** Text with values in it: a run of Code.parts. */
Text :: struct {
    /** Whether it was given at all. */
    given : bool,
    /** Whether it has any values, so may change. */
    dynamic : bool,
    first : u32,
    count : u32,
}

/** A condition: a constant, or an expression. */
Condition :: struct {
    /** Whether it was given at all. */
    given : bool,
    /** The expression; NO_EXPR for constant. */
    expr : u32 = NO_EXPR,
    constant : bool,
}

/** What an attribute was given, as written. */
Source :: struct {
    /** The Decl it's of. */
    decl : u32,
    /** The attribute; "text" for a value without a name. */
    attribute : string,
    text : string,
}

/** Markup, compiled. */
Code :: struct {
    /** Attributes given text, in the Decls' order. */
    sources : Source[..],
    exprs   : Expr[..],
    parts   : Part[..],
    params  : Param[..],
    decls   : Decl[..],
    /** The first of the surfaces, which are siblings; NO_DECL for none. */
    first : u32 = NO_DECL,
    /** The last of them, or NO_DECL. */
    last : u32 = NO_DECL,
    /** Every text the rest has: freed with it. */
    texts : string[..],
}

/** What's needed while markup's compiled; on the heap, as what's kept is got from it. */
Compiler :: struct {
    markup : ptr[mut Markup],
    code : ptr[mut Code],
    /** The program's data's type. */
    model : ptr[compiler.TypeInfo]?,
    /** The names "for"s have given. */
    locals : Local[..],
    /** Whether event.text and event.checked can be used. */
    in_event : bool,
    /** Where what's being read is. */
    where : kdl.Position,
    /** The file it's in: empty for the text being loaded. The code's. */
    file : string,
    /** The attribute being read; empty for none. */
    attribute : string,
    /** The template being expanded, for messages; null for none. */
    template : ptr[TemplateUse]?,
    /** How many elements have been read, templates' uses too. */
    visited : usize,
    /** The templates, by name. */
    templates : Template[..],
    /** The imported files, freed once the text's compiled: templates are their nodes. */
    imports : ptr[mut Import][..],
}

/** A template that can be used. */
Template :: struct {
    /** Its node, whose first argument is its name. */
    node : ptr[kdl.Node],
    /** The file it's in, as Compiler.file. */
    file : string,
}

/** An imported file; on the heap, as templates point into it. */
Import :: struct {
    /** Its name, as Markup.import_file gave it; the code's. */
    name : string,
    document : kdl.Document,
}

/** The most issues a load keeps. */
MAX_ISSUES :: 100

/** Note something wrong at compiler.where. */
report :: fn(compiler : ptr[mut Compiler], format : string, values : any...) {
    issues :: &compiler.markup.issues
    if issues.count >= MAX_ISSUES {
        return void
    }
    storage : u8[512]
    text := text_buffer.make(storage[..])
    if compiler.attribute.count > 0 {
        text_buffer.append_format(&text, "%: ", compiler.attribute)
    }
    text_buffer.append_format(&text, format, values)
    match compiler.template {
        case Some(use) => {
            text_buffer.append_format(&text, " (in the template %, used at line %", use.name, use.position.line)
            if !strings.equal(use.file, compiler.file) {
                text_buffer.append_format(
                    &text,
                    " of %",
                    if use.file.count > 0 { use.file } else { compiler.markup.name }
                )
            }
            text_buffer.append(&text, ")")
        }
        case None => {}
    }
    add_issue(compiler.markup, compiler.where, text_buffer.as_string(&text), compiler.file)
}

/** Add an issue; its message and file are copied. */
add_issue :: fn(markup : ptr[mut Markup], where : kdl.Position, message : string, file : string = "") {
    runtime.array_add(
        &markup.issues,
        Issue.{
            line = where.line,
            column = where.column,
            message = ui_retained.copy_text(message),
            file = ui_retained.copy_text(file),
        }
    )
}

/** Copy text for as long as the code's kept. */
keep :: fn(code : ptr[mut Code], text : string) -> string {
    if text.count == 0 {
        return ""
    }
    kept :: ui_retained.copy_text(text)
    runtime.array_add(&code.texts, kept)
    return kept
}

/** Free code. */
free_code :: fn(code : ptr[mut Code]) {
    for text in code.texts {
        ui_retained.free_text(text)
    }
    runtime.array_free(&code.texts)
    runtime.array_free(&code.sources)
    runtime.array_free(&code.exprs)
    runtime.array_free(&code.parts)
    runtime.array_free(&code.params)
    runtime.array_free(&code.decls)
    code^ = Code.{}
}

/** Compile an expression that's the whole of a text; NO_EXPR if it's wrong, which is reported. */
compile_expression :: fn(compiler : ptr[mut Compiler], text : string) -> u32 {
    parser := Parser.{compiler = compiler, bytes = string_bytes(text), start = compiler.code.exprs.count}
    result :: parse_expression(&parser)
    skip_spaces(&parser)
    if !parser.failed && parser.at < parser.bytes.count {
        return fault(&parser, "there's more after the value: %", text_between(&parser, parser.at, parser.bytes.count))
    }
    return result
}

/**
 * Compile text with values in braces: {expression}, or {expression:.2} for a number's decimals; {{ and }} are braces.
 */
compile_text :: fn(compiler : ptr[mut Compiler], text : string) -> Text {
    code :: compiler.code
    made := Text.{given = true, first = cast[u32](code.parts.count)}
    parser := Parser.{compiler = compiler, bytes = string_bytes(text), start = code.exprs.count}
    words : u8[..]
    defer runtime.array_free(&words)
    loop {
        byte :: peek_byte(&parser)
        ended :: parser.at >= parser.bytes.count
        doubled :: (byte == '{' || byte == '}') && peek_byte(&parser, 1) == byte
        if !ended && (doubled || (byte != '{' && byte != '}')) {
            runtime.array_add(&words, byte)
            parser.at += if doubled { cast[usize](2) } else { cast[usize](1) }
            continue
        }
        if words.count > 0 {
            runtime.array_add(&code.parts, Part.{literal = keep(code, string_of_bytes(words))})
            runtime.array_reset(&words)
        }
        if ended {
            break
        }
        if byte == '}' {
            _ = fault(&parser, "there's a } with no { before it; }} is a } to show")
            break
        }
        parser.at += 1
        parser.start = code.exprs.count
        part := Part.{expr = parse_expression(&parser)}
        type :: type_at(&parser, part.expr)
        if !parser.failed && take(&parser, ":") {
            part.decimals = parse_decimals(&parser)
            if type.kind != .Int && type.kind != .Float && type.kind != .Null {
                _ = fault(&parser, "only a number has decimals")
            }
        }
        if !parser.failed && (type.kind == .List || type.kind == .Struct) {
            _ = fault(&parser, "% can't be shown as text", kind_text(type.kind))
        }
        if !parser.failed && !take(&parser, "}") {
            _ = fault(&parser, "there's no } to end the value; {{ is a { to show")
        }
        if parser.failed {
            break
        }
        made.dynamic = true
        runtime.array_add(&code.parts, part)
    }
    made.count = cast[u32](code.parts.count) - made.first
    return made
}

/** Read ".2" after a value's colon. */
parse_decimals :: fn(parser : ptr[mut Parser]) -> i32 {
    if take(parser, ".") && is_digit(peek_byte(parser)) && !is_digit(peek_byte(parser, 1)) {
        decimals :: cast[i32](peek_byte(parser) - '0')
        parser.at += 1
        return decimals
    }
    _ = fault(parser, "after a value's : goes a point and one digit, as in {price:.2}")
    return -1
}

/** Write text and its values as they are now into into, in place of what it has. */
render :: fn(code : ptr[Code], text : Text, frame : ptr[Frame], into : ptr[mut u8[..]]) {
    runtime.array_reset(into)
    for i in cast[usize](text.first)..<cast[usize](text.first) + cast[usize](text.count) {
        if i >= code.parts.count {
            break
        }
        part :: &code.parts[i]
        if part.expr == NO_EXPR {
            append_text(into, part.literal)
        }
        else {
            append_value(into, evaluate(code, part.expr, frame), part.decimals)
        }
    }
}

/** Add text's bytes. */
append_text :: fn(into : ptr[mut u8[..]], text : string) {
    for byte in string_bytes(text) {
        runtime.array_add(into, byte)
    }
}

/** Add a value as text: null, a list and a struct are nothing. */
append_value :: fn(into : ptr[mut u8[..]], value : Value, decimals : i32) {
    // Enough for the longest f64 with 9 decimals
    storage : u8[400]
    text := text_buffer.make(storage[..])
    match value.kind {
        case .Text => {
            append_text(into, value.text)
            return void
        }
        case .Bool => text_buffer.append(&text, if value.boolean { "true" } else { "false" })
        case .Int => {
            // Not as a float, which wouldn't have all of a large one's digits
            text_buffer.append_format(&text, "%", value.integer)
            if decimals > 0 {
                text_buffer.append(&text, ".")
                for each in 0..<decimals {
                    text_buffer.append(&text, "0")
                }
            }
        }
        case .Float => {
            if decimals >= 0 {
                text_buffer.append_float(&text, value.float, cast[usize](decimals))
            }
            else if value.single {
                text_buffer.append_format(&text, "%", cast[f32](value.float))
            }
            else {
                text_buffer.append_format(&text, "%", value.float)
            }
        }
        case _ => {}
    }
    append_text(into, text_buffer.as_string(&text))
}
