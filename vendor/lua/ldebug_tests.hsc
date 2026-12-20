package lua

import testing from "std:testing"

/*
 * Tests of ldebug.hsc, with upstream's behavior as the expectation. Until the VM runs, a chunk's error is raised by
 * hand: the chunk is compiled (parse_chunk), a Lua call for its main function is made by hand (enter_frame) and
 * stopped at the instruction that fails, and the raiser the VM would call there is called. Every message is the one
 * the reference build's lua.exe gives for the same chunk loaded as "=test" and run.
 */

/** A Lua call made by hand for the main function of a chunk compiled on L: its CallInfo, its function's slot. */
TestFrame :: struct {
    ci : ptr[mut CallInfo],
    func : StkId,
    p : ptr[mut Proto],
}

/** Slots past the frame's registers, for what a test pushes (lua_getlocal, an error message). */
FRAME_ROOM :: 10

/**
 * Compiles text on L (TEST_CHUNK as its name) and makes its main function the running Lua call, at its first
 * instruction, its registers nil, L's top past them. leave_frame ends it.
 *
 * @param below Slots pushed (nil) below the function, for extra arguments under it.
 */
enter_frame :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    text #escaping : string,
    below : u32 = 0,
    location := #caller_location
) -> Result[TestFrame, testing.Stopped] {
    for i in 0..<below {
        setnilvalue2s(L, L.top.p)
        L.top.p += 1
    }
    p := require_parse(t, L, text, location)?
    func := L.top.p - 1
    size := cast[u32](p.maxstacksize)
    testing.require(t, luaD_checkstack(L, cast[i32](size) + FRAME_ROOM) is_ok, "stack for the frame", location)?
    ci : ptr[mut CallInfo]
    match luaE_extendCI(L, 0) {
        case Ok(made) => {
            ci = made or_else {
                testing.fail(t, "a CallInfo", location)
                return .Error(.Failed)
            }
        }
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, "a CallInfo", location)
            return .Error(.Failed)
        }
    }
    ci.func.p = func
    ci.top.p = func + 1 + size + FRAME_ROOM
    ci.callstatus = 0
    ci.u.l.savedpc = 0
    ci.u.l.trap = 0
    ci.u.l.nextraargs = 0
    for i in 0..<size {
        setnilvalue2s(L, func + 1 + i)
    }
    L.ci = ci
    L.top.p = func + 1 + size
    return .Ok(TestFrame.{ci = ci, func = func, p = p})
}

/** Ends a frame enter_frame made: the base call runs again, the stack empty. */
leave_frame :: fn(L : ptr[mut lua_State]) {
    L.ci = &onheap(L).base_ci
    L.top.p = L.base_ci.func.p + 1
}

/** The index of the nth instruction (from 0) of p with opcode op. Ends the program if there's none. */
pc_of :: fn(p : ptr[Proto], op : OpCode, nth : i32 = 0) -> i32 {
    seen := 0
    for i, pc in p.code {
        if GET_OPCODE(i) == op {
            if seen == nth {
                return cast[i32](pc)
            }
            seen += 1
        }
    }
    abort_state("pc_of: no such instruction")
}

/** Stops frame at instruction pc, as luaV_execute's savedpc would be while running it. */
stop_at :: fn(frame : TestFrame, pc : i32) {
    frame.ci.u.l.savedpc = cast[u32](pc) + 1
}

/** Which raiser raise_case calls. */
RaiseKind :: enum {
    Type,
    Call,
    OpInt,
    Concat,
    Order,
    For,
    ToInt,
}

/** What raise_case raises: the raiser and its operands, registers of the running call. */
RaiseCase :: struct {
    kind : RaiseKind,
    reg  : i32,
    reg2 : i32,
    op   : string,
}

