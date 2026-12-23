package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import math from "std:math"
import strings from "std:strings"
import ui_retained from "vendor:ui_retained"

/*
 * Expressions, like "player.gold >= tool.price && !tool.owned": read from text into Exprs with their names and types
 * checked, so working one out can't fail, only be null. They read the program's data and change nothing.
 *
 *     a ? b : c     a ?? b     a || b     a && b     a == b  a != b     a < b  a <= b  a > b  a >= b
 *     a + b  a - b     a * b  a / b  a % b     !a  -a     a.field  a.count  a[i]     1  2.5  'text'  true  null  (a)
 *     to_int(a), the whole number a text is, like '-12'; null for one that isn't
 *     key_of('game.roll'), the keys of an input of vendor:ui_retained/bindings, by its id, as text; '' for none
 *
 * Null: whatever's got from null is null, and so is arithmetic on it; as a condition it's false; it's equal only to
 * null, and is neither less nor more than anything.
 */

/** What an Expr does. */
Op :: enum #backed_by(u8) {
    /** Its value. */
    Constant,
    /** A field of the program's data. */
    Root,
    /** What a "for" named, in Frame.slots. */
    Slot,
    /** The event's node's text. */
    EventText,
    /** What the node that was dropped on it says of itself. */
    EventValue,
    /** Whether the event's node is checked. */
    EventChecked,
    /** A field of a. */
    Field,
    /** How many elements, or bytes, a has. */
    Count,
    /** The keys of the input whose id a is. */
    KeyOf,
    /** The whole number a's text is. */
    ToInt,
    /** Element b of a. */
    Index,
    Not,
    Negate,
    Or,
    And,
    /** a, or b if that's null. */
    Default,
    Equal,
    NotEqual,
    Less,
    LessEqual,
    More,
    MoreEqual,
    Add,
    Subtract,
    Multiply,
    Divide,
    Remainder,
    /** b if a is true, else c. */
    Select,
}

/** A step of an expression; what it's of are other Exprs, by their indexes in Code.exprs. */
Expr :: struct {
    op : Op,
    a  : u32,
    b  : u32,
    c  : u32,
    /** What it gives. */
    type : Type,
    /** A Constant's; its text is Code's. */
    value : Value,
    /** A Root's or Field's type, as declared. */
    field : ptr[compiler.TypeInfo]?,
    /** Its offset in bytes; a Slot's index. */
    offset : usize,
}

/** No Expr: an index past every one's. */
NO_EXPR : u32 : 0xffff_ffff
/** The most Exprs one expression may have, which also bounds how deep it is. */
MAX_EXPRS :: 512
/** The deepest parentheses, brackets and operators before their operand may nest. */
MAX_NESTING :: 64
/** How many names "for"s may have at once, two each. */
MAX_SLOTS :: 16

/** What expressions are worked out from, besides themselves. */
Frame :: struct {
    /** The program's data. */
    model : rawptr,
    /** Says which keys inputs have; null for a frame that's of no UI. */
    ui : ptr[mut ui_retained.Ui]?,
    /** What the "for"s around the expression named. */
    slots : Value[MAX_SLOTS],
    /** For an event's parameters: the text of the node it happened to. */
    event_text : string,
    /** Whether that's checked. */
    event_checked : bool,
    /** For a drop, what the node dropped on it says of itself. */
    event_value : string,
}

/** A name a "for" gave. */
Local :: struct {
    name : string,
    type : Type,
    /** Which of Frame.slots it is. */
    slot : usize,
}

/** Reads an expression from text. */
Parser :: struct #scoped {
    compiler : ptr[mut Compiler],
    bytes : u8[],
    /** Where it's got to. */
    at : usize,
    /** How deep it is. */
    depth : usize,
    /** How many Exprs it had when this one was started. */
    start : usize,
    /** Whether an issue's been reported: nothing after it counts. */
    failed : bool,
}

/** Report what's wrong with an expression, the first time. Gives NO_EXPR, for the caller to give too. */
fault :: fn(parser : ptr[mut Parser], format : string, values : any...) -> u32 {
    if !parser.failed {
        parser.failed = true
        report(parser.compiler, format, values)
    }
    return NO_EXPR
}

