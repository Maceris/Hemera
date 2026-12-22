package lua

import runtime from "base:runtime"
import hashing from "std:hashing"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"

/*
 * luac.c's listing (PrintFunction and its helpers) from Lua 5.5.1, translated to Hemera (README.md). Under
 * LICENSE.txt, as upstream is. Test-only: it prints a parsed chunk's functions as `luac -l -l` does, and the tests
 * below compare that byte for byte with the listings the C build's luac gave (testdata/luac), which checks the lexer,
 * parser and code generator together.
 */

/*
 ** print bytecodes
 */

/**
 * Element i of view, one of a Proto's arrays, ending the program when i is outside it.
 *
 * Bounds: upstream trusts each array's size field, which is the view's count here, and the indexes the code holds.
 */
listing_at :: fn[T](view : T[], i : i32) -> ptr[T] {
    if i < 0 || cast[usize](i) >= view.count {
        abort_state("luac listing: an index outside a Proto's array")
    }
    return &view[cast[usize](i)]
}

/** Element i of view, which a test is filling, ending the program when i is outside it (`// Bounds:`). */
hand_at :: fn[T](view : mut T[], i : usize) -> ptr[mut T] {
    if i >= view.count {
        abort_state("hand_proto: an index outside its array")
    }
    return &view[i]
}

/** Upvalue x of f's name, or "-" when f was stripped of it (UPVALNAME). */
UPVALNAME :: fn(f : ptr[Proto], x : i32) -> string {
    name :: listing_at(f.upvalues, x).name
    return if name is_some { getstring(bit_cast[ptr[mut TString]](name)) } else { "-" }
}

/**
 * Event i's name, like "__add" (eventname).
 *
 * @param g The state whose tmname is read.
 * @param i A TMS value, below TM_N, as an MMBIN's C holds.
 */
// Upstream: reads the global tmname luac's pmain sets from G(L); the state is a parameter here
eventname :: fn(g : ptr[global_State], i : i32) -> string {
    if i < 0 || cast[usize](i) >= g.tmname.count {
        return "?" // Bounds: an MMBIN's C is a TMS, which the code generator makes below TM_N
    }
    return getstring(bit_cast[ptr[mut TString]](g.tmname[cast[usize](i)]))
}

/**
 * Appends pointer p as the C library's %p writes it (VOID and %p).
 *
 * Upstream: printf's %p, whose form is the C library's; written here as the Windows C library writes it, 16 hex digits
 * in capitals, which the tests' normalization replaces on both sides anyway.
 */
print_pointer :: fn(out : ptr[mut strings.Builder], p : ptr[Proto]) {
    strings.builder_append_format(out, "%{016X}", p)
}

/**
 * Appends ts's bytes in double quotes, escaping quotes, backslashes and the control characters C names, and every
 * other byte that isn't printable ASCII as a backslash and three decimal digits.
 */
// Upstream: printf to stdout; every Print function appends to out here
PrintString :: fn(out : ptr[mut strings.Builder], ts : ptr[TString]) {
    // Upstream: s and n=tsslen(ts) walked by index; getstr's view has tsslen bytes
    strings.builder_append(out, "\"")
    for byte in getstr(ts) {
        c :: cast[i32](byte)
        switch c {
            // Upstream: C's character constants; their codes here, as the cases are i32s
            case 0x22: strings.builder_append(out, "\\\"") // '"'
            case 0x5c: strings.builder_append(out, "\\\\") // '\\'
            case 0x07: strings.builder_append(out, "\\a")
            case 0x08: strings.builder_append(out, "\\b")
            case 0x0c: strings.builder_append(out, "\\f")
            case 0x0a: strings.builder_append(out, "\\n")
            case 0x0d: strings.builder_append(out, "\\r")
            case 0x09: strings.builder_append(out, "\\t")
            case 0x0b: strings.builder_append(out, "\\v")
            case _:
                // Upstream: isprint in the C locale, which luac never changes: ' ' to '~'
                if c >= 0x20 && c <= 0x7e {
                    strings.builder_append_byte(out, cast[u8](c))
                }
                else {
                    strings.builder_append_format(out, "\\%{03}", c)
                }
        }
    }
    strings.builder_append(out, "\"")
}

/** Appends constant i of f's type letter and a tab: N, B, F, I or S, or "?" and its tag for no constant's. */
PrintType :: fn(out : ptr[mut strings.Builder], f : ptr[Proto], i : i32) {
    o :: listing_at(f.k, i)
    tag :: ttypetag(o)
    // Upstream: a switch on the LUA_V* tags
    if tag == cast[i32](LUA_VNIL) {
        strings.builder_append(out, "N")
    }
    else if tag == cast[i32](LUA_VFALSE) || tag == cast[i32](LUA_VTRUE) {
        strings.builder_append(out, "B")
    }
    else if tag == cast[i32](LUA_VNUMFLT) {
        strings.builder_append(out, "F")
    }
    else if tag == cast[i32](LUA_VNUMINT) {
        strings.builder_append(out, "I")
    }
    else if tag == cast[i32](LUA_VSHRSTR) || tag == cast[i32](LUA_VLNGSTR) {
        strings.builder_append(out, "S")
    }
    else {
        // cannot happen
        strings.builder_append_format(out, "?%", tag)
    }
    strings.builder_append(out, "\t")
}

/**
 * Appends constant i of f as Lua would write it: nil, true, false, a float as "%.15g" with ".0" after it when that
 * looks like an integer, an integer, or a string quoted by PrintString.
 */
PrintConstant :: fn(out : ptr[mut strings.Builder], f : ptr[Proto], i : i32) {
    o :: listing_at(f.k, i)
    tag :: ttypetag(o)
    // Upstream: a switch on the LUA_V* tags
    if tag == cast[i32](LUA_VNIL) {
        strings.builder_append(out, "nil")
    }
    else if tag == cast[i32](LUA_VFALSE) {
        strings.builder_append(out, "false")
    }
    else if tag == cast[i32](LUA_VTRUE) {
        strings.builder_append(out, "true")
    }
    else if tag == cast[i32](LUA_VNUMFLT) {
        // Upstream: sprintf into a char[100] with LUA_NUMBER_FMT, "%.15g"
        start :: strings.builder_string(out).count
        strings.builder_append_format(out, "%{.15g}", fltvalue(o))
        written :: strings.builder_string(out)
        // buff[strspn(buff,"-0123456789")]=='\0': only a sign and digits, so it reads back as an integer
        looks_integral := true
        for j in start..<written.count {
            c :: written[j]
            if c != '-' && (c < '0' || c > '9') {
                looks_integral = false
                break
            }
        }
        if looks_integral {
            strings.builder_append(out, ".0")
        }
    }
    else if tag == cast[i32](LUA_VNUMINT) {
        strings.builder_append_format(out, "%", ivalue(o)) // LUA_INTEGER_FMT, "%lld"
    }
    else if tag == cast[i32](LUA_VSHRSTR) || tag == cast[i32](LUA_VLNGSTR) {
        PrintString(out, tsvalue(o))
    }
    else {
        // cannot happen
        strings.builder_append_format(out, "?%", tag)
    }
}