/** A Pfunc calling the raiser ud (a RaiseCase) names, on the running call's registers. */
raise_case :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c := cast[ptr[mut RaiseCase]](ud)
    base := bit_cast[ptr[mut CallInfo]](L.ci).func.p + 1
    o := s2v(L, base + cast[u32](c.reg))
    o2 := s2v(L, base + cast[u32](c.reg2))
    match c.kind {
        case .Type => return .Error(luaG_typeerror(L, o, c.op))
        case .Call => return .Error(luaG_callerror(L, o))
        case .OpInt => return .Error(luaG_opinterror(L, o, o2, c.op))
        case .Concat => return .Error(luaG_concaterror(L, o, o2))
        case .Order => return .Error(luaG_ordererror(L, o, o2))
        case .For => return .Error(luaG_forerror(L, o, c.op))
        case .ToInt => return .Error(luaG_tointerror(L, o, o2))
    }
}

/** Raises c in the running call, expecting LUA_ERRRUN with message; pops the message. */
expect_raise :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    c #escaping : RaiseCase,
    message : string,
    location := #caller_location
) {
    top := L.top.p
    raised := c
    testing.expect_eq(t, luaD_rawrunprotected(L, raise_case, cast[rawptr](&raised)), LUA_ERRRUN, "raises", location)
    testing.expect_eq(t, parse_message(L), message, "the message", location)
    L.top.p = top
}

/**
 * Compiles text, stops at the nth instruction op, and raises c there, expecting message: a whole chunk's error as
 * the VM would raise it.
 */
expect_chunk_error :: fn(
    t : ptr[mut testing.T],
    text #escaping : string,
    op : OpCode,
    c #escaping : RaiseCase,
    message : string,
    nth : i32 = 0,
    location := #caller_location
) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state", location)?
    frame := enter_frame(t, L, text, 0, location)?
    stop_at(frame, pc_of(frame.p, op, nth))
    expect_raise(t, L, c, message, location)
    leave_frame(L)
    close_counted(t, counted, location)
    return .Ok
}

/** Makes register reg of the running call a new empty table. */
set_table_register :: fn(L : ptr[mut lua_State], reg : i32) {
    base := bit_cast[ptr[mut CallInfo]](L.ci).func.p + 1
    sethvalue2s(L, base + cast[u32](reg), luaH_new(L) or_else abort_state("no memory"))
}

/** Index errors name a local, or the field it was loaded from (varinfo through getobjname). */
names_what_was_indexed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // SETFIELD 0 0 1k: register 0 is the local x
    expect_chunk_error(
        t,
        "local x; x.y = 1",
        .OP_SETFIELD,
        RaiseCase.{kind = .Type, reg = 0, op = "index"},
        "test:1: attempt to index a nil value (local 'x')"
    )?
    // GETFIELD 1 0 'm' loads t.m into register 1, which SETFIELD then indexes
    expect_chunk_error(
        t,
        "local t = {}; t.m.n = 1",
        .OP_SETFIELD,
        RaiseCase.{kind = .Type, reg = 1, op = "index"},
        "test:1: attempt to index a nil value (field 'm')"
    )?
    // #nil: a constant loaded into a temporary has no name
    expect_chunk_error(
        t,
        "x = #nil",
        .OP_LEN,
        RaiseCase.{kind = .Type, reg = 0, op = "get length of"},
        "test:1: attempt to get length of a nil value"
    )?
    return .Ok
}

/** Call errors name the function by how the call got it (funcnamefromcall, then getobjname). */
names_what_was_called #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    call :: RaiseCase.{kind = .Call, reg = 0}
    expect_chunk_error(t, "print2('x')", .OP_CALL, call, "test:1: attempt to call a nil value (global 'print2')")?
    expect_chunk_error(
        t,
        "local f; f()",
        .OP_CALL,
        RaiseCase.{kind = .Call, reg = 0},
        "test:1: attempt to call a nil value (local 'f')"
    )?
    expect_chunk_error(
        t,
        "local t = {}; t.m()",
        .OP_CALL,
        RaiseCase.{kind = .Call, reg = 1},
        "test:1: attempt to call a nil value (field 'm')"
    )?
    expect_chunk_error(
        t,
        "local t = {}; t:m()",
        .OP_CALL,
        RaiseCase.{kind = .Call, reg = 1},
        "test:1: attempt to call a nil value (method 'm')"
    )?
    expect_chunk_error(
        t,
        "local t = {}; t[1]()",
        .OP_CALL,
        RaiseCase.{kind = .Call, reg = 1},
        "test:1: attempt to call a nil value (field 'integer index')"
    )?
    expect_chunk_error(t, "string.nope('x')", .OP_CALL, call, "test:1: attempt to call a nil value (field 'nope')")?
    // a key in a register that's a local, not a constant: rname gives "?"
    expect_chunk_error(
        t,
        "local s = 'a'; local k = 'b'; local t = {}; t[k]()",
        .OP_CALL,
        RaiseCase.{kind = .Call, reg = 3},
        "test:1: attempt to call a nil value (field '?')"
    )?
    return .Ok
}