/** Skip spaces. */
skip_spaces :: fn(parser : ptr[mut Parser]) {
    loop {
        if parser.at >= parser.bytes.count {
            break
        }
        byte :: parser.bytes[parser.at]
        if byte != ' ' && byte != '\t' && byte != '\n' && byte != '\r' {
            break
        }
        parser.at += 1
    }
}

/** The byte a number of bytes on; 0 past the end. */
peek_byte :: fn(parser : ptr[Parser], ahead : usize = 0) -> u8 {
    at :: parser.at + ahead
    if at >= ahead && at < parser.bytes.count {
        return parser.bytes[at]
    }
    return 0
}

/** Take a symbol, after any spaces, if it's next. */
take :: fn(parser : ptr[mut Parser], symbol : string) -> bool {
    skip_spaces(parser)
    for byte, i in string_bytes(symbol) {
        if peek_byte(parser, i) != byte {
            return false
        }
    }
    parser.at += symbol.count
    return true
}

/** Whether a byte can start a name. */
starts_name :: fn(byte : u8) -> bool {
    return is_letter(byte) || byte == '_' || byte >= 0x80
}

/** Take a name, after any spaces: a letter or "_", then those and digits; empty if there's none. */
take_name :: fn(parser : ptr[mut Parser]) -> string {
    skip_spaces(parser)
    start :: parser.at
    if !starts_name(peek_byte(parser)) {
        return ""
    }
    loop {
        byte :: peek_byte(parser)
        if !starts_name(byte) && !is_digit(byte) {
            break
        }
        parser.at += 1
    }
    return text_between(parser, start, parser.at)
}

/** Whether a byte is a digit. */
is_digit :: fn(byte : u8) -> bool {
    return byte >= '0' && byte <= '9'
}

/** A part of the text. */
text_between :: fn(parser : ptr[Parser], start : usize, end : usize) -> string {
    if start <= end && end <= parser.bytes.count {
        return string_of_bytes(parser.bytes[start..<end])
    }
    return ""
}

/** Add an Expr. */
add_expr :: fn(parser : ptr[mut Parser], expr #escaping : Expr) -> u32 {
    exprs :: &parser.compiler.code.exprs
    if exprs.count - min(parser.start, exprs.count) >= MAX_EXPRS {
        return fault(parser, "the expression is too long")
    }
    runtime.array_add(exprs, expr)
    return cast[u32](exprs.count - 1)
}

/** What an Expr gives. */
type_at :: fn(parser : ptr[Parser], index : u32) -> Type {
    return type_of_expr(parser.compiler.code, index)
}

/** What an Expr gives; null's type for a bad index. */
type_of_expr :: fn(code : ptr[Code], index : u32) -> Type {
    at :: cast[usize](index)
    return if at < code.exprs.count { code.exprs[at].type } else { Type.{} }
}

/** A kind, for messages. */
kind_text :: fn(kind : ValueKind) -> string {
    match kind {
        case .Null => return "null"
        case .Bool => return "true or false"
        case .Int => return "a whole number"
        case .Float => return "a number"
        case .Text => return "text"
        case .List => return "a list"
        case .Struct => return "a struct"
    }
}

/**
 * Read a whole expression, at the parser's place.
 *
 * @return Its last Expr's index; NO_EXPR if it's wrong, which has been reported.
 */
parse_expression :: fn(parser : ptr[mut Parser]) -> u32 {
    if parser.depth >= MAX_NESTING {
        return fault(parser, "the expression is nested too deeply")
    }
    parser.depth += 1
    defer parser.depth -= 1
    condition :: parse_binary(parser, 0)
    skip_spaces(parser)
    if parser.failed || peek_byte(parser) != '?' {
        return condition
    }
    parser.at += 1
    want(parser, condition, .Bool, "before ?")
    yes :: parse_expression(parser)
    if !parser.failed && !take(parser, ":") {
        return fault(parser, "there's no : after the ?'s first value")
    }
    no :: parse_expression(parser)
    if parser.failed {
        return NO_EXPR
    }
    type := common_type(parser, yes, no)
    return add_expr(parser, Expr.{op = .Select, a = condition, b = yes, c = no, type = type})
}