// Upstream: COMMENT, which upstream also pastes into format strings; the format strings say "\t; " themselves here
COMMENT :: "\t; "

/** The Ax of the instruction after pc in code: an EXTRAARG's argument (EXTRAARG). */
EXTRAARG :: fn(code : Instruction[], pc : i32) -> i32 {
    return GETARG_Ax(listing_at(code, pc + 1)^)
}

/** An EXTRAARG's argument in units of MAXARG_C + 1, as NEWTABLE and SETLIST scale it (EXTRAARGC). */
EXTRAARGC :: fn(code : Instruction[], pc : i32) -> i32 {
    return EXTRAARG(code, pc) * (MAXARG_C + 1)
}

/** "k" when the instruction's k bit is set, else "" (ISK). */
ISK :: fn(isk : i32) -> string {
    return if isk != 0 { "k" } else { "" }
}

/**
 * Appends a line for each of f's instructions: its number from 1, its line ("[-]" without line information), its
 * opcode's name padded to 9, its arguments, and for many a comment after "\t; " saying what they mean.
 *
 * @param g The state, for the events' names MMBIN's comments give.
 */
PrintCode :: fn(out : ptr[mut strings.Builder], g : ptr[global_State], f : ptr[Proto]) {
    code :: f.code
    n :: f.sizecode
    for pc in 0..<n {
        i :: listing_at(code, pc)^
        o :: GET_OPCODE(i)
        a :: GETARG_A(i)
        /*
         * Upstream: GETARG_B and the others, whose check_exp of the instruction's format is off in luac's build; it's
         * on here (LUAI_ASSERT), and each instruction has only some of these fields, so they're read unchecked
         */
        b :: cast[i32](getarg(i, POS_B, SIZE_B))
        c :: cast[i32](getarg(i, POS_C, SIZE_C))
        ax :: cast[i32](getarg(i, POS_Ax, SIZE_Ax))
        bx :: cast[i32](getarg(i, POS_Bx, SIZE_Bx))
        sb :: sC2int(b)
        sc :: sC2int(c)
        vb :: cast[i32](getarg(i, POS_vB, SIZE_vB))
        vc :: cast[i32](getarg(i, POS_vC, SIZE_vC))
        sbx :: bx - OFFSET_sBx
        isk :: GETARG_k(i)
        line :: luaG_getfuncline(f, pc)
        strings.builder_append_format(out, "\t%\t", pc + 1)
        if line > 0 {
            strings.builder_append_format(out, "[%]\t", line)
        }
        else {
            strings.builder_append(out, "[-]\t")
        }
        strings.builder_append_format(out, "%{<9}\t", opnames[cast[usize](o)])
        switch o {
            case .OP_MOVE: strings.builder_append_format(out, "% %", a, b)
            case .OP_LOADI: strings.builder_append_format(out, "% %", a, sbx)
            case .OP_LOADF: strings.builder_append_format(out, "% %", a, sbx)
            case .OP_LOADK:
                strings.builder_append_format(out, "% %", a, bx)
                strings.builder_append(out, COMMENT)
                PrintConstant(out, f, bx)
            case .OP_LOADKX:
                strings.builder_append_format(out, "%", a)
                strings.builder_append(out, COMMENT)
                PrintConstant(out, f, EXTRAARG(code, pc))
            case .OP_LOADFALSE: strings.builder_append_format(out, "%", a)
            case .OP_LFALSESKIP: strings.builder_append_format(out, "%", a)
            case .OP_LOADTRUE: strings.builder_append_format(out, "%", a)
            case .OP_LOADNIL:
                strings.builder_append_format(out, "% %", a, b)
                strings.builder_append_format(out, "\t; % out", b + 1)
            case .OP_GETUPVAL:
                strings.builder_append_format(out, "% %", a, b)
                strings.builder_append_format(out, "\t; %", UPVALNAME(f, b))
            case .OP_SETUPVAL:
                strings.builder_append_format(out, "% %", a, b)
                strings.builder_append_format(out, "\t; %", UPVALNAME(f, b))
            case .OP_GETTABUP:
                strings.builder_append_format(out, "% % %", a, b, c)
                strings.builder_append_format(out, "\t; %", UPVALNAME(f, b))
                strings.builder_append(out, " ")
                PrintConstant(out, f, c)
            case .OP_GETTABLE: strings.builder_append_format(out, "% % %", a, b, c)
            case .OP_GETI: strings.builder_append_format(out, "% % %", a, b, c)
            case .OP_GETFIELD:
                strings.builder_append_format(out, "% % %", a, b, c)
                strings.builder_append(out, COMMENT)
                PrintConstant(out, f, c)
            case .OP_SETTABUP:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                strings.builder_append_format(out, "\t; %", UPVALNAME(f, a))
                strings.builder_append(out, " ")
                PrintConstant(out, f, b)
                if isk != 0 {
                    strings.builder_append(out, " ")
                    PrintConstant(out, f, c)
                }
            case .OP_SETTABLE:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                if isk != 0 {
                    strings.builder_append(out, COMMENT)
                    PrintConstant(out, f, c)
                }
            case .OP_SETI:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                if isk != 0 {
                    strings.builder_append(out, COMMENT)
                    PrintConstant(out, f, c)
                }
            case .OP_SETFIELD:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                strings.builder_append(out, COMMENT)
                PrintConstant(out, f, b)
                if isk != 0 {
                    strings.builder_append(out, " ")
                    PrintConstant(out, f, c)
                }
            case .OP_NEWTABLE:
                strings.builder_append_format(out, "%1 %2 %3%4", a, vb, vc, ISK(isk))
                strings.builder_append_format(out, "\t; %", vc + EXTRAARGC(code, pc))
            case .OP_SELF:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                if isk != 0 {
                    strings.builder_append(out, COMMENT)
                    PrintConstant(out, f, c)
                }
            case .OP_ADDI: strings.builder_append_format(out, "% % %", a, b, sc)
            case .OP_ADDK, .OP_SUBK, .OP_MULK, .OP_MODK, .OP_POWK, .OP_DIVK, .OP_IDIVK, .OP_BANDK, .OP_BORK, .OP_BXORK:
                strings.builder_append_format(out, "% % %", a, b, c)
                strings.builder_append(out, COMMENT)
                PrintConstant(out, f, c)
            case .OP_SHLI: strings.builder_append_format(out, "% % %", a, b, sc)
            case .OP_SHRI: strings.builder_append_format(out, "% % %", a, b, sc)
            case .OP_ADD, .OP_SUB, .OP_MUL, .OP_MOD, .OP_POW, .OP_DIV, .OP_IDIV, .OP_BAND, .OP_BOR, .OP_BXOR, .OP_SHL,
                .OP_SHR:
                strings.builder_append_format(out, "% % %", a, b, c)
            case .OP_MMBIN:
                strings.builder_append_format(out, "% % %", a, b, c)
                strings.builder_append_format(out, "\t; %", eventname(g, c))
            case .OP_MMBINI:
                strings.builder_append_format(out, "% % % %", a, sb, c, isk)
                strings.builder_append_format(out, "\t; %", eventname(g, c))
                if isk != 0 {
                    strings.builder_append(out, " flip")
                }
            case .OP_MMBINK:
                strings.builder_append_format(out, "% % % %", a, b, c, isk)
                strings.builder_append_format(out, "\t; % ", eventname(g, c))
                PrintConstant(out, f, b)
                if isk != 0 {
                    strings.builder_append(out, " flip")
                }
            case .OP_UNM, .OP_BNOT, .OP_NOT, .OP_LEN, .OP_CONCAT: strings.builder_append_format(out, "% %", a, b)
            case .OP_CLOSE: strings.builder_append_format(out, "%", a)
            case .OP_TBC: strings.builder_append_format(out, "%", a)
            case .OP_JMP:
                strings.builder_append_format(out, "%", GETARG_sJ(i))
                strings.builder_append_format(out, "\t; to %", GETARG_sJ(i) + pc + 2)
            case .OP_EQ, .OP_LT, .OP_LE: strings.builder_append_format(out, "% % %", a, b, isk)
            case .OP_EQK:
                strings.builder_append_format(out, "% % %", a, b, isk)
                strings.builder_append(out, COMMENT)
                PrintConstant(out, f, b)
            case .OP_EQI, .OP_LTI, .OP_LEI, .OP_GTI, .OP_GEI: strings.builder_append_format(out, "% % %", a, sb, isk)
            case .OP_TEST: strings.builder_append_format(out, "% %", a, isk)
            case .OP_TESTSET: strings.builder_append_format(out, "% % %", a, b, isk)
            case .OP_CALL:
                strings.builder_append_format(out, "% % %", a, b, c)
                strings.builder_append(out, COMMENT)
                if b == 0 {
                    strings.builder_append(out, "all in ")
                }
                else {
                    strings.builder_append_format(out, "% in ", b - 1)
                }
                if c == 0 {
                    strings.builder_append(out, "all out")
                }
                else {
                    strings.builder_append_format(out, "% out", c - 1)
                }
            case .OP_TAILCALL:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                strings.builder_append_format(out, "\t; % in", b - 1)
            case .OP_RETURN:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                strings.builder_append(out, COMMENT)
                if b == 0 {
                    strings.builder_append(out, "all out")
                }
                else {
                    strings.builder_append_format(out, "% out", b - 1)
                }
            case .OP_RETURN0: {}
            case .OP_RETURN1: strings.builder_append_format(out, "%", a)
            case .OP_FORLOOP:
                strings.builder_append_format(out, "% %", a, bx)
                strings.builder_append_format(out, "\t; to %", pc - bx + 2)
            case .OP_FORPREP:
                strings.builder_append_format(out, "% %", a, bx)
                strings.builder_append_format(out, "\t; exit to %", pc + bx + 3)
            case .OP_TFORPREP:
                strings.builder_append_format(out, "% %", a, bx)
                strings.builder_append_format(out, "\t; to %", pc + bx + 2)
            case .OP_TFORCALL: strings.builder_append_format(out, "% %", a, c)
            case .OP_TFORLOOP:
                strings.builder_append_format(out, "% %", a, bx)
                strings.builder_append_format(out, "\t; to %", pc - bx + 2)
            case .OP_SETLIST:
                strings.builder_append_format(out, "%1 %2 %3%4", a, vb, vc, ISK(isk))
                if isk != 0 {
                    strings.builder_append_format(out, "\t; %", c + EXTRAARGC(code, pc))
                }
            case .OP_CLOSURE:
                strings.builder_append_format(out, "% %", a, bx)
                strings.builder_append(out, COMMENT)
                print_pointer(out, bit_cast[ptr[mut Proto]](listing_at(f.p, bx)^))
            case .OP_VARARG:
                strings.builder_append_format(out, "%1 %2 %3%4", a, b, c, ISK(isk))
                strings.builder_append(out, COMMENT)
                if c == 0 {
                    strings.builder_append(out, "all out")
                }
                else {
                    strings.builder_append_format(out, "% out", c - 1)
                }
            case .OP_GETVARG: strings.builder_append_format(out, "% % %", a, b, c)
            case .OP_ERRNNIL:
                strings.builder_append_format(out, "% %", a, bx)
                strings.builder_append(out, COMMENT)
                if bx == 0 {
                    strings.builder_append(out, "?")
                }
                else {
                    PrintConstant(out, f, bx - 1)
                }
            case .OP_VARARGPREP: strings.builder_append_format(out, "%", a)
            case .OP_EXTRAARG: strings.builder_append_format(out, "%", ax)
        }
        strings.builder_append(out, "\n")
    }
}