/** A call by a generic for names "for iterator"; a called upvalue is named so. */
names_iterators_and_upvalues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    frame := enter_frame(t, L, "for k in 1 do end")?
    tforcall := pc_of(frame.p, .OP_TFORCALL)
    stop_at(frame, tforcall)
    a := GETARG_A(instruction(frame.p, cast[usize](tforcall)))
    setivalue(s2v(L, frame.func + 1 + cast[u32](a)), 1)
    // the VM copies the iterator to A + 3 and calls it there
    setivalue(s2v(L, frame.func + 1 + cast[u32](a) + 3), 1)
    expect_raise(
        t,
        L,
        RaiseCase.{kind = .Call, reg = a + 3},
        "test:1: attempt to call a number value (for iterator 'for iterator')"
    )
    leave_frame(L)
    close_counted(t, counted)

    // u() inside g: GETUPVAL then CALL; funcnamefromcode names it from the code, not touching the upvalues
    counted2 := open_counted(0)
    L2 := testing.require_some(t, counted2.L, "a state")?
    main := require_parse(t, L2, "local u; function g() u() end")?
    g := nested(main, 0)
    name := ""
    testing.expect_eq(t, funcnamefromcode(L2, g, pc_of(g, .OP_CALL), &name), "upvalue", "an upvalue")
    testing.expect_eq(t, name, "u", "named u")
    close_counted(t, counted2)
    return .Ok
}

/** Calls through metamethods name the event, without its "__" (funcnamefromcode). */
names_metamethods #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    p := require_parse(t, L, "local a = {}; local b = a + 1; local c = a .. b; local d = a < b; local e <close> = a")?
    name := ""
    testing.expect_eq(t, funcnamefromcode(L, p, pc_of(p, .OP_MMBINI), &name), "metamethod", "an MMBINI")
    testing.expect_eq(t, name, "add", "__add")
    testing.expect_eq(t, funcnamefromcode(L, p, pc_of(p, .OP_CONCAT), &name), "metamethod", "a CONCAT")
    testing.expect_eq(t, name, "concat", "__concat")
    testing.expect_eq(t, funcnamefromcode(L, p, pc_of(p, .OP_LT), &name), "metamethod", "an LT")
    testing.expect_eq(t, name, "lt", "__lt")
    testing.expect_eq(t, funcnamefromcode(L, p, pc_of(p, .OP_RETURN), &name), "metamethod", "a RETURN closing")
    testing.expect_eq(t, name, "close", "__close")
    testing.expect(t, funcnamefromcode(L, p, pc_of(p, .OP_NEWTABLE), &name) is_none, "NEWTABLE calls nothing")
    close_counted(t, counted)
    return .Ok
}