/** Report an operand that isn't of a kind, or null. */
want :: fn(parser : ptr[mut Parser], index : u32, kind : ValueKind, place : string) {
    found :: type_at(parser, index).kind
    if parser.failed || found == kind || found == .Null || (kind == .Float && found == .Int) {
        return void
    }
    _ = fault(parser, "% should be %, not %", place, kind_text(kind), kind_text(found))
}

/** The type of what's one of two values; reported if they're too different. */
common_type :: fn(parser : ptr[mut Parser], a : u32, b : u32) -> Type {
    first :: type_at(parser, a)
    second :: type_at(parser, b)
    if first.kind == .Null {
        return second
    }
    if second.kind == .Null {
        return first
    }
    if (first.kind == .Int && second.kind == .Float) || (first.kind == .Float && second.kind == .Int) {
        return Type.{kind = .Float}
    }
    if first.kind != second.kind {
        _ = fault(parser, "it's either % or %", kind_text(first.kind), kind_text(second.kind))
        return Type.{}
    }
    if first.info == second.info && first.dimension == second.dimension {
        return first
    }
    if first.kind == .Text {
        return Type.{kind = .Text}
    }
    _ = fault(parser, "it's either of two different types")
    return Type.{}
}

/** A binary operator, and how tightly it binds: 1 the least. */
Operator :: struct {
    symbol : string,
    op : Op,
    strength : u32,
}

/** The operators, those another starts with after it. */
OPERATORS :: Operator.[
    Operator.{symbol = "??", op = .Default, strength = 1},
    Operator.{symbol = "||", op = .Or, strength = 2},
    Operator.{symbol = "&&", op = .And, strength = 3},
    Operator.{symbol = "==", op = .Equal, strength = 4},
    Operator.{symbol = "!=", op = .NotEqual, strength = 4},
    Operator.{symbol = "<=", op = .LessEqual, strength = 5},
    Operator.{symbol = ">=", op = .MoreEqual, strength = 5},
    Operator.{symbol = "<", op = .Less, strength = 5},
    Operator.{symbol = ">", op = .More, strength = 5},
    Operator.{symbol = "+", op = .Add, strength = 6},
    Operator.{symbol = "-", op = .Subtract, strength = 6},
    Operator.{symbol = "*", op = .Multiply, strength = 7},
    Operator.{symbol = "/", op = .Divide, strength = 7},
    Operator.{symbol = "%", op = .Remainder, strength = 7}
]

/** The operator that's next, if it binds tighter than weakest; taken. */
take_operator :: fn(parser : ptr[mut Parser], weakest : u32) -> Operator? {
    skip_spaces(parser)
    for operator in OPERATORS {
        before :: parser.at
        if take(parser, operator.symbol) {
            if operator.strength > weakest {
                return operator
            }
            parser.at = before
            return null
        }
    }
    return null
}

/** Read an operand and the operators after it that bind tighter than weakest, leftmost first. */
parse_binary :: fn(parser : ptr[mut Parser], weakest : u32) -> u32 {
    left := parse_operand(parser)
    loop {
        if parser.failed {
            return NO_EXPR
        }
        operator :: take_operator(parser, weakest) or_break
        right :: parse_binary(parser, operator.strength)
        if parser.failed {
            return NO_EXPR
        }
        left = combine(parser, operator, left, right)
    }
    return left
}

/** Check a binary operator's operands, and add it. */
combine :: fn(parser : ptr[mut Parser], operator : Operator, a : u32, b : u32) -> u32 {
    place :: operator.symbol
    first :: type_at(parser, a)
    second :: type_at(parser, b)
    type := Type.{kind = .Bool}
    match operator.op {
        case .Default => type = common_type(parser, a, b)
        case .Or, .And => {
            want(parser, a, .Bool, place)
            want(parser, b, .Bool, place)
        }
        case .Equal, .NotEqual => {
            if first.kind != .Null && second.kind != .Null {
                numbers :: (first.kind == .Int || first.kind == .Float)
                    && (second.kind == .Int || second.kind == .Float)
                if first.kind != second.kind && !numbers {
                    return fault(parser, "% can't be equal to %", kind_text(first.kind), kind_text(second.kind))
                }
                if first.kind == .List || first.kind == .Struct {
                    return fault(parser, "% can only be compared with null", kind_text(first.kind))
                }
                check_member(parser, first, b)
                check_member(parser, second, a)
            }
        }
        case .Less, .LessEqual, .More, .MoreEqual => {
            want(parser, a, .Float, place)
            want(parser, b, .Float, place)
        }
        case _ => {
            want(parser, a, .Float, place)
            want(parser, b, .Float, place)
            type = Type.{kind = if first.kind == .Float || second.kind == .Float { .Float } else { .Int }}
            if operator.op == .Remainder && type.kind == .Float {
                return fault(parser, "% should be whole numbers", place)
            }
        }
    }
    if parser.failed {
        return NO_EXPR
    }
    return add_expr(parser, Expr.{op = operator.op, a = a, b = b, type = type})
}

