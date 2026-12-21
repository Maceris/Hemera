package lua

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of lparser.hsc: chunks compiled end to end through parse_chunk (the lexer, the parser and the code generator
 * together, as lua_load runs them), with upstream's behavior as the expectation. Every error message is the one the
 * reference build's lua.exe gives for the same text loaded as "=test"; every listing is what its luac -l -l gives.
 * Each parse is on a state over a counting allocator, which closing checks was given back every block, error or not,
 * so a parse that raises halfway must free its heap frames (README, Parser Frames) as one that finishes does.
 */

/** The name every chunk here is loaded as: its messages start "test:LINE:". */
TEST_CHUNK :: "=test"

/**
 * Parses text on a fresh counted state, expecting status and message (upstream's, exactly), then closes the state,
 * checking every block it took was given back.
 */
expect_parse_error :: fn(
    t : ptr[mut testing.T],
    text #escaping : string,
    message : string,
    status : TStatus = LUA_ERRSYNTAX,
    location := #caller_location
) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state", location)?
    got := parse_chunk(L, text, TEST_CHUNK)
    testing.expect_eq(t, got, status, "the parse's status: %1, wanted %2", location)
    testing.expect_eq(t, parse_message(L), message, "the parse's message", location)
    close_counted(t, counted, location)
    return .Ok
}

/** Parses text on L, which must succeed: its main function's Proto; a failure records the message and stops. */
require_parse :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    text #escaping : string,
    location := #caller_location
) -> Result[ptr[mut Proto], testing.Stopped] {
    status := parse_chunk(L, text, TEST_CHUNK)
    if status != LUA_OK {
        testing.expect_eq(t, parse_message(L), "", "the chunk should parse, but", location)
        return .Error(.Failed)
    }
    return .Ok(parsed_proto(L))
}

/** Parses text on a fresh counted state, expecting it to compile, then checks closing frees every block. */
expect_parses :: fn(t : ptr[mut testing.T], text #escaping : string, location := #caller_location) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state", location)?
    _ = require_parse(t, L, text, location)
    close_counted(t, counted, location)
    return .Ok
}

/** Checks f's code is ops, opcode for opcode. */
expect_opcodes :: fn(t : ptr[mut testing.T], f : ptr[Proto], ops : OpCode[], location := #caller_location) {
    testing.expect_eq(t, f.sizecode, cast[i32](ops.count), "the number of instructions", location)
    for i in 0..<ops.count {
        if i >= f.code.count {
            break
        }
        testing.expect_eq(t, GET_OPCODE(f.code[i]), ops[i], "an opcode: %1, wanted %2", location)
    }
}

/** f's local variable i (from 0): its name, and its startpc and endpc as luac prints them (each plus 1). */
expect_local :: fn(
    t : ptr[mut testing.T],
    f : ptr[Proto],
    i : usize,
    name : string,
    start : i32,
    end : i32,
    location := #caller_location
) {
    if i >= f.locvars.count {
        testing.fail(t, "a local variable past the prototype's", location)
        return void
    }
    v := &f.locvars[i]
    testing.expect_eq(t, getstring(bit_cast[ptr[mut TString]](v.varname)), name, "a local's name", location)
    testing.expect_eq(t, v.startpc + 1, start, "a local's start", location)
    testing.expect_eq(t, v.endpc + 1, end, "a local's end", location)
}

/** f's nested function i (from 0). */
nested :: fn(f : ptr[Proto], i : usize) -> ptr[mut Proto] {
    if i >= f.p.count {
        abort_state("a nested function past the prototype's")
    }
    return bit_cast[ptr[mut Proto]](f.p[i])
}

/** A builder on the heap, for chunks built in a loop: its text can be given to parse_chunk. */
new_text :: fn() -> ptr[mut strings.Builder] {
    b := runtime.new(strings.Builder)
    b^ = strings.make_builder()
    return b
}

/** Frees a new_text builder. */
free_text :: fn(b : ptr[mut strings.Builder]) {
    strings.free_builder(b)
    runtime.free(b)
}

/** Appends s to b n times. */
append_times :: fn(b : ptr[mut strings.Builder], s : string, n : i32) {
    for i in 0..<n {
        strings.builder_append(b, s)
    }
}