/** Arithmetic, concatenation, comparison, 'for' and integer errors: upstream's messages and choice of operand. */
raises_operand_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    // ADDI 1 0 1, MMBINI 0 1 ADD: the failing MMBINI, its operand the local a
    frame := enter_frame(t, L, "local a = {}; local b = a + 1")?
    stop_at(frame, pc_of(frame.p, .OP_MMBINI))
    set_table_register(L, 0)
    setivalue(s2v(L, frame.func + 2), 1)
    // a is a table, so it's the wrong one; the number in register 1 isn't named
    expect_raise(
        t,
        L,
        RaiseCase.{kind = .OpInt, reg = 0, reg2 = 1, op = "perform arithmetic on"},
        "test:1: attempt to perform arithmetic on a table value (local 'a')"
    )
    // the first is a number, so the second is named
    expect_raise(
        t,
        L,
        RaiseCase.{kind = .OpInt, reg = 1, reg2 = 0, op = "perform arithmetic on"},
        "test:1: attempt to perform arithmetic on a table value (local 'a')"
    )
    leave_frame(L)

    // 'x' .. {}: the string is skipped, the table is a temporary with no name
    frame2 := enter_frame(t, L, "local a = 'x' .. {}")?
    stop_at(frame2, pc_of(frame2.p, .OP_CONCAT))
    setsvalue2s(L, frame2.func + 1, luaS_new(L, "x") or_else abort_state("no memory"))
    set_table_register(L, 1)
    expect_raise(t, L, RaiseCase.{kind = .Concat, reg = 0, reg2 = 1}, "test:1: attempt to concatenate a table value")
    setivalue(s2v(L, frame2.func + 1), 3)
    expect_raise(t, L, RaiseCase.{kind = .Concat, reg = 0, reg2 = 1}, "test:1: attempt to concatenate a table value")
    leave_frame(L)

    frame3 := enter_frame(t, L, "local a = {} < {}")?
    stop_at(frame3, pc_of(frame3.p, .OP_LT))
    set_table_register(L, 0)
    set_table_register(L, 1)
    expect_raise(t, L, RaiseCase.{kind = .Order, reg = 0, reg2 = 1}, "test:1: attempt to compare two table values")
    setivalue(s2v(L, frame3.func + 1), 1)
    expect_raise(t, L, RaiseCase.{kind = .Order, reg = 0, reg2 = 1}, "test:1: attempt to compare number with table")
    leave_frame(L)

    frame4 := enter_frame(t, L, "for i = 'a', 2 do end")?
    stop_at(frame4, pc_of(frame4.p, .OP_FORPREP))
    setsvalue2s(L, frame4.func + 1, luaS_new(L, "a") or_else abort_state("no memory"))
    set_table_register(L, 1)
    expect_raise(
        t,
        L,
        RaiseCase.{kind = .For, reg = 0, op = "initial value"},
        "test:1: bad 'for' initial value (number expected, got string)"
    )
    expect_raise(
        t,
        L,
        RaiseCase.{kind = .For, reg = 1, op = "limit"},
        "test:1: bad 'for' limit (number expected, got table)"
    )
    leave_frame(L)

    // 1.5 | 2 on two temporaries: the float has no integer, and is named first (nothing names it)
    frame5 := enter_frame(t, L, "local a, b = 1.5, 2; local c = a | b")?
    stop_at(frame5, pc_of(frame5.p, .OP_MMBIN))
    setfltvalue(s2v(L, frame5.func + 1), 1.5)
    setivalue(s2v(L, frame5.func + 2), 2)
    expect_raise(
        t,
        L,
        RaiseCase.{kind = .ToInt, reg = 0, reg2 = 1},
        "test:1: number (local 'a') has no integer representation"
    )
    // the integer converts, so the second, the float, is named
    expect_raise(
        t,
        L,
        RaiseCase.{kind = .ToInt, reg = 1, reg2 = 0},
        "test:1: number (local 'a') has no integer representation"
    )
    leave_frame(L)
    close_counted(t, counted)
    return .Ok
}

/** With no Lua function running, messages get no position and values no names. */
raises_without_a_lua_frame #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    base := L.ci
    setnilvalue2s(L, L.top.p)
    setivalue(s2v(L, L.top.p + 1), 1)
    L.top.p += 2
    // registers of base_ci: slot 1 and 2
    expect_raise(t, L, RaiseCase.{kind = .Type, reg = 0, op = "index"}, "attempt to index a nil value")
    expect_raise(t, L, RaiseCase.{kind = .Call, reg = 1}, "attempt to call a number value")
    expect_raise(t, L, RaiseCase.{kind = .Order, reg = 0, reg2 = 1}, "attempt to compare nil with number")
    testing.expect(t, L.ci == base, "the base call still runs")
    close_counted(t, counted)
    return .Ok
}