/** Report literal text compared with an enum that has no member of the name. */
check_member :: fn(parser : ptr[mut Parser], type : Type, other : u32) {
    info :: type.info or_return void
    at :: cast[usize](other)
    exprs :: &parser.compiler.code.exprs
    if type.kind != .Text || at >= exprs.count || exprs[at].op != .Constant || exprs[at].value.kind != .Text {
        return void
    }
    if !has_member(info, exprs[at].value.text) {
        _ = fault(parser, "% has no member %", cast[ptr[compiler.TypeInfoEnum]](info).name, exprs[at].value.text)
    }
}

/** Read an operand: what's before it, itself, and what's after it. */
parse_operand :: fn(parser : ptr[mut Parser]) -> u32 {
    if parser.depth >= MAX_NESTING {
        return fault(parser, "the expression is nested too deeply")
    }
    parser.depth += 1
    defer parser.depth -= 1
    if take(parser, "!") {
        operand :: parse_operand(parser)
        want(parser, operand, .Bool, "after !")
        return if parser.failed {
            NO_EXPR
        }
        else {
            add_expr(parser, Expr.{op = .Not, a = operand, type = .{kind = .Bool}})
        }
    }
    if take(parser, "-") {
        operand :: parse_operand(parser)
        want(parser, operand, .Float, "after -")
        if parser.failed {
            return NO_EXPR
        }
        return add_expr(parser, Expr.{op = .Negate, a = operand, type = type_at(parser, operand)})
    }
    value := parse_primary(parser)
    loop {
        if parser.failed {
            return NO_EXPR
        }
        if take(parser, ".") {
            value = parse_field(parser, value)
        }
        else if take(parser, "[") {
            index :: parse_expression(parser)
            want(parser, index, .Int, "an index")
            if !parser.failed && !take(parser, "]") {
                return fault(parser, "there's no ] after the index")
            }
            if parser.failed {
                return NO_EXPR
            }
            list :: type_at(parser, value)
            if list.kind != .List {
                return fault(parser, "% has no elements", kind_text(list.kind))
            }
            element :: element_type(list) or_return fault(parser, "elements of this list's type can't be read")
            value = add_expr(parser, Expr.{op = .Index, a = value, b = index, type = element})
        }
        else {
            break
        }
    }
    return value
}

/** Read what's after a "." and get it from a value. */
parse_field :: fn(parser : ptr[mut Parser], of : u32) -> u32 {
    name :: take_name(parser)
    if name.count == 0 {
        return fault(parser, "there's no name after the .")
    }
    type :: type_at(parser, of)
    if type.kind == .Struct {
        return add_field(parser, .Field, of, type.info or_return NO_EXPR, name)
    }
    if (type.kind == .List || type.kind == .Text) && strings.equal(name, "count") {
        return add_expr(parser, Expr.{op = .Count, a = of, type = .{kind = .Int}})
    }
    return fault(parser, "% has no %", kind_text(type.kind), name)
}

/** Add a field of the program's data, or of another value. */
add_field :: fn(parser : ptr[mut Parser], op : Op, of : u32, info : ptr[compiler.TypeInfo], name : string) -> u32 {
    of_name :: cast[ptr[compiler.TypeInfoStruct]](info).name
    match find_field(info, name) {
        case Some(field) => {
            type := type_of_info(field.info)
                or_return fault(parser, "%.% is of a type that can't be read", of_name, name)
            return add_expr(parser, Expr.{op = op, a = of, type = type, field = field.info, offset = field.offset})
        }
        case None => return fault(parser, "% has no field %", of_name, name)
    }
}