/** "" when x is 1, else "s": a plural's ending (SS). */
SS :: fn(x : i32) -> string {
    return if x == 1 { "" } else { "s" }
}

/**
 * Appends f's header: a blank line, "main" or "function" with its source's name and lines, its instruction count and
 * address, then its parameters, registers, upvalues, locals, constants and functions.
 *
 * The source's name loses its '@' or '=', and is "(bstring)" for a binary chunk's and "(string)" for any other; "=?"
 * stands for a stripped function's.
 */
PrintHeader :: fn(out : ptr[mut strings.Builder], f : ptr[Proto]) {
    s := if f.source is_some { getstring(bit_cast[ptr[mut TString]](f.source)) } else { "=?" }
    if s.count > 0 && (s[0] == '@' || s[0] == '=') {
        s = strings.slice(s, 1, s.count)
    }
    else if s.count > 0 && s[0] == LUA_SIGNATURE[0] {
        s = "(bstring)"
    }
    else {
        s = "(string)"
    }
    strings.builder_append_format(
        out,
        "\n% <%:%,%> (% instruction% at ",
        if f.linedefined == 0 { "main" } else { "function" },
        s,
        f.linedefined,
        f.lastlinedefined,
        f.sizecode,
        SS(f.sizecode)
    )
    print_pointer(out, f)
    strings.builder_append(out, ")\n")
    numparams :: cast[i32](f.numparams)
    maxstacksize :: cast[i32](f.maxstacksize)
    strings.builder_append_format(
        out,
        "%1%2 param%3, %4 slot%5, %6 upvalue%7, ",
        numparams,
        if isvararg(f) { "+" } else { "" },
        SS(numparams),
        maxstacksize,
        SS(maxstacksize),
        f.sizeupvalues,
        SS(f.sizeupvalues)
    )
    strings.builder_append_format(
        out,
        "% local%, % constant%, % function%\n",
        f.sizelocvars,
        SS(f.sizelocvars),
        f.sizek,
        SS(f.sizek),
        f.sizep,
        SS(f.sizep)
    )
}