/** The error for a global declared twice names the constant, or "?" (luaG_errnnil). */
raises_already_defined #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    _ = require_parse(t, L, "return 'g'")?
    cl := clLvalue(s2v(L, L.top.p - 1))
    k : i32 = 0
    proto := bit_cast[ptr[mut Proto]](cl.p)
    for i in 0..<proto.k.count {
        if ttisstring(&proto.k[i]) {
            k = cast[i32](i) + 1
        }
    }
    testing.require(t, k > 0, "a string constant")?
    top := L.top.p
    expect_errnnil(t, L, cl, k, "global 'g' already defined")
    expect_errnnil(t, L, cl, 0, "global '?' already defined")
    L.top.p = top
    close_counted(t, counted)
    return .Ok
}

/** luaG_errnnil's arguments, for raise_errnnil. */
ErrnnilCase :: struct {
    cl : ptr[mut LClosure],
    k : i32,
}

/** A Pfunc raising luaG_errnnil with ud's arguments (an ErrnnilCase). */
raise_errnnil :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c := cast[ptr[mut ErrnnilCase]](ud)
    return .Error(luaG_errnnil(L, c.cl, c.k))
}

/** Raises luaG_errnnil(cl, k), expecting message. */
expect_errnnil :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    cl #escaping : ptr[mut LClosure],
    k : i32,
    message : string,
    location := #caller_location
) {
    c := ErrnnilCase.{cl = cl, k = k}
    testing.expect_eq(t, luaD_rawrunprotected(L, raise_errnnil, cast[rawptr](&c)), LUA_ERRRUN, "raises", location)
    testing.expect_eq(t, parse_message(L), message, "the message", location)
}

/** lua_getstack counts levels from the running call down to the base, which isn't one. */
gets_stack_levels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    ar : lua_Debug
    testing.expect_eq(t, lua_getstack(L, 0, &ar), 0, "the base call isn't a level")
    frame := enter_frame(t, L, "local x = 1")?
    testing.expect_eq(t, lua_getstack(L, -1, &ar), 0, "a negative level")
    testing.expect_eq(t, lua_getstack(L, 1, &ar), 0, "past the last")
    testing.expect_eq(t, lua_getstack(L, 0, &ar), 1, "the running call")
    testing.expect(t, ar.i_ci == frame.ci, "is level 0")
    leave_frame(L)
    close_counted(t, counted)
    return .Ok
}

/** lua_getinfo on a running Lua call: its source, line, name and the rest. */
gets_info_of_a_call #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    frame := enter_frame(t, L, "local x\n\nlocal y = 2\nreturn y\n")?
    stop_at(frame, pc_of(frame.p, .OP_LOADI))
    ar : lua_Debug
    testing.require(t, lua_getstack(L, 0, &ar) == 1, "level 0")?
    top := L.top.p
    testing.expect_eq(t, lua_getinfo(L, "Slnut", &ar) or_else -1, 1, "every option known")
    testing.expect_eq(t, ar.source, "=test", "the chunk's name")
    testing.expect_eq(t, ar.srclen, 5, "its length")
    testing.expect_eq(t, cstr_string(ar.short_src), "test", "short_src as luaO_chunkid writes it")
    testing.expect_eq(t, ar.what, "main", "a main chunk")
    testing.expect_eq(t, ar.linedefined, 0, "linedefined")
    testing.expect_eq(t, ar.lastlinedefined, 0, "lastlinedefined")
    testing.expect_eq(t, ar.currentline, 3, "stopped at local y = 2")
    testing.expect(t, ar.name is_none, "called from C: no name")
    testing.expect_eq(t, ar.namewhat, "", "nor what it is")
    testing.expect_eq(t, ar.nups, cast[u8](1), "_ENV")
    testing.expect_eq(t, ar.nparams, cast[u8](0), "no parameters")
    testing.expect_eq(t, ar.isvararg, cast[u8](1), "a main chunk is vararg")
    testing.expect_eq(t, ar.istailcall, cast[u8](0), "not a tail call")
    testing.expect_eq(t, ar.extraargs, cast[u8](0), "no __call")
    testing.expect_eq(t, L.top.p, top, "nothing pushed")
    testing.expect_eq(t, lua_getinfo(L, "Sx", &ar) or_else -1, 0, "x is no option")
    testing.expect_eq(t, lua_getinfo(L, "f", &ar) or_else -1, 1, "f")
    testing.expect_eq(t, L.top.p, top + 1, "pushes the function")
    testing.expect(t, bit_cast[rawptr](clLvalue(s2v(L, top)).p) == cast[rawptr](frame.p), "the running one")
    L.top.p = top
    // a '\0' ends the options, as upstream's C string
    testing.expect_eq(t, lua_getinfo(L, "l\u{0}f", &ar) or_else -1, 1, "l, then the end")
    testing.expect_eq(t, L.top.p, top, "f after the '\\0' isn't read")
    leave_frame(L)
    close_counted(t, counted)
    return .Ok
}