/** Read a literal, a name or something in parentheses. */
parse_primary :: fn(parser : ptr[mut Parser]) -> u32 {
    if take(parser, "(") {
        inner :: parse_expression(parser)
        if !parser.failed && !take(parser, ")") {
            return fault(parser, "there's no ) to match a (")
        }
        return inner
    }
    if take(parser, "'") {
        return parse_quoted(parser)
    }
    if is_digit(peek_byte(parser)) {
        return parse_number(parser)
    }
    name :: take_name(parser)
    if name.count == 0 {
        if parser.at >= parser.bytes.count {
            return fault(parser, "it ends where a value should be")
        }
        // The whole character, which starts here
        end := parser.at + 1
        loop {
            if end >= parser.bytes.count || (parser.bytes[end] & 0xC0) != 0x80 {
                break
            }
            end += 1
        }
        return fault(parser, "there's a % where a value should be", text_between(parser, parser.at, end))
    }
    match name {
        case "true", "false" => {
            value :: Value.{kind = .Bool, boolean = name.count == 4}
            return add_expr(parser, Expr.{op = .Constant, value = value, type = .{kind = .Bool}})
        }
        case "null" => return add_expr(parser, Expr.{op = .Constant})
        case _ => {}
    }
    locals :: &parser.compiler.locals
    for &local in locals^ #reverse {
        if strings.equal(local.name, name) {
            return add_expr(parser, Expr.{op = .Slot, type = local.type, offset = local.slot})
        }
    }
    if parser.compiler.in_event && strings.equal(name, "event") {
        _ = take(parser, ".")
        match take_name(parser) {
            case "text" => return add_expr(parser, Expr.{op = .EventText, type = .{kind = .Text}})
            case "checked" => return add_expr(parser, Expr.{op = .EventChecked, type = .{kind = .Bool}})
            case "value" => return add_expr(parser, Expr.{op = .EventValue, type = .{kind = .Text}})
            case _ => return fault(parser, "event has only text, checked and value")
        }
    }
    if strings.equal(name, "key_of") && take(parser, "(") {
        return parse_key_of(parser)
    }
    if strings.equal(name, "to_int") && take(parser, "(") {
        text :: parse_expression(parser)
        want(parser, text, .Text, "what to_int's given")
        if !parser.failed && !take(parser, ")") {
            return fault(parser, "there's no ) after what to_int's given")
        }
        return if parser.failed {
            NO_EXPR
        }
        else {
            add_expr(parser, Expr.{op = .ToInt, a = text, type = .{kind = .Int}})
        }
    }
    model :: parser.compiler.model or_return fault(parser, "there's no %", name)
    return add_field(parser, .Root, NO_EXPR, model, name)
}

/** Read what's in key_of's parentheses: an id's checked if it's literal and the program has its inputs already. */
parse_key_of :: fn(parser : ptr[mut Parser]) -> u32 {
    id :: parse_expression(parser)
    want(parser, id, .Text, "key_of's id")
    if !parser.failed && !take(parser, ")") {
        return fault(parser, "there's no ) after key_of's id")
    }
    if parser.failed {
        return NO_EXPR
    }
    exprs :: &parser.compiler.code.exprs
    at :: cast[usize](id)
    ui :: parser.compiler.markup.ui
    if at < exprs.count && exprs[at].op == .Constant && ui.keys is_some {
        named :: exprs[at].value.text
        if named.count == 0 || ui_retained.keys_of(ui, named) is_none {
            return fault(parser, "there's no input % that has keys", named)
        }
    }
    return add_expr(parser, Expr.{op = .KeyOf, a = id, type = .{kind = .Text}})
}

/** Read text up to its closing "'": \' and \\ in it are ' and \. */
parse_quoted :: fn(parser : ptr[mut Parser]) -> u32 {
    text : u8[..]
    defer runtime.array_free(&text)
    loop {
        if parser.at >= parser.bytes.count {
            return fault(parser, "there's no ' to end the text")
        }
        byte := parser.bytes[parser.at]
        parser.at += 1
        if byte == '\'' {
            break
        }
        if byte == '\\' {
            byte = peek_byte(parser)
            if byte != '\'' && byte != '\\' {
                return fault(parser, "a \\ in text should be followed by ' or \\")
            }
            parser.at += 1
        }
        runtime.array_add(&text, byte)
    }
    kept :: keep(parser.compiler.code, string_of_bytes(text))
    value :: Value.{kind = .Text, text = kept}
    return add_expr(parser, Expr.{op = .Constant, value = value, type = .{kind = .Text}})
}