/*
 * luac -l -l of "local a, b = 1\nreturn f()\n": a multiple assignment adjusted with a LOADNIL, a global read through
 * _ENV, and a return of a call made a tail call.
 */
compiles_a_tail_call_and_an_adjusted_assignment #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    defer close_counted(t, counted)
    f := require_parse(t, L, "local a, b = 1\nreturn f()\n")?
    expect_opcodes(
        t,
        f,
        OpCode.[.OP_VARARGPREP, .OP_LOADI, .OP_LOADNIL, .OP_GETTABUP, .OP_TAILCALL, .OP_RETURN, .OP_RETURN]
    )
    testing.expect_eq(t, f.numparams, 0, "the main function takes no fixed parameters")
    testing.expect(t, isvararg(f), "the main function is vararg")
    testing.expect_eq(t, f.maxstacksize, 3, "3 slots")
    testing.expect_eq(t, f.sizeupvalues, 1, "one upvalue")
    testing.expect_eq(t, getstring(bit_cast[ptr[mut TString]](upvalue_of(f, 0).name)), "_ENV", "named _ENV")
    testing.expect_eq(t, upvalue_of(f, 0).instack, 1, "_ENV in the stack")
    testing.expect_eq(t, f.sizelocvars, 2, "two locals")
    expect_local(t, f, 0, "a", 4, 8)
    expect_local(t, f, 1, "b", 4, 8)
    testing.expect_eq(t, f.sizek, 1, "one constant")
    testing.expect_eq(t, GETARG_B(instruction(f, 4)), 1, "TAILCALL's B: no arguments")
    testing.expect_eq(t, GETARG_B(instruction(f, 5)), 0, "the return of all its results")
    testing.expect_eq(t, f.sizep, 0, "no functions")
    return .Ok
}

/*
 * luac -l -l of a chunk with a local function, a numeric and a generic for, a while with a break, a repeat with a
 * local and an if with elseif and else.
 */
compiles_loops_and_conditionals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    defer close_counted(t, counted)
    text :: "local x\nlocal function g(p, ...) return x, p end\nfor i = 1, 3 do x = i end\nfor k, v in pairs(x) do end\nwhile x do break end\nrepeat local y until y\nif x then elseif a then else end\n"
    f := require_parse(t, L, text)?
    expect_opcodes(t, f, OpCode.[
        .OP_VARARGPREP, .OP_LOADNIL, .OP_CLOSURE, .OP_LOADI, .OP_LOADI, .OP_LOADI, .OP_FORPREP, .OP_MOVE,
        .OP_FORLOOP, .OP_GETTABUP, .OP_MOVE, .OP_CALL, .OP_TFORPREP, .OP_TFORCALL, .OP_TFORLOOP, .OP_CLOSE,
        .OP_TEST, .OP_JMP, .OP_JMP, .OP_CLOSE, .OP_JMP, .OP_LOADNIL, .OP_TEST, .OP_JMP, .OP_TEST, .OP_JMP,
        .OP_JMP, .OP_GETTABUP, .OP_TEST, .OP_JMP, .OP_JMP, .OP_RETURN
    ])
    testing.expect_eq(t, f.maxstacksize, 8, "8 slots")
    testing.expect_eq(t, f.sizelocvars, 11, "11 locals")
    expect_local(t, f, 0, "x", 3, 33)
    expect_local(t, f, 1, "g", 4, 33)
    expect_local(t, f, 2, "(for state)", 7, 10)
    expect_local(t, f, 3, "(for state)", 7, 10)
    expect_local(t, f, 4, "i", 8, 9)
    expect_local(t, f, 5, "(for state)", 13, 17)
    expect_local(t, f, 7, "(for state)", 13, 17)
    expect_local(t, f, 8, "k", 14, 14)
    expect_local(t, f, 9, "v", 14, 14)
    expect_local(t, f, 10, "y", 23, 25)
    testing.expect_eq(t, GETARG_Bx(instruction(f, 6)), 1, "FORPREP exits to 10")
    testing.expect_eq(t, GETARG_Bx(instruction(f, 8)), 2, "FORLOOP back to 8")
    testing.expect_eq(t, GETARG_C(instruction(f, 11)), 5, "pairs' call gives 4 results")
    testing.expect_eq(t, GETARG_C(instruction(f, 13)), 2, "TFORCALL's 2 variables")
    testing.expect_eq(t, GETARG_sJ(instruction(f, 20)), -5, "while's jump back to 17")
    testing.expect_eq(t, f.sizep, 1, "one function")
    g := nested(f, 0)
    expect_opcodes(t, g, OpCode.[.OP_VARARGPREP, .OP_GETUPVAL, .OP_MOVE, .OP_RETURN, .OP_RETURN])
    testing.expect_eq(t, g.numparams, 1, "g takes one fixed parameter")
    testing.expect(t, isvararg(g), "and varargs")
    testing.expect_eq(t, g.linedefined, 2, "defined at line 2")
    testing.expect_eq(t, g.lastlinedefined, 2, "ending there")
    testing.expect_eq(t, g.maxstacksize, 4, "4 slots")
    testing.expect_eq(t, g.sizeupvalues, 1, "one upvalue")
    testing.expect_eq(t, getstring(bit_cast[ptr[mut TString]](upvalue_of(g, 0).name)), "x", "x")
    testing.expect_eq(t, upvalue_of(g, 0).instack, 1, "in the enclosing function's stack")
    testing.expect_eq(t, upvalue_of(g, 0).idx, 0, "its register 0")
    expect_local(t, g, 0, "p", 1, 6)
    expect_local(t, g, 1, "(vararg table)", 2, 6)
    return .Ok
}