/** lua_getinfo with '>' on functions: a main chunk, a Lua function, a C function; and 'L', the active lines. */
gets_info_of_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    ar : lua_Debug
    _ = require_parse(t, L, "local x\n\nlocal y = 2\nreturn y\n")?
    top := L.top.p
    testing.expect_eq(t, lua_getinfo(L, ">SuL", &ar) or_else -1, 1, "known options")
    testing.expect_eq(t, L.top.p, top, "pops the function, pushes its lines")
    lines := hvalue(s2v(L, top - 1))
    v : TValue
    // as lua.exe's debug.getinfo(f, "L").activelines: 1, 3, 4
    for line in 1..<7 {
        tag := luaH_getint(lines, cast[lua_Integer](line), &v)
        has := !tagisempty(tag)
        testing.expect_eq(t, has, line == 1 || line == 3 || line == 4, "active as lua.exe says")
    }
    testing.expect_eq(t, ar.what, "main", "a main chunk")
    testing.expect_eq(t, ar.isvararg, cast[u8](1), "vararg")
    L.top.p -= 1

    testing.require(
        t,
        parse_chunk(L, "local function g(a, b) return a end return g", "@some/file.lua") == LUA_OK,
        "parses"
    )?
    main := parsed_proto(L)
    g := luaF_newLclosure(L, 0) or_else abort_state("no memory")
    g.p = nested(main, 0)
    setclLvalue2s(L, L.top.p - 1, g)
    testing.expect_eq(t, lua_getinfo(L, ">Su", &ar) or_else -1, 1, "known options")
    testing.expect_eq(t, ar.source, "@some/file.lua", "the file")
    testing.expect_eq(t, cstr_string(ar.short_src), "some/file.lua", "without its @")
    testing.expect_eq(t, ar.what, "Lua", "a Lua function")
    testing.expect_eq(t, ar.linedefined, 1, "linedefined")
    testing.expect_eq(t, ar.lastlinedefined, 1, "lastlinedefined")
    testing.expect_eq(t, ar.nups, cast[u8](0), "no upvalues")
    testing.expect_eq(t, ar.nparams, cast[u8](2), "a and b")
    testing.expect_eq(t, ar.isvararg, cast[u8](0), "not vararg")

    setfvalue(s2v(L, L.top.p), lua_gethookcount_as_cfunction)
    L.top.p += 1
    testing.expect_eq(t, lua_getinfo(L, ">SuL", &ar) or_else -1, 1, "known options")
    testing.expect_eq(t, ar.source, "=[C]", "a C function's source")
    testing.expect_eq(t, ar.srclen, 4, "its length")
    testing.expect_eq(t, cstr_string(ar.short_src), "[C]", "short_src")
    testing.expect_eq(t, ar.what, "C", "C")
    testing.expect_eq(t, ar.linedefined, -1, "no lines")
    testing.expect_eq(t, ar.nups, cast[u8](0), "a light function has no upvalues")
    testing.expect_eq(t, ar.isvararg, cast[u8](1), "C functions are vararg")
    testing.expect(t, ttisnil(s2v(L, L.top.p - 1)), "'L' pushes nil for a C function")
    close_counted(t, counted)
    return .Ok
}