/** Read digits, and a point and more digits. */
parse_number :: fn(parser : ptr[mut Parser]) -> u32 {
    start :: parser.at
    skip_digits(parser)
    whole := true
    if peek_byte(parser) == '.' && is_digit(peek_byte(parser, 1)) {
        whole = false
        parser.at += 1
        skip_digits(parser)
    }
    text :: text_between(parser, start, parser.at)
    if whole {
        number : i128 = 0
        most :: bit_cast[i128](~cast[u128](0) >> 1)
        for byte in string_bytes(text) {
            digit :: cast[i128](byte - '0')
            if number > (most - digit) / 10 {
                return fault(parser, "% is too large", text)
            }
            number = number * 10 + digit
        }
        return add_expr(parser, Expr.{op = .Constant, value = int_value(number), type = .{kind = .Int}})
    }
    value :: Value.{kind = .Float, single = true, float = math.parse[f64](text) or_else 0}
    return add_expr(parser, Expr.{op = .Constant, value = value, type = .{kind = .Float}})
}

/** Skip digits. */
skip_digits :: fn(parser : ptr[mut Parser]) {
    loop {
        if !is_digit(peek_byte(parser)) {
            break
        }
        parser.at += 1
    }
}

// ---- Working them out

/** The whole number a text is: digits, and a - before them or not; null for anything else, or one too large. */
whole_number :: fn(text : string) -> i128? {
    bytes :: string_bytes(text)
    first :: cast[usize](if bytes.count > 0 && bytes[0] == '-' { 1 } else { 0 })
    if first >= bytes.count {
        return null
    }
    most :: bit_cast[i128](~cast[u128](0) >> 1)
    number : i128 = 0
    for i in first..<bytes.count {
        byte :: bytes[i]
        if !is_digit(byte) {
            return null
        }
        digit :: cast[i128](byte - '0')
        if number > (most - digit) / 10 {
            return null
        }
        number = number * 10 + digit
    }
    return if first > 0 { -number } else { number }
}

/** An expression's value now. A bad index gives null. */
evaluate :: fn(code : ptr[Code], index : u32, frame : ptr[Frame]) -> Value {
    at :: cast[usize](index)
    if at >= code.exprs.count {
        return Value.{}
    }
    expr :: &code.exprs[at]
    match expr.op {
        case .Constant => return expr.value
        case .Root => {
            if frame.model == null {
                return Value.{}
            }
            return read_value(expr.field or_return Value.{}, frame.model + expr.offset)
        }
        case .Slot => return if expr.offset < MAX_SLOTS { frame.slots[expr.offset] } else { Value.{} }
        case .EventText => return Value.{kind = .Text, text = frame.event_text}
        case .EventValue => return Value.{kind = .Text, text = frame.event_value}
        case .EventChecked => return Value.{kind = .Bool, boolean = frame.event_checked}
        case .Select => {
            chosen :: if is_true(evaluate(code, expr.a, frame)) { expr.b } else { expr.c }
            return evaluate(code, chosen, frame)
        }
        case .Or => {
            return bool_value(is_true(evaluate(code, expr.a, frame)) || is_true(evaluate(code, expr.b, frame)))
        }
        case .And => {
            return bool_value(is_true(evaluate(code, expr.a, frame)) && is_true(evaluate(code, expr.b, frame)))
        }
        case _ => {}
    }
    a := evaluate(code, expr.a, frame)
    match expr.op {
        case .Field => {
            if a.kind != .Struct {
                return Value.{}
            }
            return read_value(expr.field or_return Value.{}, a.data + expr.offset)
        }
        case .Count => {
            if a.kind == .Null {
                return Value.{}
            }
            count :: if a.kind == .Text { a.text.count } else { a.count }
            return Value.{kind = .Int, integer = cast[i128](count)}
        }
        case .KeyOf => {
            ui :: frame.ui or_return Value.{kind = .Text}
            if a.kind != .Text || a.text.count == 0 {
                return Value.{}
            }
            return Value.{kind = .Text, text = ui_retained.keys_of(ui, a.text) or_else ""}
        }
        case .ToInt => {
            number :: whole_number(if a.kind == .Text { a.text } else { "" }) or_return Value.{}
            return int_value(number)
        }
        case .Not => return bool_value(!is_true(a))
        case .Negate => {
            if a.kind == .Int {
                a.integer = 0 - a.integer
            }
            a.float = -a.float
            return a
        }
        case .Default => return if a.kind == .Null { evaluate(code, expr.b, frame) } else { a }
        case _ => {}
    }
    b :: evaluate(code, expr.b, frame)
    match expr.op {
        case .Index => {
            if b.kind != .Int || b.integer < 0 || b.integer > 0xffff_ffff {
                return Value.{}
            }
            return element_at(a, cast[usize](b.integer))
        }
        case .Equal => return bool_value(values_equal(a, b))
        case .NotEqual => return bool_value(!values_equal(a, b))
        case .Less => return bool_value(is_less(a, b, false))
        case .LessEqual => return bool_value(is_less(a, b, true))
        case .More => return bool_value(is_less(b, a, false))
        case .MoreEqual => return bool_value(is_less(b, a, true))
        case _ => return arithmetic(expr.op, a, b)
    }
}