/** Every statement and expression form compiles, nested in functions, and the parse frees all it took. */
parses_every_form #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parses(t, "")?
    expect_parses(t, ";;; ; return;")?
    expect_parses(t, "local a <const>, b, c <close> = 1, 2, nil")?
    expect_parses(t, "local t = {1, 2; x = 3, ['y'] = 4, [5] = f(), ...}")?
    expect_parses(t, "local t = {f()} local u = {...} local v = {}")?
    expect_parses(t, "a, b.c, d[1], e.f.g = 1, 2")?
    expect_parses(t, "a.b.c:d(1)('s'){} f'x' g[[y]] h{1}")?
    expect_parses(t, "x = -1 + 2 * 3 ^ -4 ^ 5 // 6 % 7 .. 'a' .. 'b' < 8 and not y or #z ~= ~w & 1 | 2 ~ 3 << 4 >> 5")?
    expect_parses(t, "x = 1 == 2, 1 <= 2, 1 >= 2, 1 > 2, 0x10, 1.5e3, 'str', nil, true, false")?
    expect_parses(t, "local function f(a, b, ...) local x, y = ... return f(a, b, ...) end")?
    expect_parses(t, "function a.b.c:m(x) return self, x end function g() end")?
    expect_parses(t, "do local x; do local y = function() return x end end end")?
    expect_parses(t, "while a do if b then break elseif c then goto continue else break end ::continue:: end")?
    expect_parses(t, "repeat local x = 1; if x then break end until x == 1")?
    expect_parses(t, "for i = 10, 1, -1 do local f = function() return i end end")?
    expect_parses(t, "for k, v, w, z in next, {} do print(k, v, w, z) end")?
    expect_parses(t, "return (f()), (...), f(), ...")?
    expect_parses(t, "local a; a, a = 1, 2; local t = {}; t[a], a = 1, 2")?
    expect_parses(t, "local x <close> = nil; do local y <close> = nil end; return 1")?
    expect_parses(t, "goto e; do local x end ::e::")?
    expect_parses(t, "do goto e; local x ::e:: end")?
    expect_parses(t, "while true do\n goto cont\n local x\n ::cont:: end")?
    expect_parses(t, "repeat local x; local function f() return x end; goto e; ::e:: until x")?
    expect_parses(t, "x = (((1)))\nf(\n)\n(g)()")?
    return .Ok
}