/** Appends f's constants (index, type, value), locals (name and the pcs it's live from and to) and upvalues. */
PrintDebug :: fn(out : ptr[mut strings.Builder], f : ptr[Proto]) {
    n := f.sizek
    strings.builder_append_format(out, "constants (%) for ", n)
    print_pointer(out, f)
    strings.builder_append(out, ":\n")
    for i in 0..<n {
        strings.builder_append_format(out, "\t%\t", i)
        PrintType(out, f, i)
        PrintConstant(out, f, i)
        strings.builder_append(out, "\n")
    }
    n = f.sizelocvars
    strings.builder_append_format(out, "locals (%) for ", n)
    print_pointer(out, f)
    strings.builder_append(out, ":\n")
    for i in 0..<n {
        locvar :: listing_at(f.locvars, i)
        strings.builder_append_format(
            out,
            "\t%\t%\t%\t%\n",
            i,
            getstring(bit_cast[ptr[mut TString]](locvar.varname)),
            locvar.startpc + 1,
            locvar.endpc + 1
        )
    }
    n = f.sizeupvalues
    strings.builder_append_format(out, "upvalues (%) for ", n)
    print_pointer(out, f)
    strings.builder_append(out, ":\n")
    for i in 0..<n {
        upvalue :: listing_at(f.upvalues, i)
        strings.builder_append_format(
            out,
            "\t%\t%\t%\t%\n",
            i,
            UPVALNAME(f, i),
            cast[i32](upvalue.instack),
            cast[i32](upvalue.idx)
        )
    }
}

/**
 * Appends f's listing and its nested functions', depth first, as `luac -l` does (luaU_print).
 *
 * @param g The state f was parsed in, for the events' names.
 * @param full Whether to give each function's constants, locals and upvalues too, as `luac -l -l` does.
 */
PrintFunction :: fn(out : ptr[mut strings.Builder], g : ptr[global_State], f : ptr[Proto], full : bool) {
    n :: f.sizep
    PrintHeader(out, f)
    PrintCode(out, g, f)
    if full {
        PrintDebug(out, f)
    }
    for i in 0..<n {
        PrintFunction(out, g, bit_cast[ptr[mut Proto]](listing_at(f.p, i)^), full)
    }
}

/*
 * -------------------------------------------------------------------------------------------------
 * The comparison with the C build's listings
 */

/**
 * Where upstream's test suite is, whose every file the tagged test compares; HEMERA_LUA_SUITE overrides it. The test
 * skips itself when it isn't there.
 */
LUA_SUITE_FOLDER :: "D:/Documents/Programming/lua/lua-5.5.1-tests"

/** The C build's luac, which gives the suite's listings; HEMERA_LUAC overrides it. */
REFERENCE_LUAC :: "D:/Documents/Programming/lua/build/jumptable/luac.exe"

/** Leaves out the comparison over the whole suite unless a run asks for it: it needs the C build and takes a while. */
LUA_SUITE :: testing.Tag.{name = "lua_suite", by_default = .Excluded}

/**
 * Why a comparison with the C build's luac is left out of the test build: its MAXINDEXRK, 1, and MAXIWTHABS, 3 (as
 * ltests.h's), change the code and line information generated, which these compare byte for byte.
 */
LUAC_TESTS_SKIP :: "the test build's MAXINDEXRK and MAXIWTHABS change the code luac's listings and dumps show"

/** A seen address and the name the normalization gives it. */
SeenAddress :: struct {
    // Upstream: none of this is upstream's. The address's FNV-1a hash, so the list keeps no view of the listing
    hash : u64,
    name : usize,
}

/**
 * Appends token's stand-in, ADDR and the order in which it was first seen among seen, adding it there when it's new.
 */
append_address_name :: fn(out : ptr[mut strings.Builder], seen : ptr[mut SeenAddress[..]], token : string) {
    hash :: hashing.fnv1a_64(bit_cast[u8[]](token))
    for &entry in seen^ {
        if entry.hash == hash {
            strings.builder_append_format(out, "ADDR%", entry.name)
            return void
        }
    }
    name :: seen.count + 1
    runtime.array_add(seen, SeenAddress.{hash = hash, name = name})
    strings.builder_append_format(out, "ADDR%", name)
}

/** The field-th tab-separated field of line, or "" past its last. */
tab_field :: fn(line : string, field : usize) -> string {
    index : usize = 0
    from : usize = 0
    for i in 0..=line.count {
        if i == line.count || line[i] == '\t' {
            if index == field {
                return strings.slice(line, from, i)
            }
            index += 1
            from = i + 1
        }
    }
    return ""
}

/**
 * A listing with its addresses replaced by ADDR1, ADDR2... in the order each is first seen, and its "\r\n"s by "\n"s,
 * so listings from different builds and runs compare equal: the address after " at " in a header, after " for " in
 * the constants', locals' and upvalues' headings, and after "\t; " in a CLOSURE's line. testdata/luac's listings were
 * normalized the same way (tools/luac_listings.py).
 *
 * @return The normalized text, the caller's, freed with strings.free_builder.
 */
normalize_listing :: fn(text : string) -> strings.Builder {
    out := strings.make_builder(text.count + 64)
    seen : SeenAddress[..]
    defer runtime.array_free(&seen)
    lines := strings.lines(text)
    first := true
    loop {
        line := strings.next_line(&lines) or_break
        if !first {
            strings.builder_append(&out, "\n")
        }
        first = false
        if (strings.starts_with(line, "main <") || strings.starts_with(line, "function <"))
            && strings.ends_with(line, ")") {
            at :: strings.find_last(line, " at ") or_else line.count
            if at < line.count {
                start :: at + 4
                strings.builder_append(&out, strings.slice(line, 0, start))
                append_address_name(&out, &seen, strings.slice(line, start, line.count - 1))
                strings.builder_append(&out, ")")
                continue
            }
        }
        else if (strings.starts_with(line, "constants (")
            || strings.starts_with(line, "locals (")
            || strings.starts_with(line, "upvalues ("))
            && strings.ends_with(line, ":") {
            at :: strings.find_last(line, " for ") or_else line.count
            if at < line.count {
                start :: at + 5
                strings.builder_append(&out, strings.slice(line, 0, start))
                append_address_name(&out, &seen, strings.slice(line, start, line.count - 1))
                strings.builder_append(&out, ":")
                continue
            }
        }
        else if strings.starts_with(line, "\t") && strings.equal(strings.trim_end(tab_field(line, 3)), "CLOSURE") {
            at :: strings.find_last(line, "\t; ") or_else line.count
            if at < line.count {
                start :: at + 3
                strings.builder_append(&out, strings.slice(line, 0, start))
                append_address_name(&out, &seen, strings.slice(line, start, line.count))
                continue
            }
        }
        strings.builder_append(&out, line)
    }
    // next_line drops the last line's newline, and gives no empty line after it: put it back
    if text.count > 0 && text[text.count - 1] == '\n' {
        strings.builder_append(&out, "\n")
    }
    return out
}

