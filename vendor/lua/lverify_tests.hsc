package lua

import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of lverify.hsc, the bytecode verifier lundump runs on each function it loads, and of the VM's checks of the
 * registers' types and the to-be-closed list where they're decided at run time (lvm.hsc, ltm.hsc, lfunc.hsc, ldo.hsc).
 *
 * Upstream has no verifier: C's lua.exe loads every chunk here, and runs the malformed ones into a lua_assert (its
 * test build) or out of memory safety (its release build). So the expectations are the port's own: each malformed
 * chunk fails to load with "bad binary format (<the rule's reason>)", and its well-formed twin, one field away, loads
 * (so it's the rule that rejects it, and the chunk builder makes what it means to); each run-time check raises the
 * error upstream's VM raises for the same operation on a value of that type, or for a to-be-closed variable the
 * code misplaces (no upstream error: its asserts), the port's own message. luac's chunks (testdata/luac) all pass,
 * copied and fixed; string.dump's of the suite's files are checked by hand (the port's report).
 */

/**
 * Lua, run before each verifier test's snippet: globals that build a binary chunk from a table and load it.
 *
 * ABC, vABC, ABx, sJ and Ax make an instruction of each format (opcode numbers as lopcodes.hsc's enum: 71 RETURN0,
 * 70 RETURN...), RET0 is RETURN0. chunk{...} gives a chunk whose main function has np parameters, flag, maxstacksize ms
 * (2 by default), code, constants k (integers, floats, booleans, strings), upvalue descriptions up ({instack, idx}),
 * nested functions p (tables of the same shape), lineinfo bytes lines and absolute line information abs ({pc, line}),
 * and no source, locals or names; the main function's upvalue count is #up. try{...} loads chunk{...} as "=v" and
 * prints "OK" or the message.
 */
VERIFY_BUILDER : string :
    \\local function varint(x)
    \\  local s = string.char(x & 0x7f)
    \\  x = x >> 7
    \\  while x ~= 0 do
    \\    s = string.char((x & 0x7f) | 0x80) .. s
    \\    x = x >> 7
    \\  end
    \\  return s
    \\end
    \\function ABC(op, a, b, c, k) return op | a << 7 | (k or 0) << 15 | b << 16 | c << 24 end
    \\function vABC(op, a, b, c, k) return op | a << 7 | (k or 0) << 15 | b << 16 | c << 22 end
    \\function ABx(op, a, bx) return op | a << 7 | bx << 15 end
    \\function sJ(op, j) return op | (j + 16777215) << 7 end
    \\function Ax(op, ax) return op | ax << 7 end
    \\function RET(a, b, c, k) return ABC(70, a, b, c, k) end
    \\RET0 = ABC(71, 0, 1, 0)
    \\local function proto(f, off)
    \\  local parts = {}
    \\  local function add(s) parts[#parts + 1] = s; off = off + #s end
    \\  add("\0\0" .. string.char(f.np or 0, f.flag or 0, f.ms or 2) .. varint(#f.code))
    \\  add(string.rep("\0", (4 - off % 4) % 4))
    \\  for _, i in ipairs(f.code) do add(string.pack("<I4", i)) end
    \\  local k = f.k or {}
    \\  add(varint(#k))
    \\  for _, v in ipairs(k) do
    \\    if math.type(v) == "integer" then add("\3" .. varint(v >= 0 and 2 * v or -2 * v - 1))
    \\    elseif math.type(v) == "float" then add("\19" .. string.pack("<d", v))
    \\    elseif v == true then add("\17")
    \\    elseif v == false then add("\1")
    \\    else add((#v <= 40 and "\4" or "\20") .. varint(#v + 1) .. v .. "\0") end
    \\  end
    \\  local up = f.up or {}
    \\  add(varint(#up))
    \\  for _, u in ipairs(up) do add(string.char(u[1], u[2], 0)) end
    \\  local p = f.p or {}
    \\  add(varint(#p))
    \\  for _, sub in ipairs(p) do
    \\    local s
    \\    s, off = proto(sub, off)
    \\    parts[#parts + 1] = s
    \\  end
    \\  add("\0\0")
    \\  local lines = f.lines or ""
    \\  add(varint(#lines) .. lines)
    \\  local abs = f.abs or {}
    \\  add(varint(#abs))
    \\  if #abs > 0 then
    \\    add(string.rep("\0", (4 - off % 4) % 4))
    \\    for _, a in ipairs(abs) do add(string.pack("<i4i4", a[1], a[2])) end
    \\  end
    \\  add("\0\0")
    \\  return table.concat(parts), off
    \\end
    \\function chunk(f)
    \\  return string.dump(function() end):sub(1, 40) .. string.char(#(f.up or {})) .. (proto(f, 41))
    \\end
    \\function try(f)
    \\  local g, m = load(chunk(f), "=v", "b")
    \\  print(g and "OK" or m)
    \\  return g
    \\end

/** Setup for the verifier tests: VERIFY_BUILDER's globals. */
with_chunk_builder :: fn(L : ptr[mut lua_State]) {
    if run_chunk(L, VERIFY_BUILDER, 0) != LUA_OK {
        abort_state("the chunk builder doesn't load")
    }
}

/**
 * Operands: an opcode past the last; registers past maxstacksize, as named and as reached (LOADNIL's A + B, CONCAT's
 * A + B - 1, CALL's last result, SELF's A + 1, FORPREP's A + 2); constant, upvalue and nested function indexes past
 * their counts (ERRNNIL's Bx - 1 too); constants of the wrong type (GETFIELD's not a short string, ADDK's not a number,
 * BANDK's not an integer); CONCAT of fewer than 2 values.
 */
verifier_checks_operands #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\try{code = {RET0}}
        \\try{code = {ABC(127, 0, 0, 0), RET0}}
        \\try{code = {ABC(85, 0, 0, 0), RET0}}
        \\try{code = {ABC(0, 1, 0, 0), RET0}}
        \\try{code = {ABC(0, 2, 0, 0), RET0}}
        \\try{code = {ABC(0, 0, 2, 0), RET0}}
        \\try{code = {ABC(8, 0, 1, 0), RET0}}
        \\try{code = {ABC(8, 0, 2, 0), RET0}}
        \\try{code = {ABx(3, 0, 0), RET0}, k = {1}}
        \\try{code = {ABx(3, 0, 1), RET0}, k = {1}}
        \\try{code = {ABC(9, 0, 0, 0), RET0}, up = {{1, 0}}}
        \\try{code = {ABC(9, 0, 1, 0), RET0}, up = {{1, 0}}}
        \\try{code = {ABx(79, 0, 0), RET0}, p = {{code = {RET0}}}}
        \\try{code = {ABx(79, 0, 1), RET0}, p = {{code = {RET0}}}}
        \\try{code = {ABC(14, 0, 0, 0), RET0}, k = {"x"}}
        \\try{code = {ABC(14, 0, 0, 0), RET0}, k = {5}}
        \\try{code = {ABC(14, 0, 0, 0), RET0}, k = {string.rep("x", 50)}}
        \\try{code = {ABC(11, 0, 0, 0), RET0}, k = {true}, up = {{1, 0}}}
        \\try{code = {ABC(22, 0, 0, 0), ABC(48, 0, 0, 6), RET0}, k = {1}}
        \\try{code = {ABC(22, 0, 0, 0), ABC(48, 0, 0, 6), RET0}, k = {"1"}}
        \\try{code = {ABC(29, 0, 0, 0), ABC(48, 0, 0, 13), RET0}, k = {1}}
        \\try{code = {ABC(29, 0, 0, 0), ABC(48, 0, 0, 13), RET0}, k = {1.5}}
        \\try{code = {ABC(53, 0, 2, 0), RET0}}
        \\try{code = {ABC(53, 0, 1, 0), RET0}}
        \\try{code = {ABC(53, 1, 2, 0), RET0}}
        \\try{code = {ABx(82, 0, 1), RET0}, k = {"g"}}
        \\try{code = {ABx(82, 0, 2), RET0}, k = {"g"}}
        \\try{code = {ABC(68, 0, 1, 3), RET0}}
        \\try{code = {ABC(68, 0, 1, 4), RET0}}
        \\try{code = {ABC(20, 0, 0, 0), RET0}, k = {"m"}}
        \\try{ms = 1, code = {ABC(20, 0, 0, 0), RET0}, k = {"m"}}
        \\try{ms = 4, code = {ABx(74, 0, 1), ABC(0, 3, 3, 0), ABx(73, 0, 2), RET0}}
        \\try{ms = 2, code = {ABx(74, 0, 1), ABC(0, 1, 1, 0), ABx(73, 0, 2), RET0}}
    expected :: string.[
        "OK",
        "v: bad binary format (invalid opcode at instruction 1)",
        "v: bad binary format (invalid opcode at instruction 1)",
        "OK",
        "v: bad binary format (register out of range at instruction 1)",
        "v: bad binary format (register out of range at instruction 1)",
        "OK",
        "v: bad binary format (register out of range at instruction 1)",
        "OK",
        "v: bad binary format (constant index out of range at instruction 1)",
        "OK",
        "v: bad binary format (upvalue index out of range at instruction 1)",
        "OK",
        "v: bad binary format (function index out of range at instruction 1)",
        "OK",
        "v: bad binary format (constant not a short string at instruction 1)",
        "v: bad binary format (constant not a short string at instruction 1)",
        "v: bad binary format (constant not a short string at instruction 1)",
        "OK",
        "v: bad binary format (constant of the wrong type at instruction 1)",
        "OK",
        "v: bad binary format (constant of the wrong type at instruction 1)",
        "OK",
        "v: bad binary format (register out of range at instruction 1)",
        "v: bad binary format (register out of range at instruction 1)",
        "OK",
        "v: bad binary format (constant index out of range at instruction 1)",
        "OK",
        "v: bad binary format (register out of range at instruction 1)",
        "OK",
        "v: bad binary format (register out of range at instruction 1)",
        "OK",
        "v: bad binary format (register out of range at instruction 1)"
    ]
    return expect_snippet_after(t, with_chunk_builder, code, expected)
}

/**
 * Control flow: jumps out of the code, onto an OP_EXTRAARG, or onto an instruction that uses the top; the top used
 * with nothing setting it, set with nothing using it, or used from below where it was set; a test with no jump after
 * it; arithmetic with no MMBIN after it, an MMBIN with no arithmetic before it or with an event that's no arithmetic
 * one; a generic for whose TFORPREP jumps to another loop's TFORCALL; LFALSESKIP skipping past the end; OP_EXTRAARG
 * misplaced or missing, NEWTABLE's extra argument 0 with k set; code with no final return, or none at all.
 */
verifier_checks_control_flow #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\try{code = {sJ(56, 0), RET0}}
        \\try{code = {sJ(56, 5), RET0}}
        \\try{code = {sJ(56, -2), RET0}}
        \\try{code = {sJ(56, 2), ABx(4, 0, 0), Ax(84, 0), RET0}, k = {1}}
        \\try{code = {sJ(56, 1), ABx(4, 0, 0), Ax(84, 0), RET0}, k = {1}}
        \\try{code = {sJ(56, 2), ABC(68, 0, 1, 0), RET(0, 0, 0), RET0}}
        \\try{code = {sJ(56, 1), ABC(68, 0, 1, 0), RET(0, 0, 0), RET0}}
        \\try{code = {ABC(68, 0, 0, 1), RET0}}
        \\try{code = {ABC(68, 0, 1, 0), RET0}}
        \\try{code = {ABC(68, 1, 1, 0), ABC(68, 0, 0, 1), RET0}}
        \\try{code = {ABC(68, 1, 1, 0), ABC(68, 1, 0, 1), RET0}}
        \\try{code = {ABC(57, 0, 0, 0), sJ(56, 0), RET0}}
        \\try{code = {ABC(57, 0, 0, 0), RET0, RET0}}
        \\try{code = {ABC(34, 0, 0, 0), ABC(46, 0, 0, 6), RET0}}
        \\try{code = {ABC(34, 0, 0, 0), RET0}}
        \\try{code = {ABC(46, 0, 0, 6), RET0}}
        \\try{code = {ABC(34, 0, 0, 0), ABC(46, 0, 0, 0), RET0}}
        \\try{ms = 6, code = {ABx(75, 0, 0), ABC(76, 0, 1, 0), ABx(77, 0, 2), RET(0, 1, 0, 1)}}
        \\try{ms = 6, code = {ABx(75, 0, 0), ABC(76, 1, 1, 0), ABx(77, 0, 2), RET(0, 1, 0, 1)}}
        \\try{code = {ABC(6, 0, 0, 0), ABC(7, 0, 0, 0), RET0}}
        \\try{code = {ABC(6, 0, 0, 0), RET0}}
        \\try{code = {Ax(84, 0), RET0}}
        \\try{code = {ABx(4, 0, 0), RET0}, k = {1}}
        \\try{code = {vABC(19, 0, 0, 0, 1), Ax(84, 1), RET0}}
        \\try{code = {vABC(19, 0, 0, 0, 1), Ax(84, 0), RET0}}
        \\try{code = {vABC(19, 0, 0, 0), RET0}}
        \\try{code = {ABx(1, 0, 0)}}
        \\try{code = {}}
    expected :: string.[
        "OK",
        "v: bad binary format (bad jump at instruction 1)",
        "v: bad binary format (bad jump at instruction 1)",
        "OK",
        "v: bad binary format (bad jump at instruction 1)",
        "OK",
        "v: bad binary format (bad jump at instruction 1)",
        "v: bad binary format (bad use of the top at instruction 1)",
        "v: bad binary format (bad use of the top at instruction 2)",
        "OK",
        "v: bad binary format (bad use of the top at instruction 2)",
        "OK",
        "v: bad binary format (test without a jump at instruction 1)",
        "OK",
        "v: bad binary format (arithmetic without its MMBIN at instruction 1)",
        "v: bad binary format (MMBIN without its arithmetic at instruction 1)",
        "v: bad binary format (bad metamethod event at instruction 2)",
        "OK",
        "v: bad binary format (bad generic for at instruction 1)",
        "OK",
        "v: bad binary format (bad jump at instruction 1)",
        "v: bad binary format (misplaced EXTRAARG at instruction 1)",
        "v: bad binary format (missing EXTRAARG at instruction 1)",
        "OK",
        "v: bad binary format (table size out of range at instruction 1)",
        "v: bad binary format (missing EXTRAARG at instruction 1)",
        "v: bad binary format (function without a final return)",
        "v: bad binary format (function without code)"
    ]
    return expect_snippet_after(t, with_chunk_builder, code, expected)
}

/**
 * The function as a whole: flag bits other than PF_VAHID or PF_VATAB, or both; OP_VARARGPREP missing from a vararg
 * function or in another; parameters past maxstacksize (the vararg parameter counted); a return of a PF_VAHID
 * function that isn't a RETURN with C numparams + 1, or one of another function with C not 0; a return that doesn't
 * close in a function with a TBC, a TFORPREP or a register a nested function captures; nested functions' upvalue
 * descriptions out of range; VARARG outside a vararg function or with k not PF_VATAB, GETVARG with PF_VATAB; line
 * information not one byte an instruction, absolute line information past the code, an ABSLINEINFO byte (128) with no
 * absolute entry at its pc or an absolute entry whose byte isn't one (the fuzzer's chunk, which ran ldebug's
 * luaG_getfuncline into its lua_assert). 300 instructions with an absolute entry at every pc load, and so do 300 with
 * one, at pc 0, whose lines a count hook reads (getbaseline's estimate for pc 256 is entry 1 in the default build, 84
 * in the test build: no such entry, so it starts from entry 0; C Lua fails its assertion). Nested functions are
 * checked as they load, with the same message.
 */
verifier_checks_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\try{flag = 1, code = {ABC(83, 0, 0, 0), RET(0, 1, 1)}}
        \\try{flag = 3, code = {RET0}}
        \\try{flag = 8, code = {RET0}}
        \\try{flag = 1, code = {RET(0, 1, 1)}}
        \\try{flag = 0, code = {ABC(83, 0, 0, 0), RET0}}
        \\try{flag = 1, code = {ABC(83, 0, 0, 0), ABC(83, 0, 0, 0), RET(0, 1, 1)}}
        \\try{np = 2, ms = 2, code = {RET0}}
        \\try{np = 3, ms = 2, code = {RET0}}
        \\try{np = 2, ms = 2, flag = 1, code = {ABC(83, 0, 0, 0), RET(0, 1, 3)}}
        \\try{flag = 1, code = {ABC(83, 0, 0, 0), RET0}}
        \\try{flag = 1, code = {ABC(83, 0, 0, 0), RET(0, 1, 0)}}
        \\try{flag = 0, code = {RET(0, 1, 1)}}
        \\try{code = {ABC(55, 0, 0, 0), RET(0, 1, 0, 1)}}
        \\try{code = {ABC(55, 0, 0, 0), RET0}}
        \\try{ms = 6, code = {ABx(75, 0, 0), ABC(76, 0, 1, 0), ABx(77, 0, 2), RET0}}
        \\try{code = {ABx(79, 0, 0), RET(0, 1, 0, 1)}, p = {{code = {RET0}, up = {{1, 1}}}}}
        \\try{code = {ABx(79, 0, 0), RET0}, p = {{code = {RET0}, up = {{1, 1}}}}}
        \\try{code = {ABx(79, 0, 0), RET(0, 1, 0, 1)}, p = {{code = {RET0}, up = {{1, 2}}}}}
        \\try{code = {ABx(79, 0, 0), RET0}, p = {{code = {RET0}, up = {{0, 0}}}}}
        \\try{code = {ABx(79, 0, 0), RET0}, p = {{code = {ABC(127, 0, 0, 0), RET0}}}}
        \\try{flag = 1, code = {ABC(83, 0, 0, 0), ABC(80, 0, 0, 1), RET(0, 1, 1)}}
        \\try{code = {ABC(80, 0, 0, 1), RET0}}
        \\try{flag = 2, code = {ABC(83, 0, 0, 0), ABC(80, 0, 0, 1, 1), RET0}}
        \\try{flag = 2, code = {ABC(83, 0, 0, 0), ABC(80, 0, 0, 1), RET0}}
        \\try{flag = 1, code = {ABC(83, 0, 0, 0), ABC(81, 0, 0, 0), RET(0, 1, 1)}}
        \\try{flag = 2, code = {ABC(83, 0, 0, 0), ABC(81, 0, 0, 0), RET0}}
        \\try{code = {RET0}, lines = "\128", abs = {{0, 1}}}
        \\try{code = {RET0}, lines = "\1\1"}
        \\try{code = {RET0}, lines = "\128", abs = {{1, 1}}}
        \\try{code = {RET0}, lines = "\128"}
        \\try{code = {RET0}, lines = "\1", abs = {{0, 1}}}
        \\local long, dense, abs = {}, {}, {}
        \\for i = 1, 299 do long[i] = ABC(0, 0, 1, 0) dense[i] = "\128" abs[i] = {i - 1, i} end
        \\long[300], dense[300], abs[300] = RET0, "\128", {299, 300}
        \\try{code = long, lines = table.concat(dense), abs = abs}
        \\local sparse = try{code = long, lines = "\128" .. string.rep("\1", 299), abs = {{0, 1}}}
        \\local seen = {}
        \\debug.sethook(function()
        \\  local i = debug.getinfo(2, "fl")
        \\  if i.func == sparse then seen[#seen + 1] = i.currentline end
        \\end, "", 1)
        \\sparse()
        \\debug.sethook()
        \\print(#seen, seen[1], seen[257], seen[#seen])
    expected :: string.[
        "OK",
        "v: bad binary format (invalid function flags)",
        "v: bad binary format (invalid function flags)",
        "v: bad binary format (misplaced VARARGPREP)",
        "v: bad binary format (misplaced VARARGPREP)",
        "v: bad binary format (bad use of the top at instruction 2)",
        "OK",
        "v: bad binary format (too many parameters)",
        "v: bad binary format (too many parameters)",
        "v: bad binary format (bad vararg return at instruction 2)",
        "v: bad binary format (bad vararg return at instruction 2)",
        "v: bad binary format (bad vararg return at instruction 1)",
        "OK",
        "v: bad binary format (return without closing)",
        "v: bad binary format (return without closing)",
        "OK",
        "v: bad binary format (return without closing)",
        "v: bad binary format (upvalue register out of range)",
        "v: bad binary format (upvalue index out of range)",
        "v: bad binary format (invalid opcode at instruction 1)",
        "OK",
        "v: bad binary format (bad vararg access at instruction 1)",
        "OK",
        "v: bad binary format (bad vararg access at instruction 2)",
        "OK",
        "v: bad binary format (bad vararg access at instruction 2)",
        "OK",
        "v: bad binary format (bad line information)",
        "v: bad binary format (bad line information)",
        "v: bad binary format (bad line information)",
        "v: bad binary format (bad line information)",
        "OK",
        "OK",
        "300\t1\t257\t300"
    ]
    return expect_snippet_after(t, with_chunk_builder, code, expected)
}

/**
 * The L5 review's four chunks that stopped the VM (l5_review.md, chunks 1; review5/chunks' typeconf.lua, regtype.lua
 * and opcode.lua), in-process now: GETFIELD's constant made an integer, opcode 127 and numparams 250 (maxstacksize 2)
 * don't load; SETLIST on a register holding an integer (no static check can see a register's type) loads, and raises
 * the error indexing an integer raises. C: the first three load, and run into an access violation (or GETFIELD's
 * wild read), and the last a heap overflow.
 */
reviews_abort_cases_fail_in_process #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function varint(x)
        \\  local s = string.char(x & 0x7f)
        \\  x = x >> 7
        \\  while x ~= 0 do
        \\    s = string.char((x & 0x7f) | 0x80) .. s
        \\    x = x >> 7
        \\  end
        \\  return s
        \\end
        \\local d = string.dump(function() local t = {} return t.x end, true)
        \\local s, e = d:find("\x04\x02x\0", 1, true)
        \\print(load(d:sub(1, s - 1) .. "\x03" .. varint(2 * 0x4141414141) .. d:sub(e + 1), "=getfield", "b"))
        \\d = string.dump(load("local t = {1,2,3}\nreturn t\n"), true)
        \\print(d:sub(53, 56) == "\x13\x00\xc0\x00")
        \\local g = load(d:sub(1, 52) .. "\x01\x00\xa0\xa0" .. "\0\0\0\0" .. d:sub(61), "=setlist", "b")
        \\print(pcall(g))
        \\d = string.dump(function() local a = 1 return a end, true)
        \\print(load(d:sub(1, 48) .. string.char(127) .. d:sub(50), "=opcode", "b"))
        \\local H = string.dump(function() end):sub(1, 40)
        \\local np = H .. "\0" .. "\0\0" .. string.char(250) .. "\0\2" .. "\1\0" .. "\x47\0\1\0" .. ("\0"):rep(9)
        \\print(load(np, "=np", "b"))
    expected :: string.[
        "nil\tgetfield: bad binary format (constant not a short string at instruction 3)",
        "true",
        "false\t?:?: attempt to index a number value",
        "nil\topcode: bad binary format (invalid opcode at instruction 1)",
        "nil\tnp: bad binary format (too many parameters)"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * SETLIST's table, a register debug.setlocal can change between the constructor's NEWTABLE and its SETLIST (here from
 * a call inside the constructor): raises the error indexing it raises. Upstream: hvalue of the integer (lua_assert in
 * its test build, a wild write in its release one).
 */
setlist_checks_its_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(pcall(load("local t = {(function() debug.setlocal(2, 1, 42) return 1 end)()} return t", "=c")))
        \\print(#load("local t = {(function() return 1 end)(), 2} return t", "=c")())
    expected :: string.["false\tc:1: attempt to index a number value", "2"]
    return expect_snippet(t, code, expected)
}

/**
 * The numerical for loop's registers, which debug.setlocal can change in its body: the integer loop's counter (local
 * 1) and control variable (local 3), the float loop's control variable. The loop goes on, reading each as its number
 * whatever it holds, and the control variable is a number of the loop's type again. Upstream: chgivalue and
 * chgfltvalue change the value under another tag (lua_assert in its test build; a table with an integer for its
 * pointer in its release one).
 */
for_loop_registers_changed_by_setlocal #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\N = 0
        \\load("for i = 1, 3 do if N == 0 then debug.setlocal(1, 1, {}) end N = N + 1 if N > 5 then break end end")()
        \\print(N)
        \\T = {}
        \\load("for i = 1, 3 do T[#T + 1] = math.type(i) if #T == 1 then debug.setlocal(1, 3, {}) end end")()
        \\print(T[1], T[2])
        \\T = {}
        \\local body = "T[#T + 1] = math.type(i) if #T == 1 then debug.setlocal(1, 3, 'x') end if #T > 5 then break end"
        \\load("for i = 1.0, 3.0 do " .. body .. " end")()
        \\print(T[1], T[2])
    expected :: string.["6", "integer\tinteger", "float\tfloat"]
    return expect_snippet(t, code, expected)
}

/**
 * A function's vararg table (`...t`, made a real table by its use as a value), which debug.setlocal can change
 * before `...` reads it: raises the error indexing it raises. Upstream: hvalue of the integer.
 */
vararg_table_checked_when_read #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function f(...t)
        \\  local u = t
        \\  debug.setlocal(1, 1, 5)
        \\  return ...
        \\end
        \\print(pcall(f, 1, 2))
        \\local function g(...t)
        \\  local u = t
        \\  return ...
        \\end
        \\print(g(1, 2))
    expected :: string.["false\tsnippet:4: attempt to index a number value (local 't')", "1\t2"]
    return expect_snippet(t, code, expected)
}

/**
 * A vararg function's original function slot, below its moved frame, is the caller's "(temporary)" to debug.setlocal;
 * a return hook reads the function from it when the call returns (a RETURN, and a TAILCALL of a C function). The
 * return puts the function back first, so the hook and the results are as without the change. Upstream: clLvalue of
 * the integer (lua_assert; a wild read).
 */
vararg_return_restores_the_function_slot #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local g = load([[
        \\  local function v(...) debug.setlocal(2, 3, 42) return ... end
        \\  local function w(...) debug.setlocal(2, 5, 42) return select(1, ...) end
        \\  local r1, r2 = v(1, 2)
        \\  local s1, s2 = w(3, 4)
        \\  return r1, r2, s1, s2
        \\]])
        \\local returns = 0
        \\debug.sethook(function() returns = returns + 1 end, "r")
        \\local a, b, c, d = g()
        \\debug.sethook()
        \\print(a, b, c, d, returns > 3)
    expected :: string.["1\t2\t3\t4\ttrue"]
    return expect_snippet(t, code, expected)
}

/**
 * To-be-closed variables a binary chunk misplaces, which the verifier lets through (it doesn't follow the flow): a
 * TBC at or below one still open, a C function's call whose frame would hold an open one, and a TAILCALL with one
 * open each raise, and the error's unwinding closes the variable; a Lua function's call whose frame holds one writes
 * over it, and the close finds the callee's local (a number, no __close); a TAILCALL closing a captured register
 * above its call's top runs as upstream's release build. Upstream: lua_assert (in luaF_newtbcupval, OP_TAILCALL and
 * luaF_closeupval), or a C function's api_checkpop; in its release build, a negative delta in the list's links.
 */
misplaced_to_be_closed_variables_raise #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\X = setmetatable({}, {__close = function() print("closed") end})
        \\F = function(a) local b, c, d = 1, 2, 3 return a end
        \\local up = {{1, 0}}
        \\local g = try{ms = 3, up = up, k = {"X"},
        \\  code = {ABC(11, 1, 0, 0), ABC(55, 1, 0, 0), ABC(11, 0, 0, 0), ABC(55, 0, 0, 0), RET(0, 1, 0, 1)}}
        \\print(pcall(g))
        \\g = try{ms = 3, up = up, k = {"X"},
        \\  code = {ABC(11, 1, 0, 0), ABC(55, 1, 0, 0), ABC(55, 1, 0, 0), RET(0, 1, 0, 1)}}
        \\print(pcall(g))
        \\for _, callee in ipairs({"error", "F"}) do
        \\  g = try{ms = 4, up = up, k = {"X", callee, "boom"},
        \\    code = {ABC(11, 2, 0, 0), ABC(55, 2, 0, 0), ABC(11, 0, 0, 1),
        \\      ABx(3, 1, 2), ABC(68, 0, 2, 1), RET(0, 1, 0, 1)}}
        \\  print(pcall(g))
        \\end
        \\g = try{ms = 4, up = up, k = {"X", "print"},
        \\  code = {ABC(11, 2, 0, 0), ABC(55, 2, 0, 0), ABC(11, 0, 0, 1), ABC(69, 0, 1, 0, 1), RET(0, 0, 0, 1)}}
        \\print(pcall(g))
        \\g = try{ms = 4, up = up, k = {"print"}, p = {{code = {RET0}, up = {{1, 3}}}},
        \\  code = {ABx(79, 2, 0), ABC(11, 0, 0, 0), ABC(69, 0, 1, 0, 1), RET(0, 0, 0, 1)}}
        \\print(pcall(g))
    expected :: string.[
        "OK",
        "closed",
        "false\t?:?: to-be-closed variable out of order",
        "OK",
        "closed",
        "false\t?:?: to-be-closed variable out of order",
        "OK",
        "closed",
        "false\t?:?: call over a pending to-be-closed variable",
        "OK",
        "false\t?:?: attempt to call a nil value (metamethod 'close')",
        "OK",
        "closed",
        "false\t?:?: tail call with a pending to-be-closed variable",
        "OK",
        "",
        "true"
    ]
    return expect_snippet_after(t, with_chunk_builder, code, expected)
}

/** Loads chunk (kept by the caller till the state closes) copied and fixed, expecting both to load. */
expect_loads_both_ways :: fn(t : ptr[mut testing.T], name : string, chunk : u8[], location := #caller_location) {
    copy :: strings.clone(text_of(chunk)) or_else abort_state("no memory")
    defer strings.free_string(copy)
    L := state_for_tests() or_else {
        testing.fail(t, "a state", location)
        return void
    }
    defer lua_close(L)
    testing.note(t, "%", name)
    defer testing.end_note(t)
    status := load_bytes(L, copy, "=c", "b")
    testing.expect_eq(t, status, LUA_OK, top_message(L), location)
    test_done(lua_settop(L, 0))
    status = load_bytes(L, copy, "=c", "B")
    testing.expect_eq(t, status, LUA_OK, top_message(L), location)
}

/** Every chunk luac made in testdata/luac, whole and stripped, passes the verifier, copied ("b") and fixed ("B"). */
luacs_chunks_pass_the_verifier #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_loads_both_ways(t, "arith", #file_data("testdata/luac/arith.luac"))
    expect_loads_both_ways(t, "arith.s", #file_data("testdata/luac/arith.s.luac"))
    expect_loads_both_ways(t, "bigk", #file_data("testdata/luac/bigk.luac"))
    expect_loads_both_ways(t, "bigk.s", #file_data("testdata/luac/bigk.s.luac"))
    expect_loads_both_ways(t, "bigtables", #file_data("testdata/luac/bigtables.luac"))
    expect_loads_both_ways(t, "bigtables.s", #file_data("testdata/luac/bigtables.s.luac"))
    expect_loads_both_ways(t, "calls", #file_data("testdata/luac/calls.luac"))
    expect_loads_both_ways(t, "calls.s", #file_data("testdata/luac/calls.s.luac"))
    expect_loads_both_ways(t, "close", #file_data("testdata/luac/close.luac"))
    expect_loads_both_ways(t, "close.s", #file_data("testdata/luac/close.s.luac"))
    expect_loads_both_ways(t, "closures", #file_data("testdata/luac/closures.luac"))
    expect_loads_both_ways(t, "closures.s", #file_data("testdata/luac/closures.s.luac"))
    expect_loads_both_ways(t, "closures.s.full", #file_data("testdata/luac/closures.s.full.luac"))
    expect_loads_both_ways(t, "compare", #file_data("testdata/luac/compare.luac"))
    expect_loads_both_ways(t, "compare.s", #file_data("testdata/luac/compare.s.luac"))
    expect_loads_both_ways(t, "constants", #file_data("testdata/luac/constants.luac"))
    expect_loads_both_ways(t, "constants.s", #file_data("testdata/luac/constants.s.luac"))
    expect_loads_both_ways(t, "dump", #file_data("testdata/luac/dump.luac"))
    expect_loads_both_ways(t, "dump.s", #file_data("testdata/luac/dump.s.luac"))
    expect_loads_both_ways(t, "edges", #file_data("testdata/luac/edges.luac"))
    expect_loads_both_ways(t, "edges.s", #file_data("testdata/luac/edges.s.luac"))
    expect_loads_both_ways(t, "fixline", #file_data("testdata/luac/fixline.luac"))
    expect_loads_both_ways(t, "fixline.s", #file_data("testdata/luac/fixline.s.luac"))
    expect_loads_both_ways(t, "globals55", #file_data("testdata/luac/globals55.luac"))
    expect_loads_both_ways(t, "globals55.s", #file_data("testdata/luac/globals55.s.luac"))
    expect_loads_both_ways(t, "lines", #file_data("testdata/luac/lines.luac"))
    expect_loads_both_ways(t, "lines.s", #file_data("testdata/luac/lines.s.luac"))
    expect_loads_both_ways(t, "loops", #file_data("testdata/luac/loops.luac"))
    expect_loads_both_ways(t, "loops.s", #file_data("testdata/luac/loops.s.luac"))
    expect_loads_both_ways(t, "manyk", #file_data("testdata/luac/manyk.luac"))
    expect_loads_both_ways(t, "manyk.s", #file_data("testdata/luac/manyk.s.luac"))
    expect_loads_both_ways(t, "ops_misc", #file_data("testdata/luac/ops_misc.luac"))
    expect_loads_both_ways(t, "ops_misc.s", #file_data("testdata/luac/ops_misc.s.luac"))
    expect_loads_both_ways(t, "tables", #file_data("testdata/luac/tables.luac"))
    expect_loads_both_ways(t, "tables.s", #file_data("testdata/luac/tables.s.luac"))
    expect_loads_both_ways(t, "varargs55", #file_data("testdata/luac/varargs55.luac"))
    expect_loads_both_ways(t, "varargs55.s", #file_data("testdata/luac/varargs55.s.luac"))
    return .Ok
}

/**
 * string.dump of functions of every shape the parser makes (varargs with hidden arguments and with a vararg table,
 * to-be-closed variables, generic and numerical loops, captured locals, constructors past 50 items, methods, globals
 * declared, long and short constants, more than 255 constants), whole and stripped, loads back through the verifier.
 */
dumps_of_parsed_functions_pass_the_verifier #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local src = {
        \\  "local a, b <const> = ... return a, b",
        \\  "local function f(...t) local u = t; t.x = 1 return t.n, ... end return f(1, 2)",
        \\  "local function f(x, ...) return select('#', ...), ... end return f(1, 2, 3)",
        \\  "do local x <close> = setmetatable({}, {__close = function() end}) end return 1",
        \\  "local s = 0 for k, v in pairs({1, 2}) do s = s + v end for i = 10, 1, -2 do s = s + i end return s",
        \\  "local x = 1 local function g() x = x + 1 return x end return g()",
        \\  "local t = {" .. string.rep("1, ", 60) .. "f = 2, [3] = 4, ...} return #t",
        \\  "local o = {m = function(self, y) return y end} return o:m(3), o.m(o, 4)",
        \\  "global none; global x = 1; return x",
        \\  "local t = {} for i = 1, 300 do t[i] = 'k' .. i end return t",
        \\}
        \\local consts = {}
        \\for i = 1, 300 do consts[i] = "c" .. i end
        \\src[#src + 1] = "return {" .. table.concat(consts, " = 1, ") .. " = 1}"
        \\local bad = 0
        \\for i, s in ipairs(src) do
        \\  local f = assert(load(s, "=s" .. i))
        \\  for _, strip in ipairs({false, true}) do
        \\    local g, m = load(string.dump(f, strip), "=d", "b")
        \\    if not g then print(i, strip, m) bad = bad + 1 end
        \\  end
        \\end
        \\print(#src, bad)
    expected :: string.["11\t0"]
    return expect_snippet(t, code, expected)
}