/** 5.5's global declarations: names, attributes, '*', functions, and "global" as an ordinary name elsewhere. */
parses_global_declarations #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parses(t, "global x; x = 1")?
    expect_parses(t, "global x, y <const> = 1, 2; x = y")?
    expect_parses(t, "global <const> a, b; global *; c = a")?
    expect_parses(t, "global function f() return f end")?
    expect_parses(t, "global *; x = 1")?
    expect_parses(t, "global <const> *; local y = x")?
    expect_parses(t, "global x; do global *; y = 1 end")?
    if LUA_COMPAT_GLOBAL != 0 {
        // LUA_COMPAT_GLOBAL: "global" isn't reserved, so it's a name unless a declaration follows it
        expect_parses(t, "global = 1; global.x = 2; global(1); local global = global")?
    }
    else {
        // the test build's, without it: "global" is reserved, never a name
        expect_parse_error(t, "global = 1", "test:1: <name> expected near '='")?
    }
    expect_parse_error(t, "global x; y = 1", "test:1: variable 'y' not declared")?
    expect_parse_error(t, "global x; do global *; y = 1 end; z = 1", "test:1: variable 'z' not declared")?
    expect_parse_error(t, "global <const> x; x = 1", "test:1: attempt to assign to const variable 'x'")?
    expect_parse_error(t, "global <const> *; x = 1", "test:1: attempt to assign to const variable 'x'")?
    expect_parse_error(t, "global x <close>", "test:1: global variables cannot be to-be-closed")?
    expect_parse_error(t, "global _ENV, x; x = 1", "test:1: _ENV is global when accessing variable 'x'")?
    return .Ok
}

/** Named varargs (...t) and the read-only variables: <const>, <close>, compile-time constants, the vararg table. */
checks_read_only_variables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parses(t, "function f(...t) t.x = 1 return t.n, t[1], #t end")?
    expect_parses(t, "local function f(...t) return function() return t end end")?
    expect_parse_error(t, "function f(...t) t = 1 end", "test:1: attempt to assign to const variable 't'")?
    expect_parse_error(
        t,
        "local function f(...t) return function() t = 1 end end",
        "test:1: attempt to assign to const variable 't'"
    )?
    expect_parse_error(t, "local x <const> = 1; x = 2", "test:1: attempt to assign to const variable 'x'")?
    expect_parse_error(t, "local t <const> = {}; t = 1", "test:1: attempt to assign to const variable 't'")?
    expect_parse_error(
        t,
        "local x <close> = nil; local function g() x = 1 end",
        "test:1: attempt to assign to const variable 'x'"
    )?
    expect_parse_error(t, "local x <const> = 1; function x() end", "test:1: attempt to assign to const variable 'x'")?
    expect_parse_error(t, "for i = 1, 2 do i = 1 end", "test:1: attempt to assign to const variable 'i'")?
    expect_parse_error(t, "local x <foo>", "test:1: unknown attribute 'foo'")?
    expect_parse_error(t, "local a <close>, b <close> = 1, 2", "test:1: multiple to-be-closed variables in local list")?
    return .Ok
}

/** A compile-time constant takes no register and no debug entry; a <close> variable gets its TBC. */
compiles_constants_and_closes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    defer close_counted(t, counted)
    f := require_parse(t, L, "local k <const> = 10; return k")?
    testing.expect_eq(t, f.sizelocvars, 0, "the constant has no debug entry")
    expect_opcodes(t, f, OpCode.[.OP_VARARGPREP, .OP_LOADI, .OP_RETURN, .OP_RETURN])
    g := require_parse(t, L, "local c <close> = nil")?
    expect_opcodes(t, g, OpCode.[.OP_VARARGPREP, .OP_LOADNIL, .OP_TBC, .OP_RETURN])
    testing.expect_eq(t, g.sizelocvars, 1, "the <close> variable's debug entry")
    expect_local(t, g, 0, "c", 3, 5)
    return .Ok
}

/** gotos and labels: the scope rules and every message about them. */
checks_gotos_and_labels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parse_error(t, "goto l", "test:1: no visible label 'l' for <goto> at line 1")?
    expect_parse_error(t, "::a:: ::a::", "test:1: label 'a' already defined on line 1")?
    expect_parse_error(t, "::a:: do ::a:: end", "test:1: label 'a' already defined on line 1")?
    expect_parse_error(t, "goto f; local x; ::f:: print(x)", "test:1: <goto f> at line 1 jumps into the scope of 'x'")?
    expect_parse_error(
        t,
        "while true do\n goto cont\n local x\n ::cont::\n x = 1 end",
        "test:5: <goto cont> at line 2 jumps into the scope of 'x'"
    )?
    expect_parse_error(
        t,
        "repeat goto e; local x ::e:: until x",
        "test:1: <goto e> at line 1 jumps into the scope of 'x'"
    )?
    expect_parse_error(
        t,
        "do goto e end local function f() ::e:: end",
        "test:1: no visible label 'e' for <goto> at line 1"
    )?
    expect_parse_error(t, "break", "test:1: break outside loop near 'break'")?
    expect_parse_error(t, "local function f() break end", "test:1: break outside loop near 'break'")?
    expect_parse_error(t, "while x do local function f() break end end", "test:1: break outside loop near 'break'")?
    return .Ok
}