/**
 * Parses text as chunk name ("@" and its file's name, as luac's loadfile names it) and gives its full listing, as
 * `luac -l -l -p` would print it, normalized; or the parse's error message, after "error: ".
 *
 * @return The listing, the caller's, freed with strings.free_builder.
 */
listing_of :: fn(text #escaping : string, name #escaping : string) -> strings.Builder {
    L := state_for_tests() or_else abort_state("no memory for a state")
    defer lua_close(L)
    raw := strings.make_builder(text.count * 8 + 1024)
    defer strings.free_builder(&raw)
    status :: parse_chunk(L, text, name)
    if status != LUA_OK {
        strings.builder_append_format(&raw, "error: %\n", parse_message(L))
    }
    else {
        PrintFunction(&raw, G(L), parsed_proto(L), true)
    }
    return normalize_listing(strings.builder_string(&raw))
}

/**
 * Checks actual is expected, byte for byte; when they differ, fails with the first line that does, and its number.
 *
 * @return Whether they're the same.
 */
expect_same_listing :: fn(
    t : ptr[mut testing.T],
    actual : string,
    expected : string,
    name : string,
    location := #caller_location
) -> bool {
    if strings.equal(actual, expected) {
        return true
    }
    actual_lines := strings.lines(actual)
    expected_lines := strings.lines(expected)
    number : usize = 1
    loop {
        a :: strings.next_line(&actual_lines)
        e :: strings.next_line(&expected_lines)
        if a is_none && e is_none {
            // the same lines, but for a "\r" or the last newline: a difference all the same
            testing.note(t, "% differs only in a line's end or the last newline", name)
            testing.fail(t, "the listing isn't the C build's, byte for byte", location)
            testing.end_note(t)
            return false
        }
        a_line :: a or_else "(end of listing)"
        e_line :: e or_else "(end of listing)"
        if a is_none || e is_none || !strings.equal(a_line, e_line) {
            testing.note(t, "% line %", name, number)
            testing.expect_eq(t, a_line, e_line, "the first line that differs from the C build's listing", location)
            testing.end_note(t)
            return false
        }
        number += 1
    }
}

/** Bytes #file_data read, as text. */
text_of :: fn(bytes : u8[]) -> string {
    return bit_cast[string](bytes)
}

/**
 * Checks the listing of chunk testdata/luac/<name>.lua is <name>.lst, the C build's.
 *
 * @param chunk The chunk's text, which is parsed as "@<name>.lua", as luac names it.
 * @param expected The C build's listing of it, normalized.
 */
expect_chunk_listing :: fn(
    t : ptr[mut testing.T],
    name : string,
    chunk : u8[],
    expected : u8[],
    location := #caller_location
) -> testing.Outcome {
    if LUA_TESTS {
        return testing.skip(t, LUAC_TESTS_SKIP)
    }
    chunk_name :: strings.format("@%.lua", name) or_else abort_state("no memory")
    defer strings.free_string(chunk_name)
    // #file_data's bytes are given as a value here: a copy on the heap for the parse, which keeps a view of it
    text :: strings.clone(text_of(chunk)) or_else abort_state("no memory")
    defer strings.free_string(text)
    listing := listing_of(text, chunk_name)
    defer strings.free_builder(&listing)
    expect_same_listing(t, strings.builder_string(&listing), text_of(expected), name, location)
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * The printer on a Proto built by hand, before the parser and code generator are in
 */

/**
 * A Proto for the printer's own tests, as a parser would leave a small function: source "@hand.lua", lines 3 to 5,
 * one fixed parameter and varargs, 4 registers; constants nil, true, false, 1.0, 1e+100, 42, "a\"\n\200", an empty
 * string; code LOADK 0 3, LOADKX 1 then EXTRAARG 6, ADDK, MMBINK flipped, GETUPVAL, CLOSURE 0, RETURN0, with relative
 * line information; one local, one upvalue named and one not, and one nested function with no line information.
 */
hand_proto :: fn(L : ptr[mut lua_State]) -> ptr[mut Proto] {
    f := luaF_newproto(L) or_else abort_state("no memory")
    inner := luaF_newproto(L) or_else abort_state("no memory")
    f.source = luaS_new(L, "@hand.lua") or_else abort_state("no memory")
    f.linedefined = 3
    f.lastlinedefined = 5
    f.numparams = 1
    f.flag = PF_VAHID
    f.maxstacksize = 4
    f.k = luaM_newvector(L, 8, TValue) or_else abort_state("no memory")
    f.sizek = 8
    setnilvalue(hand_at(f.k, 0))
    setbtvalue(hand_at(f.k, 1))
    setbfvalue(hand_at(f.k, 2))
    setfltvalue(hand_at(f.k, 3), 1.0)
    setfltvalue(hand_at(f.k, 4), 1e100)
    setivalue(hand_at(f.k, 5), 42)
    quoted : u8[4] = u8.[0x61, 0x22, 0x0a, 0x80] // a, '"', '\n' and a byte that isn't printable
    setsvalue(L, hand_at(f.k, 6), luaS_newlstr(L, bit_cast[string](quoted[..]), 4) or_else abort_state("no memory"))
    setsvalue(L, hand_at(f.k, 7), luaS_new(L, "") or_else abort_state("no memory"))
    f.code = luaM_newvector(L, 7, Instruction) or_else abort_state("no memory")
    f.sizecode = 7
    hand_at(f.code, 0)^ = CREATE_ABx(.OP_LOADK, 0, 3)
    hand_at(f.code, 1)^ = CREATE_ABx(.OP_LOADKX, 1, 0)
    hand_at(f.code, 2)^ = CREATE_Ax(.OP_EXTRAARG, 6)
    hand_at(f.code, 3)^ = CREATE_ABCk(.OP_ADDK, 2, 0, 5, 0)
    hand_at(f.code, 4)^ = CREATE_ABCk(.OP_MMBINK, 0, 5, cast[i32](TMS.TM_ADD), 1)
    hand_at(f.code, 5)^ = CREATE_ABx(.OP_CLOSURE, 3, 0)
    hand_at(f.code, 6)^ = CREATE_ABCk(.OP_RETURN0, 0, 0, 0, 0)
    f.lineinfo = luaM_newvector(L, 7, ls_byte) or_else abort_state("no memory")
    f.sizelineinfo = 7
    hand_at(f.lineinfo, 0)^ = 0
    hand_at(f.lineinfo, 1)^ = 1
    hand_at(f.lineinfo, 2)^ = 0
    hand_at(f.lineinfo, 3)^ = 0
    hand_at(f.lineinfo, 4)^ = 0
    hand_at(f.lineinfo, 5)^ = 1
    hand_at(f.lineinfo, 6)^ = 0
    f.locvars = luaM_newvector(L, 1, LocVar) or_else abort_state("no memory")
    f.sizelocvars = 1
    hand_at(f.locvars, 0)^.varname = luaS_new(L, "x") or_else abort_state("no memory")
    hand_at(f.locvars, 0)^.startpc = 1
    hand_at(f.locvars, 0)^.endpc = 7
    f.upvalues = luaM_newvector(L, 2, Upvaldesc) or_else abort_state("no memory")
    f.sizeupvalues = 2
    hand_at(f.upvalues, 0)^.name = luaS_new(L, "_ENV") or_else abort_state("no memory")
    hand_at(f.upvalues, 0)^.instack = 1
    hand_at(f.upvalues, 1)^.instack = 0
    hand_at(f.upvalues, 1)^.idx = 3
    f.p = luaM_newvector(L, 1, Optional[ptr[mut Proto]]) or_else abort_state("no memory")
    f.sizep = 1
    hand_at(f.p, 0)^ = inner
    inner.code = luaM_newvector(L, 1, Instruction) or_else abort_state("no memory")
    inner.sizecode = 1
    hand_at(inner.code, 0)^ = CREATE_ABCk(.OP_RETURN0, 0, 0, 0, 0)
    inner.linedefined = 4
    inner.lastlinedefined = 4
    return f
}

/** What luac -l -l prints for hand_proto, worked out from luac.c by hand. */
HAND_LISTING :: #file_data("testdata/luac/hand.lst")

/**
 * The printer on a Proto built by hand: every part of a listing, the constants' forms, line information walked from
 * linedefined and missing ("[-]"), EXTRAARG read for LOADKX, an event's name, and the addresses normalized.
 *
 * hand.lst, unlike the rest of testdata/luac, isn't luac's output: it's worked out by hand from luac.c's printing
 * code, since luac can only list what the parser makes and this Proto is built by the test. Unavoidable; the corpus's
 * listings check the printer against luac itself.
 */
prints_a_hand_built_proto #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    f := hand_proto(L)
    raw := strings.make_builder()
    defer strings.free_builder(&raw)
    PrintFunction(&raw, G(L), f, true)
    listing := normalize_listing(strings.builder_string(&raw))
    defer strings.free_builder(&listing)
    expect_same_listing(t, strings.builder_string(&listing), text_of(HAND_LISTING), "hand_proto")
    // without -l -l's second -l, only the headers and code
    brief := strings.make_builder()
    defer strings.free_builder(&brief)
    PrintFunction(&brief, G(L), f, false)
    testing.expect(t, !strings.contains(strings.builder_string(&brief), "constants ("), "no debug part with full false")
    return .Ok
}