/** A light C function for the tests. */
lua_gethookcount_as_cfunction :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return .Ok(0)
}

/** Locals by number: named ones, temporaries, varargs below the function, and parameters of a function not running. */
gets_and_sets_locals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    frame := enter_frame(t, L, "local x = 1; local y = 2; return x + y", 3)?
    stop_at(frame, pc_of(frame.p, .OP_ADD))
    setivalue(s2v(L, frame.func + 1), 10)
    setivalue(s2v(L, frame.func + 2), 20)
    ar : lua_Debug
    testing.require(t, lua_getstack(L, 0, &ar) == 1, "level 0")?
    top := L.top.p
    testing.expect_eq(t, lua_getlocal(L, &ar, 1) or_else "", "x", "local 1")
    testing.expect_eq(t, ivalue(s2v(L, L.top.p - 1)), 10, "pushed")
    testing.expect_eq(t, lua_getlocal(L, &ar, 2) or_else "", "y", "local 2")
    testing.expect_eq(t, ivalue(s2v(L, L.top.p - 1)), 20, "pushed")
    L.top.p = top
    size := cast[i32](frame.p.maxstacksize)
    testing.expect_eq(t, lua_getlocal(L, &ar, 3) or_else "", "(temporary)", "a register past the locals")
    L.top.p = top
    testing.expect(t, lua_getlocal(L, &ar, size + 1) is_none, "past the top")
    testing.expect_eq(t, L.top.p, top, "nothing pushed")
    testing.expect(t, lua_getlocal(L, &ar, 0) is_none, "0 is none")
    setivalue(s2v(L, L.top.p), 99)
    L.top.p += 1
    testing.expect_eq(t, lua_setlocal(L, &ar, 2) or_else "", "y", "sets y")
    testing.expect_eq(t, L.top.p, top, "pops the value")
    testing.expect_eq(t, ivalue(s2v(L, frame.func + 2)), 99, "into y's register")
    // varargs: PF_VAHID with two extra arguments, below the function
    testing.expect(t, lua_getlocal(L, &ar, -1) is_none, "no extra arguments")
    frame.p.flag |= PF_VAHID
    frame.ci.u.l.nextraargs = 2
    pos : StkId = 0
    testing.expect_eq(t, luaG_findlocal(L, frame.ci, -1, &pos) or_else "", "(vararg)", "the first extra")
    testing.expect_eq(t, pos, frame.func - 2, "two below the function")
    testing.expect_eq(t, luaG_findlocal(L, frame.ci, -2, &pos) or_else "", "(vararg)", "the second")
    testing.expect_eq(t, pos, frame.func - 1, "one below")
    testing.expect(t, luaG_findlocal(L, frame.ci, -3, &pos) is_none, "no third")
    leave_frame(L)

    _ = require_parse(t, L, "local function g(a, b) local c end return g")?
    main := parsed_proto(L)
    g := luaF_newLclosure(L, 0) or_else abort_state("no memory")
    g.p = nested(main, 0)
    setclLvalue2s(L, L.top.p - 1, g)
    top2 := L.top.p
    testing.expect_eq(t, lua_getlocal(L, null, 1) or_else "", "a", "parameter 1")
    testing.expect_eq(t, lua_getlocal(L, null, 2) or_else "", "b", "parameter 2")
    testing.expect(t, lua_getlocal(L, null, 3) is_none, "c isn't live at the start")
    testing.expect_eq(t, L.top.p, top2, "nothing pushed")
    setivalue(s2v(L, L.top.p - 1), 1)
    testing.expect(t, lua_getlocal(L, null, 1) is_none, "not a Lua function")
    close_counted(t, counted)
    return .Ok
}

/** A hook that does nothing. */
quiet_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    return .Ok
}