/** Syntax errors, each message as upstream's, with the token it's near and the line it closes. */
reports_syntax_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parse_error(t, "x = ", "test:1: unexpected symbol near <eof>")?
    expect_parse_error(t, "x", "test:1: syntax error near <eof>")?
    expect_parse_error(t, "local function", "test:1: <name> expected near <eof>")?
    expect_parse_error(t, "f(", "test:1: unexpected symbol near <eof>")?
    expect_parse_error(t, "do x = 1", "test:1: 'end' expected near <eof>")?
    expect_parse_error(t, "do\n x = 1", "test:2: 'end' expected (to close 'do' at line 1) near <eof>")?
    expect_parse_error(t, "for i do end", "test:1: '=' or 'in' expected near 'do'")?
    expect_parse_error(
        t,
        "function f() return ... end",
        "test:1: cannot use '...' outside a vararg function near '...'"
    )?
    expect_parse_error(t, "function f(a, 1) end", "test:1: <name> or '...' expected near '1'")?
    expect_parse_error(t, "x = {1, 2", "test:1: '}' expected near <eof>")?
    expect_parse_error(t, "f 1", "test:1: syntax error near '1'")?
    expect_parse_error(t, "a.b:c = 1", "test:1: function arguments expected near '='")?
    expect_parse_error(t, "return return", "test:1: unexpected symbol near 'return'")?
    expect_parse_error(t, "x = 1 = 2", "test:1: unexpected symbol near '='")?
    expect_parse_error(t, "if x then else elseif", "test:1: 'end' expected near 'elseif'")?
    expect_parse_error(t, "function a.b:c.d() end", "test:1: '(' expected near '.'")?
    expect_parse_error(t, "for i = 1 do end", "test:1: ',' expected near 'do'")?
    expect_parse_error(t, "for a, 1 in x do end", "test:1: <name> expected near '1'")?
    expect_parse_error(t, "return 1 2", "test:1: <eof> expected near '2'")?
    expect_parse_error(t, "(f) = 1", "test:1: syntax error near '='")?
    expect_parse_error(t, "f() = 1", "test:1: syntax error near '='")?
    return .Ok
}

/** 201 locals in one function: one past MAXVARS. */
limits_local_variables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    b := new_text()
    defer free_text(b)
    for i in 1..=201 {
        strings.builder_append_format(b, "local a%", i)
        if i < 201 {
            strings.builder_append(b, "\n")
        }
    }
    expect_parse_error(
        t,
        strings.builder_string(b),
        "test:201: too many local variables (limit is 200) in main function near <eof>"
    )?
    return .Ok
}

/** 259 upvalues in one function, 199 from the main function's locals and 60 from the function between. */
limits_upvalues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    b := new_text()
    defer free_text(b)
    for i in 1..=199 {
        strings.builder_append_format(b, "local a%\n", i)
    }
    strings.builder_append(b, "local function m()\n")
    for i in 1..=60 {
        strings.builder_append_format(b, "local b%\n", i)
    }
    strings.builder_append(b, "return function() return \n")
    for i in 1..=199 {
        strings.builder_append_format(b, "a%,", i)
    }
    for i in 1..=60 {
        strings.builder_append_format(b, "b%", i)
        if i < 60 {
            strings.builder_append(b, ",")
        }
    }
    strings.builder_append(b, " end end")
    expect_parse_error(
        t,
        strings.builder_string(b),
        "test:262: too many upvalues (limit is 255) in function at line 261 near ','"
    )?
    return .Ok
}