/** PrintConstant's floats: "%.15g", with ".0" only when that leaves a sign and digits alone, as luac's strspn test. */
prints_floats_as_luac #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    f := luaF_newproto(L) or_return testing.require(t, false, "a proto")
    values :: f64.[3.0, -2.0, 0.1, 1e15, 1e16, 123456789012345.0, 2.5e-10, 1.0 / 0.0, -1.0 / 0.0, 9007199254740992.0]
    wanted :: string.[
        "3.0",
        "-2.0",
        "0.1",
        "1e+15",
        "1e+16",
        "123456789012345.0",
        "2.5e-10",
        "inf",
        "-inf",
        "9.00719925474099e+15"
    ]
    f.k = luaM_newvector(L, 1, TValue) or_return testing.require(t, false, "a constant")
    f.sizek = 1
    for value, i in values {
        setfltvalue(hand_at(f.k, 0), value)
        out := strings.make_builder()
        PrintConstant(&out, f, 0)
        testing.expect_eq(t, strings.builder_string(&out), wanted[i % wanted.count], "as luac prints the float")
        strings.free_builder(&out)
    }
    return .Ok
}

/** The normalization: addresses become ADDR1, ADDR2... in the order first seen, CRLF becomes LF, the rest stays. */
normalizes_addresses #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // a 16-digit integer after "\t; " that isn't a CLOSURE's stays
    text :: strings.concat(
        string.[
            "\r\nmain <x.lua:0,0> (2 instructions at 00000AB)\r\n",
            "\t1\t[1]\tCLOSURE  \t0 0\t; 00000CD\r\n",
            "\t2\t[1]\tLOADK    \t0 0\t; 1234567890123456\r\n",
            "constants (0) for 00000AB:\r\n",
            "\n",
            "function <x.lua:1,1> (0 instructions at 00000CD)\r\n"
        ]
    )
        or_return testing.require(t, false, "memory for the text")
    defer strings.free_string(text)
    wanted :: strings.concat(
        string.[
            "\nmain <x.lua:0,0> (2 instructions at ADDR1)\n",
            "\t1\t[1]\tCLOSURE  \t0 0\t; ADDR2\n",
            "\t2\t[1]\tLOADK    \t0 0\t; 1234567890123456\n",
            "constants (0) for ADDR1:\n",
            "\n",
            "function <x.lua:1,1> (0 instructions at ADDR2)\n"
        ]
    )
        or_return testing.require(t, false, "memory for the text")
    defer strings.free_string(wanted)
    out := normalize_listing(text)
    defer strings.free_builder(&out)
    testing.expect_eq(t, strings.builder_string(&out), wanted, "only the addresses change")
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * The corpus: each chunk of testdata/luac against the C build's listing
 */

/** nil, booleans, integers, floats (".0", exponents, inf) and strings with every escape luac writes. */
lists_constants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "constants",
        #file_data("testdata/luac/constants.lua"),
        #file_data("testdata/luac/constants.lst")
    )
}

/** Every arithmetic and bitwise operator in its register, immediate and constant forms, MMBIN*, and folding. */
lists_arith #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "arith",
        #file_data("testdata/luac/arith.lua"),
        #file_data("testdata/luac/arith.lst")
    )
}

/** Comparisons as values and conditions: EQ, LT, LE, EQK, EQI, LTI, LEI, GTI, GEI, TEST, TESTSET, and jumps. */
lists_compare #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "compare",
        #file_data("testdata/luac/compare.lua"),
        #file_data("testdata/luac/compare.lst")
    )
}

/** Constructors, GETTABLE, GETI, GETFIELD, the SET forms with constant values, SELF, SETTABUP and GETTABUP. */
lists_tables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "tables",
        #file_data("testdata/luac/tables.lua"),
        #file_data("testdata/luac/tables.lst")
    )
}