/** A Bool. */
bool_value :: fn(boolean : bool) -> Value {
    return Value.{kind = .Bool, boolean = boolean}
}

/** Whether a value's true; null isn't. */
is_true :: fn(value : Value) -> bool {
    return value.kind == .Bool && value.boolean
}

/** Whether two values are only as exact as an f32 between them. */
is_single :: fn(a : Value, b : Value) -> bool {
    return (a.single || a.kind == .Int) && (b.single || b.kind == .Int) && (a.single || b.single)
}

/** Whether values are equal: numbers by value, whatever their kinds. */
values_equal :: fn(a : Value, b : Value) -> bool {
    if a.kind == .Null || b.kind == .Null {
        return a.kind == b.kind
    }
    if a.kind == .Text {
        return b.kind == .Text && strings.equal(a.text, b.text)
    }
    if a.kind == .Bool {
        return b.kind == .Bool && a.boolean == b.boolean
    }
    if a.kind == .Int && b.kind == .Int {
        return a.integer == b.integer
    }
    if is_single(a, b) {
        return cast[f32](float_of(a)) == cast[f32](float_of(b))
    }
    return float_of(a) == float_of(b)
}

/** Whether a number's less than another, or equal if or_equal says; false with a null. */
is_less :: fn(a : Value, b : Value, or_equal : bool) -> bool {
    if a.kind == .Null || b.kind == .Null {
        return false
    }
    if or_equal && values_equal(a, b) {
        return true
    }
    if a.kind == .Int && b.kind == .Int {
        return a.integer < b.integer
    }
    if is_single(a, b) {
        return cast[f32](float_of(a)) < cast[f32](float_of(b))
    }
    return float_of(a) < float_of(b)
}

/** Arithmetic. Of whole numbers it's whole: it wraps, division drops the fraction, and dividing by 0 gives null. */
arithmetic :: fn(op : Op, a : Value, b : Value) -> Value {
    if a.kind == .Null || b.kind == .Null {
        return Value.{}
    }
    if a.kind == .Int && b.kind == .Int {
        x :: a.integer
        y :: b.integer
        match op {
            case .Add => return int_value(x + y)
            case .Subtract => return int_value(x - y)
            case .Multiply => return int_value(x * y)
            case _ => {}
        }
        if y == 0 {
            return Value.{}
        }
        if y == -1 {
            // The least i128 can't be divided by -1
            return int_value(if op == .Divide { 0 - x } else { cast[i128](0) })
        }
        return int_value(if op == .Divide { x / y } else { x % y })
    }
    result := Value.{kind = .Float, single = is_single(a, b)}
    x :: float_of(a)
    y :: float_of(b)
    match op {
        case .Add => result.float = x + y
        case .Subtract => result.float = x - y
        case .Multiply => result.float = x * y
        case _ => result.float = x / y
    }
    return result
}

/** An Int. */
int_value :: fn(integer : i128) -> Value {
    return Value.{kind = .Int, integer = integer}
}

/** Whether a byte is an ASCII letter. */
is_letter :: fn(byte : u8) -> bool {
    return (byte >= 'a' && byte <= 'z') || (byte >= 'A' && byte <= 'Z')
}