/** More registers than a function may have: 260 locals declared at once, and 261 values returned. */
limits_registers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    b := new_text()
    defer free_text(b)
    strings.builder_append(b, "local ")
    for i in 1..=260 {
        strings.builder_append_format(b, "a%", i)
        if i < 260 {
            strings.builder_append(b, ",")
        }
    }
    strings.builder_append(b, " = 1")
    expect_parse_error(
        t,
        strings.builder_string(b),
        "test:1: too many registers (limit is 255) in main function near <eof>"
    )?
    c := new_text()
    defer free_text(c)
    strings.builder_append(c, "return ")
    append_times(c, "1,", 260)
    strings.builder_append(c, "1")
    expect_parse_error(
        t,
        strings.builder_string(c),
        "test:1: too many registers (limit is 255) in main function near '1'"
    )?
    // a long constructor flushes with SETLIST instead
    d := new_text()
    defer free_text(d)
    strings.builder_append(d, "local a = {")
    append_times(d, "1,", 300)
    strings.builder_append(d, "}")
    expect_parses(t, strings.builder_string(d))?
    return .Ok
}

/**
 * Nesting past LUAI_MAXCCALLS, in each construct that counts a level (expressions, statements, assignments'
 * variables, functions): luaE_checkcstack's runtime error, "C stack overflow", with no position, as lua.exe's load
 * gives it (its traceback being lua.exe's message handler's). Nesting well inside the limit parses.
 */
limits_nesting #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // each: what comes once before, what's nested, what comes once between, what closes each level
    befores := string.["x = ", "", "x = ", "x = ", "", ""]
    nests := string.["(", "do ", "{", "- ", "function f() ", "a, "]
    middles := string.["1", "", "", "1", "", "a = 1"]
    closes := string.[")", "end ", "}", "", "end ", ""]
    for i in 0..<nests.count {
        for n in i32.[150, 300] {
            b := new_text()
            defer free_text(b)
            strings.builder_append(b, befores[i])
            append_times(b, nests[i], n)
            strings.builder_append(b, middles[i])
            append_times(b, closes[i], n)
            if n == 150 {
                expect_parses(t, strings.builder_string(b))?
            }
            else {
                expect_parse_error(t, strings.builder_string(b), "C stack overflow", LUA_ERRRUN)?
            }
        }
    }
    return .Ok
}

/**
 * Each allocation of a parse failing in turn: the parse gives LUA_ERRMEM (or, when a retry after an emergency
 * collection finds the memory, compiles), and every block is given back either way, the heap frames of the functions
 * and blocks open when it failed among them.
 */
frees_all_when_memory_runs_out #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text :: "local a <close> = nil\nlocal function f(x, ...t) local t2 = {x, t.n, [1] = 2} for i = 1, 2 do while x do repeat local y until y end end return function() return a, f end end\nglobal g; g = f(1)\ngoto e; ::e::"
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    opened := counted.failing.allocations
    _ = require_parse(t, L, text)
    total := counted.failing.allocations
    close_counted(t, counted)
    testing.require_gt(t, total, opened + 20, "the parse allocates")?
    // every one, newsparser's SParser too, made before the protected call
    for fail_at in (opened + 1)..=total {
        failing := open_counted(fail_at)
        Lf := testing.require_some(t, failing.L, "a state, its allocations all before the failing one")?
        status := parse_chunk(Lf, text, TEST_CHUNK)
        if status != LUA_OK {
            testing.expect_eq(t, status, cast[TStatus](LUA_ERRMEM), "a memory error: %1")
            testing.expect_eq(t, parse_message(Lf), "not enough memory", "upstream's message")
        }
        close_counted(t, failing)
    }
    return .Ok
}

/*
 * A global declaration opens a scope as a local one does (it's an entry of the active variables), so a goto may not
 * jump into it: jumpscopeerror names the variable, '*' for a collective declaration, which has no name. A label at
 * its block's end counts as outside the scope, so jumping there is fine.
 */
checks_gotos_into_global_scopes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parse_error(t, "goto f; global *; ::f:: x = 1", "test:1: <goto f> at line 1 jumps into the scope of '*'")?
    expect_parse_error(t, "goto f; global x; ::f:: x = 1", "test:1: <goto f> at line 1 jumps into the scope of 'x'")?
    expect_parses(t, "do goto f; global *; ::f:: end")?
    return .Ok
}