/** Constructors too big for NEWTABLE's and SETLIST's own arguments: their EXTRAARGs. */
lists_bigtables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "bigtables",
        #file_data("testdata/luac/bigtables.lua"),
        #file_data("testdata/luac/bigtables.lst")
    )
}

/** CALL, TAILCALL, RETURN's forms, VARARG, VARARGPREP and multiple results. */
lists_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "calls",
        #file_data("testdata/luac/calls.lua"),
        #file_data("testdata/luac/calls.lst")
    )
}

/** 5.5's named varargs: the vararg table, GETVARG, and the vararg table's local. */
lists_varargs55 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "varargs55",
        #file_data("testdata/luac/varargs55.lua"),
        #file_data("testdata/luac/varargs55.lst")
    )
}

/** Closures, upvalues in and out of the stack at several depths, and CLOSE for loops, blocks and gotos. */
lists_closures #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "closures",
        #file_data("testdata/luac/closures.lua"),
        #file_data("testdata/luac/closures.lst")
    )
}

/** Numeric and generic for, while, repeat, break, goto and labels. */
lists_loops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "loops",
        #file_data("testdata/luac/loops.lua"),
        #file_data("testdata/luac/loops.lst")
    )
}

/** <const> and <close> variables: TBC, and RETURN's k when it closes. */
lists_close #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "close",
        #file_data("testdata/luac/close.lua"),
        #file_data("testdata/luac/close.lst")
    )
}

/** 5.5's global declarations: global functions, <const> globals, collective declarations, ERRNNIL. */
lists_globals55 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "globals55",
        #file_data("testdata/luac/globals55.lua"),
        #file_data("testdata/luac/globals55.lst")
    )
}

/** LOADNIL, LOADTRUE, LOADFALSE, LFALSESKIP, MOVE, SELF on strings, and jumps over long blocks. */
lists_ops_misc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "ops_misc",
        #file_data("testdata/luac/ops_misc.lua"),
        #file_data("testdata/luac/ops_misc.lst")
    )
}

/** Line information with absolute entries: big gaps between lines, long functions, lines going back. */
lists_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "lines",
        #file_data("testdata/luac/lines.lua"),
        #file_data("testdata/luac/lines.lst")
    )
}

/** More than 255 constants, so operands that no longer fit in B or C take other forms. */
lists_manyk #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "manyk",
        #file_data("testdata/luac/manyk.lua"),
        #file_data("testdata/luac/manyk.lst")
    )
}

/**
 * Past MAXINDEXRK: more than 255 constants, so that each operator's constant operand (arithmetic, comparisons,
 * indexing, stores, SELF's key) no longer fits as RK and goes through a register or another form instead.
 */
lists_bigk #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(t, "bigk", #file_data("testdata/luac/bigk.lua"), #file_data("testdata/luac/bigk.lst"))
}

/**
 * Operand forms at their limits: long (not short) field and method names, sC's and sBx's ends either way (immediates
 * of -127/-128/127/128, LOADI/LOADF at 65535 and 65536), constant keys of each type, folds that are and aren't done
 * (overflow, inf, NaN, -0.0, minint), <const> locals of each kind as operands, and short-circuits on constants.
 */
lists_edges #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "edges",
        #file_data("testdata/luac/edges.lua"),
        #file_data("testdata/luac/edges.lst")
    )
}

/**
 * luaK_fixline moving an operator's or a call's instruction back to a line more than LIMLINEDIFF lines before the
 * last one: the line information must take an absolute entry rather than a relative byte that can't hold the gap.
 */
lists_fixline #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_chunk_listing(
        t,
        "fixline",
        #file_data("testdata/luac/fixline.lua"),
        #file_data("testdata/luac/fixline.lst")
    )
}

/** How many string constants loadkx_chunk's table holds: past MAXARG_Bx, so the last ones need LOADKX. */
LOADKX_STRINGS :: 131080

/**
 * The LOADKX chunk, as tools/luac_listings.py writes loadkx.lua for the C build: a table of more string constants than
 * Bx can index, then constants past them.
 *
 * @return The chunk, the caller's, freed with strings.free_builder.
 */
loadkx_chunk :: fn() -> strings.Builder {
    out := strings.make_builder(1300000)
    strings.builder_append(
        &out,
        "-- more constants than an instruction's Bx can index: LOADKX and its EXTRAARG\nlocal t = {"
    )
    for i in 0..<LOADKX_STRINGS {
        strings.builder_append_format(&out, "'k%',", i)
    }
    strings.builder_append(
        &out,
        "}\nlocal x = 1.25\nlocal y = 'last'\nlocal z = 'k5'\nx = x + 0.75\nreturn t, x, y, z\n"
    )
    return out
}

/**
 * The LOADKX chunk's excerpt, as tools/luac_listings.py makes loadkx.lst: the listing without its LOADK and SETLIST
 * lines and its string constants below 131000, then the whole listing's FNV-1a hash and size.
 *
 * @return The excerpt, the caller's, freed with strings.free_builder.
 */
loadkx_excerpt :: fn(listing : string) -> strings.Builder {
    out := strings.make_builder(70000)
    lines := strings.lines(listing)
    loop {
        line :: strings.next_line(&lines) or_break
        if strings.starts_with(line, "\t") {
            opcode :: strings.trim_end(tab_field(line, 3))
            if strings.starts_with(tab_field(line, 2), "[")
                && (strings.equal(opcode, "LOADK") || strings.equal(opcode, "SETLIST")) {
                continue
            }
            if strings.equal(tab_field(line, 2), "S") {
                index :: strings.parse_signed(tab_field(line, 1)) or_else 0
                if index < 131000 {
                    continue
                }
            }
        }
        strings.builder_append(&out, line)
        strings.builder_append(&out, "\n")
    }
    strings.builder_append_format(
        &out,
        "fnv1a64 %{016x} bytes %\n",
        hashing.fnv1a_64(bit_cast[u8[]](listing)),
        listing.count
    )
    return out
}