/**
 * lua_sethook keeps the hook, its mask as a byte and its count, sets traps in Lua calls, and turns off with no hook.
 */
sets_hooks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    frame := enter_frame(t, L, "local x = 1")?
    lua_sethook(L, quiet_hook, LUA_MASKLINE | LUA_MASKCOUNT | 0x100, 7)
    testing.expect(t, lua_gethook(L) is_some, "the hook")
    testing.expect_eq(t, lua_gethookmask(L), LUA_MASKLINE | LUA_MASKCOUNT, "the mask, as a byte")
    testing.expect_eq(t, lua_gethookcount(L), 7, "the count")
    testing.expect_eq(t, L.hookcount, 7, "the countdown restarted")
    testing.expect_eq(t, frame.ci.u.l.trap, 1, "the Lua call traps")
    lua_sethook(L, quiet_hook, 0, 3)
    testing.expect(t, lua_gethook(L) is_none, "a mask of 0 clears the hook")
    testing.expect_eq(t, lua_gethookmask(L), 0, "and the mask")
    testing.expect_eq(t, lua_gethookcount(L), 3, "the count is kept")
    lua_sethook(L, null, LUA_MASKCALL, 0)
    testing.expect_eq(t, lua_gethookmask(L), 0, "no hook clears the mask")
    leave_frame(L)
    close_counted(t, counted)
    return .Ok
}

/** luaG_traceexec without line or count hooks turns the trap off; with a count not yet due, it only counts. */
traces_without_calling_hooks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    frame := enter_frame(t, L, "local x = 1\nlocal y = 2")?
    frame.ci.u.l.trap = 1
    L.hookmask = LUA_MASKCALL
    testing.expect_eq(t, luaG_traceexec(L, 1) or_else -1, 0, "no line or count hook: trap off")
    testing.expect_eq(t, frame.ci.u.l.trap, 0, "cleared")
    L.hookmask = LUA_MASKCOUNT
    L.basehookcount = 5
    L.hookcount = 5
    testing.expect_eq(t, luaG_traceexec(L, 1) or_else -1, 1, "count not due: trap stays")
    testing.expect_eq(t, L.hookcount, 4, "counted down")
    testing.expect_eq(t, frame.ci.u.l.savedpc, cast[u32](2), "the next instruction saved")
    // a hook that yielded last time isn't called again: the mark is erased
    L.hookmask = LUA_MASKLINE
    frame.ci.callstatus |= CIST_HOOKYIELD
    testing.expect_eq(t, luaG_traceexec(L, 2) or_else -1, 1, "keeps the trap")
    testing.expect_eq(t, frame.ci.callstatus & CIST_HOOKYIELD, cast[l_uint32](0), "the mark erased")
    // tracecall: a vararg main chunk at its start waits for VARARGPREP
    frame.ci.u.l.savedpc = 0
    testing.expect_eq(t, luaG_tracecall(L) or_else -1, 0, "vararg: hooks start at VARARGPREP")
    testing.expect_eq(t, frame.ci.u.l.trap, 1, "the trap set")
    frame.ci.u.l.savedpc = 3
    testing.expect_eq(t, luaG_tracecall(L) or_else -1, 1, "resuming: trap kept")
    L.hookmask = 0
    leave_frame(L)
    close_counted(t, counted)
    return .Ok
}

/** changedline: whether two instructions are on different lines, by deltas or, far apart, by luaG_getfuncline. */
tells_changed_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    p := require_parse(t, L, "local x = 1\nlocal y = 2\n\n\nlocal z = x + y")?
    first := pc_of(p, .OP_LOADI, 0)
    second := pc_of(p, .OP_LOADI, 1)
    add := pc_of(p, .OP_ADD)
    testing.expect_eq(t, changedline(p, first, second), 1, "line 1 to line 2")
    testing.expect_eq(t, changedline(p, add, add + 1), 0, "ADD and its MMBIN share line 5")
    testing.expect_eq(t, changedline(p, second, add), 1, "line 2 to line 5")
    close_counted(t, counted)
    return .Ok
}