/*
 * searchvar walks the declarations from the innermost: a name declared global is found as itself, and any other name
 * takes the innermost collective declaration ('*'), with its attribute, or is undeclared when there's none. These
 * mix the two in each order, and reach them from a nested function, where singlevaraux finds them through the
 * enclosing function's variables rather than its own.
 */
resolves_collective_global_declarations #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parses(t, "global *; global x; y = 1")?
    expect_parses(t, "global x; global *; global <const> y; z = 1")?
    expect_parse_error(t, "global x; global <const> *; z = 1", "test:1: attempt to assign to const variable 'z'")?
    expect_parse_error(
        t,
        "global <const> x; local function g() x = 1 end",
        "test:1: attempt to assign to const variable 'x'"
    )?
    expect_parse_error(
        t,
        "global <const> *; local function g() y = 1 end",
        "test:1: attempt to assign to const variable 'y'"
    )?
    expect_parse_error(t, "global x; local function g() y = 1 end", "test:1: variable 'y' not declared")?
    return .Ok
}

/*
 * A global is a field of whatever _ENV names where it's used. A read-only _ENV still lets its fields be set (the
 * table isn't read-only, only the variable), and a compile-time constant _ENV is loaded into a register and indexed
 * (an error only when it runs), as luac's listings show. Declaring _ENV global ends the preambular "every name is
 * global", so x is then undeclared.
 */
compiles_env_declarations #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    defer close_counted(t, counted)
    f := require_parse(t, L, "local _ENV <const> = {}; x = 1")?
    expect_opcodes(t, f, OpCode.[.OP_VARARGPREP, .OP_NEWTABLE, .OP_EXTRAARG, .OP_SETFIELD, .OP_RETURN])
    testing.expect_eq(t, GETARG_A(instruction(f, 3)), 0, "the field set in the local _ENV's register")
    expect_local(t, f, 0, "_ENV", 4, 6)
    g := require_parse(t, L, "local _ENV <const> = 3; x = 1")?
    expect_opcodes(t, g, OpCode.[.OP_VARARGPREP, .OP_LOADI, .OP_SETFIELD, .OP_RETURN])
    testing.expect_eq(t, g.sizelocvars, 0, "the constant _ENV has no debug entry")
    expect_parse_error(t, "global _ENV; x = 1", "test:1: variable 'x' not declared")?
    return .Ok
}

/*
 * A named vararg parameter (...t) is a read-only local naming the vararg table: '...t' is no expression, nothing may
 * follow it in the parameter list, and its fields may be written, from a closure too (through an upvalue, SETI on
 * the table, as luac lists it), though the variable itself may not.
 */
checks_named_varargs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_parse_error(t, "local function f(...t) ...t = 1 end", "test:1: unexpected symbol near '...'")?
    expect_parse_error(t, "local function f(... t, a) end", "test:1: ')' expected near ','")?
    expect_parses(t, "local function f(...t) t[1] = 2 end")?
    expect_parse_error(
        t,
        "local function f(...t) return function() t = 2 end end",
        "test:1: attempt to assign to const variable 't'"
    )?
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    defer close_counted(t, counted)
    main := require_parse(t, L, "local function f(...t) return function() t[1] = 2 end end")?
    inner := nested(nested(main, 0), 0)
    expect_opcodes(t, inner, OpCode.[.OP_GETUPVAL, .OP_SETI, .OP_RETURN0])
    testing.expect_eq(t, getstring(bit_cast[ptr[mut TString]](upvalue_of(inner, 0).name)), "t", "t, as an upvalue")
    return .Ok
}

/*
 * A for loop's body longer than Bx can jump (MAXARG_Bx, 131071 instructions): fixforjump's syntax error, at the
 * 'end' it fixes the jump at. The boundary, from lua.exe, is between 131069 and 131070 statements.
 */
limits_for_loop_length #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for n in i32.[131069, 131070] {
        b := new_text()
        defer free_text(b)
        strings.builder_append(b, "for i=1,2 do local a = i ")
        append_times(b, "x=i ", n)
        strings.builder_append(b, " end")
        if n == 131069 {
            expect_parses(t, strings.builder_string(b))?
        }
        else {
            expect_parse_error(t, strings.builder_string(b), "test:1: control structure too long near 'end'")?
        }
    }
    return .Ok
}