/** More constants than Bx indexes: LOADKX and its EXTRAARG, compared by excerpt and by the whole listing's hash. */
lists_loadkx #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    chunk := loadkx_chunk()
    defer strings.free_builder(&chunk)
    expected :: text_of(#file_data("testdata/luac/loadkx.lst"))
    listing := listing_of(strings.builder_string(&chunk), "@loadkx.lua")
    defer strings.free_builder(&listing)
    excerpt := loadkx_excerpt(strings.builder_string(&listing))
    defer strings.free_builder(&excerpt)
    expect_same_listing(t, strings.builder_string(&excerpt), expected, "loadkx")
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * The error corpus: chunks that fail to compile, against luac's messages
 */

/** Chunks that fail to compile, each after a line "==== <name>"; tools/luac_listings.py says how they're used. */
ERROR_CHUNKS :: #file_data("testdata/luac/errors.txt")

/** A line "<name>\t<message>" for each of ERROR_CHUNKS, in order: luac -p's message for it, the program's name cut. */
ERROR_MESSAGES :: #file_data("testdata/luac/errors.msg")

/**
 * Takes the chunk at rest's start, which must be its "==== <name>" line, and leaves rest after it.
 *
 * @param name Set to the chunk's name, a view of rest.
 * @param text Set to the chunk's text, a view of rest: its lines up to the next "==== " line, newlines included.
 * @return False, setting nothing, when rest doesn't start with a chunk.
 */
take_error_chunk :: fn(rest : ptr[mut string], name : ptr[mut string], text : ptr[mut string]) -> bool {
    if !strings.starts_with(rest^, "==== ") {
        return false
    }
    newline :: strings.find(rest^, "\n") or_else rest.count
    name^ = strings.slice(rest^, 5, newline)
    body :: strings.slice(rest^, newline + 1, rest.count)
    found :: strings.find(body, "\n==== ")
    end :: if found is_some { (found or_else 0) + 1 } else { body.count }
    text^ = strings.slice(body, 0, end)
    rest^ = strings.slice(body, end, body.count)
    return true
}

/**
 * Every chunk of errors.txt fails to compile with the C build's message, byte for byte: lexer errors (the near
 * token's text included), parser errors (expected tokens, the line a block opened on, gotos, labels, attributes,
 * constants, globals, varargs), and the limits that are quick to reach (local variables, upvalues, registers, and the
 * C stack through nesting). The message is parse_chunk's, as lua_load leaves it; luac's is the same with its
 * program's name before it.
 */
compile_errors_match_luac #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    corpus :: text_of(ERROR_CHUNKS)
    first :: strings.find(corpus, "\n==== ") or_return testing.require(t, false, "errors.txt has a chunk")
    rest := strings.slice(corpus, first + 1, corpus.count)
    messages := strings.lines(text_of(ERROR_MESSAGES))
    compared : usize = 0
    name : string
    text : string
    loop {
        if !take_error_chunk(&rest, &name, &text) {
            break
        }
        line :: strings.next_line(&messages) or_return testing.require(t, false, "errors.msg has a line per chunk")
        tab :: strings.find(line, "\t") or_else line.count
        testing.expect_eq(t, strings.slice(line, 0, tab), name, "errors.msg's line is for this chunk")
        expected :: strings.slice(line, tab + 1, line.count)
        L := state_for_tests() or_else abort_state("no memory for a state")
        chunk_name :: strings.format("@%.lua", name) or_else abort_state("no memory")
        // a copy on the heap for the parse, which keeps a view of it
        chunk :: strings.clone(text) or_else abort_state("no memory")
        status :: parse_chunk(L, chunk, chunk_name)
        testing.note(t, "chunk %", name)
        testing.expect(t, status != LUA_OK, "the chunk fails to compile")
        if status != LUA_OK {
            testing.expect_eq(t, parse_message(L), expected, "the C build's message")
        }
        testing.end_note(t)
        lua_close(L)
        strings.free_string(chunk)
        strings.free_string(chunk_name)
        compared += 1
    }
    testing.expect(t, strings.next_line(&messages) is_none, "no more messages than chunks")
    testing.expect_gt(t, compared, 0, "errors.txt has chunks")
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * The whole suite against the C build's luac, run as the test runs
 */

/**
 * A file's text as luaL_loadfile gives it to the parser: without a UTF-8 BOM, and with a first line starting with '#'
 * (a Unix script's "#!") left out but for its newline, which keeps the line numbers (lauxlib.c's skipBOM and
 * skipcomment). parse_chunk is lua_load's, which does neither.
 *
 * @return A view of text.
 */
as_loadfile_reads :: fn(text : string) -> string {
    rest := strings.cut_prefix(text, "\u{FEFF}") or_else text
    if strings.starts_with(rest, "#") {
        newline :: strings.find(rest, "\n") or_else rest.count
        rest = strings.slice(rest, newline, rest.count)
    }
    return rest
}

/** HEMERA_<name>'s value, or fallback when it isn't set. */
setting :: fn(name : string, fallback : string) -> string {
    return os.get_environment(name) or_else fallback
}

/**
 * Every .lua file of upstream's suite, listed by the C build's luac (`-l -l -p`) and by the port, byte for byte. Each
 * file that differs fails with its first differing line; a file luac can't compile is compared by its error message.
 */
lists_the_whole_suite #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_TESTS {
        return testing.skip(t, LUAC_TESTS_SKIP)
    }
    suite :: setting("HEMERA_LUA_SUITE", LUA_SUITE_FOLDER)
    luac :: setting("HEMERA_LUAC", REFERENCE_LUAC)
    if !os.is_directory(suite) {
        return testing.skip(t, "no Lua test suite (HEMERA_LUA_SUITE)")
    }
    if !os.exists(luac) {
        return testing.skip(t, "no reference luac (HEMERA_LUAC)")
    }
    entries :: os.list_directory(suite) or_return testing.require(t, false, "the suite's folder lists")
    defer os.free_directory_listing(entries)
    compared : usize = 0
    differing : usize = 0
    for entry in entries {
        if !strings.ends_with(entry.name, ".lua") {
            continue
        }
        path :: strings.format("%/%", suite, entry.name) or_else abort_state("no memory")
        defer strings.free_string(path)
        text :: os.read_entire_file(path) or_return testing.require(t, false, "a suite file reads")
        defer strings.free_string(text)
        run :: os.run_process(luac, string.["-l", "-l", "-p", entry.name], suite)
            or_return testing.require(t, false, "luac runs")
        defer strings.free_string(run.output)
        defer strings.free_string(run.error_output)
        expected := normalize_listing(run.output)
        defer strings.free_builder(&expected)
        chunk_name :: strings.format("@%", entry.name) or_else abort_state("no memory")
        defer strings.free_string(chunk_name)
        listing := listing_of(as_loadfile_reads(text), chunk_name)
        defer strings.free_builder(&listing)
        compared += 1
        if run.exit_code != 0 {
            // luac printed nothing, and its message is on standard error as "luac: <message>"
            testing.note(t, "luac failed on %: %", entry.name, run.error_output)
            testing.expect(t, strings.starts_with(strings.builder_string(&listing), "error: "), "the port fails too")
            testing.end_note(t)
            continue
        }
        if !expect_same_listing(t, strings.builder_string(&listing), strings.builder_string(&expected), entry.name) {
            differing += 1
        }
    }
    testing.note(t, "% of % files differ", differing, compared)
    testing.expect_gt(t, compared, 0, "the suite has .lua files")
    testing.end_note(t)
    return .Ok
}