/*
 * Dyndata's lists and a Proto's are grown by luaM_growvector up to their limits (SHRT_MAX entries, MAXARG_Bx
 * functions): past one, luaM_growaux_'s runtime error, which has no position since the parse runs under a C function
 * (lua.exe's load). Each at its boundary, as lua.exe finds it, and one less parses.
 */
limits_growing_lists #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // a goto entry each, then the label solving them: 32767 entries are the most
    for n in i32.[32767, 32768] {
        b := new_text()
        defer free_text(b)
        append_times(b, "goto l ", n)
        strings.builder_append(b, "::l::")
        if n == 32767 {
            expect_parses(t, strings.builder_string(b))?
        }
        else {
            expect_parse_error(t, strings.builder_string(b), "too many labels/gotos (limit is 32767)", LUA_ERRRUN)?
        }
    }
    // the active variables' list: one declaration of n names, then n collective declarations, each one entry
    for n in i32.[32766, 32767] {
        b := new_text()
        defer free_text(b)
        strings.builder_append(b, "global g1")
        for i in 2..=n {
            strings.builder_append_format(b, ",g%", i)
        }
        c := new_text()
        defer free_text(c)
        append_times(c, "global *; ", n)
        if n == 32766 {
            expect_parses(t, strings.builder_string(b))?
            expect_parses(t, strings.builder_string(c))?
        }
        else {
            message :: "too many variable declarations (limit is 32767)"
            expect_parse_error(t, strings.builder_string(b), message, LUA_ERRRUN)?
            expect_parse_error(t, strings.builder_string(c), message, LUA_ERRRUN)?
        }
    }
    // locvars: a debug entry for every local over the function's life, though only one is active at a time
    for n in i32.[32767, 32768] {
        b := new_text()
        defer free_text(b)
        append_times(b, "do local a end ", n)
        if n == 32767 {
            expect_parses(t, strings.builder_string(b))?
        }
        else {
            expect_parse_error(t, strings.builder_string(b), "too many local variables (limit is 32767)", LUA_ERRRUN)?
        }
    }
    return .Ok
}

/* A Proto's nested functions, MAXARG_Bx of them at most (CLOSURE's Bx): one more is luaM_growvector's error. */
limits_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    b := new_text()
    defer free_text(b)
    append_times(b, "x = function() end ", 131072)
    expect_parse_error(t, strings.builder_string(b), "too many functions (limit is 131071)", LUA_ERRRUN)?
    return .Ok
}

/*
 * Each target of a multiple assignment past the first is a level of restassign's recursion (enterlevel): 300 is past
 * LUAI_MAXCCALLS, "C stack overflow" with no position.
 */
limits_assignment_targets #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    b := new_text()
    defer free_text(b)
    strings.builder_append(b, "a")
    append_times(b, ",a", 300)
    strings.builder_append(b, " = 1")
    expect_parse_error(t, strings.builder_string(b), "C stack overflow", LUA_ERRRUN)?
    return .Ok
}

/*
 * A chunk name holding '\0' is cut there, as upstream reads it as a C string: lua.exe's load("x=1", "=a\0b") has
 * source "=a". luaY_parser keeps a name whole (it comes in as a Hemera string, with its length); lua_load, where
 * upstream's C string comes in, cuts it.
 */
cuts_the_chunk_name_at_a_nul #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    defer close_counted(t, counted)
    chunk := runtime.new(ChunkText)
    defer runtime.free(chunk)
    chunk.text = "x=1"
    status := test_ok(lua_load(L, read_chunk, cast[rawptr](chunk), "=a\u{0}b", null))
    testing.require_eq(t, status, LUA_OK, "the chunk loads")?
    f := parsed_proto(L)
    testing.expect_eq(t, getstring(bit_cast[ptr[mut TString]](f.source)), "=a", "the source, up to the '\\0'")
    return .Ok
}

/** f's instruction i (from 0); ends the program past its code. */
instruction :: fn(f : ptr[Proto], i : usize) -> Instruction {
    if i >= f.code.count {
        abort_state("an instruction past the prototype's code")
    }
    return f.code[i]
}

/** f's upvalue i (from 0); ends the program past its upvalues. */
upvalue_of :: fn(f : ptr[Proto], i : usize) -> Upvaldesc {
    if i >= f.upvalues.count {
        abort_state("an upvalue past the prototype's")
    }
    return f.upvalues[i]
}
