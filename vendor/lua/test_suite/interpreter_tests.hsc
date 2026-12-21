package lua_test_suite

import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"

/*
 * The interpreter, tools/lua, run as the suite driver runs it: built once (prepare), then run on each case of its
 * command line and on REPL sessions, with C lua.exe's output for the same runs as the expectation (exit code, standard
 * output, standard error). Outputs are compared with "\r\n" read as "\n", the program's path as "LUA", and a
 * function's address as "ADDR".
 *
 * Standard input is empty: run_process would leave the program reading the test runner's (on Windows a read of it
 * blocks, though run_process's doc says the program has none), so each run goes through the shell, with "< NUL" (cmd)
 * or "< /dev/null" (sh). A REPL session's input comes from a file the same way, with standard error merged into
 * standard output so the two keep their order. cmd takes its line as it is, so on Windows the interpreter runs as
 * .\lua.exe in the run's folder (cmd won't look in the current folder when NoDefaultCurrentDirectoryInExePath is set),
 * a name needing no quotes, and is named so in what it writes.
 */

/** One command line, and what lua.exe does with it. */
CliCase :: struct {
    /**
     * The arguments after the program's name, separated by single spaces (as cli.sh split them; none holds a space).
     *
     * Hemera: a string[] member in a constant array of structs makes hemera exit with 127 and say nothing
     * (hemera_issues/const_struct_view_array), so the arguments are one string, split by split_command.
     */
    command : string,
    /** lua.exe's exit code. */
    exit_code : int,
    /** What lua.exe writes to standard output. */
    output : string,
    /** What lua.exe writes to standard error. */
    error_output : string,
    /**
     * Why the port can't do this yet, and the milestone that brings it, or "" when it should match lua.exe now. A
     * pending case is checked to differ still, so that it's cleared when it starts to match.
     */
    pending : string,
}

/** lua.c's usage text, after the line naming the bad option. */
USAGE :: "usage: LUA [options] [script [args]]\nAvailable options are:\n  -e stat   execute string 'stat'\n  -i        enter interactive mode after executing 'script'\n  -l mod    require library 'mod' into global 'mod'\n  -l g=mod  require library 'mod' into global 'g'\n  -v        show version information\n  -E        ignore environment variables\n  -W        turn warnings on\n  --        stop handling options\n  -         stop handling options and execute stdin\n"

/** cli.sh's cases, each with lua.exe's exit code and output (stdin empty, the program's path as LUA). */
CLI_CASES :: CliCase.[
    .{
        command = "-v",
        exit_code = 0,
        output = "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n",
        error_output = "",
        pending = "",
    },
    .{
        command = "-e print(1) -v",
        exit_code = 0,
        output = "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n1\n",
        error_output = "",
        pending = "",
    },
    .{
        command = "-x",
        exit_code = 1,
        output = "",
        error_output = "LUA: unrecognized option '-x'\n" + USAGE,
        pending = "",
    },
    .{command = "-e", exit_code = 1, output = "", error_output = "LUA: '-e' needs argument\n" + USAGE, pending = ""},
    .{command = "-l", exit_code = 1, output = "", error_output = "LUA: '-l' needs argument\n" + USAGE, pending = ""},
    .{
        command = "-ex",
        exit_code = 1,
        output = "",
        error_output = "LUA: (command line):1: syntax error near <eof>\n",
        pending = "",
    },
    .{
        command = "-ix",
        exit_code = 1,
        output = "",
        error_output = "LUA: unrecognized option '-ix'\n" + USAGE,
        pending = "",
    },
    .{
        command = "-vx",
        exit_code = 1,
        output = "",
        error_output = "LUA: unrecognized option '-vx'\n" + USAGE,
        pending = "",
    },
    .{
        command = "-Ex",
        exit_code = 1,
        output = "",
        error_output = "LUA: unrecognized option '-Ex'\n" + USAGE,
        pending = "",
    },
    .{
        command = "-Wx",
        exit_code = 1,
        output = "",
        error_output = "LUA: unrecognized option '-Wx'\n" + USAGE,
        pending = "",
    },
    .{
        command = "--x",
        exit_code = 1,
        output = "",
        error_output = "LUA: unrecognized option '--x'\n" + USAGE,
        pending = "",
    },
    .{
        command = "-e print(arg[0],arg[-1],#arg)",
        exit_code = 0,
        output = "LUA\tnil\t2\n",
        error_output = "",
        pending = "",
    },
    .{command = "-e x=1 -e print(x)", exit_code = 0, output = "1\n", error_output = "", pending = ""},
    .{command = "-eprint(2)", exit_code = 0, output = "2\n", error_output = "", pending = ""},
    .{
        command = "script1.lua a b",
        exit_code = 0,
        output = "script\ta\tb\narg\tnil\tnil\tLUA\tscript1.lua\ta\tb\t2\n",
        error_output = "",
        pending = "",
    },
    .{
        command = "-e print(9) script1.lua a b",
        exit_code = 0,
        output = "9\nscript\ta\tb\narg\tLUA\t-e\tprint(9)\tscript1.lua\ta\tb\t2\n",
        error_output = "",
        pending = "",
    },
    .{
        command = "-- script1.lua a",
        exit_code = 0,
        output = "script\ta\narg\tnil\tLUA\t--\tscript1.lua\ta\tnil\t1\n",
        error_output = "",
        pending = "",
    },
    .{
        command = "-- -e",
        exit_code = 1,
        output = "",
        error_output = "LUA: cannot open -e: No such file or directory\n",
        pending = "",
    },
    .{
        command = "nonexist.lua",
        exit_code = 1,
        output = "",
        error_output = "LUA: cannot open nonexist.lua: No such file or directory\n",
        pending = "",
    },
    .{
        command = "-e error('x')",
        exit_code = 1,
        output = "",
        error_output = "LUA: (command line):1: x\nstack traceback:\n\t[C]: in global 'error'\n\t(command line):1: in main chunk\n\t[C]: in ?\n",
        pending = "",
    },
    .{
        command = "-e error('x',0)",
        exit_code = 1,
        output = "",
        error_output = "LUA: x\nstack traceback:\n\t[C]: in global 'error'\n\t(command line):1: in main chunk\n\t[C]: in ?\n",
        pending = "",
    },
    .{
        command = "-e error()",
        exit_code = 1,
        output = "",
        error_output = "LUA: (error object is a nil value)\nstack traceback:\n\t[C]: in global 'error'\n\t(command line):1: in main chunk\n\t[C]: in ?\n",
        pending = "",
    },
    .{command = "errobj.lua", exit_code = 1, output = "", error_output = "LUA: custom error\n", pending = ""},
    .{
        command = "errtab.lua",
        exit_code = 1,
        output = "",
        error_output = "LUA: (error object is a table value)\nstack traceback:\n\t[C]: in global 'error'\n\terrtab.lua:1: in main chunk\n\t[C]: in ?\n",
        pending = "",
    },
    .{
        command = "errnil.lua",
        exit_code = 1,
        output = "",
        error_output = "LUA: (error object is a nil value)\nstack traceback:\n\t[C]: in global 'error'\n\terrnil.lua:1: in main chunk\n\t[C]: in ?\n",
        pending = "",
    },
    .{
        command = "errts.lua",
        exit_code = 1,
        output = "",
        error_output = "LUA: (error object is a table value)\nstack traceback:\n\t[C]: in global 'error'\n\terrts.lua:1: in main chunk\n\t[C]: in ?\n",
        pending = "",
    },
    .{
        command = "-e syntax((",
        exit_code = 1,
        output = "",
        error_output = "LUA: (command line):1: unexpected symbol near <eof>\n",
        pending = "",
    },
    .{command = "-W -e warn('w1')", exit_code = 0, output = "", error_output = "Lua warning: w1\n", pending = ""},
    .{command = "-e warn('w2')", exit_code = 0, output = "", error_output = "", pending = ""},
    .{
        command = "-e warn('@on') -e warn('w3')",
        exit_code = 0,
        output = "",
        error_output = "Lua warning: w3\n",
        pending = "",
    },
    .{command = "-E -e print(1)", exit_code = 0, output = "1\n", error_output = "", pending = ""},
    .{command = "-e return", exit_code = 0, output = "", error_output = "", pending = ""},
    .{command = "-e os.exit(3)", exit_code = 3, output = "", error_output = "", pending = ""},
    .{
        command = "-l string",
        exit_code = 0,
        output = "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n> \n",
        error_output = "",
        pending = "",
    },
    .{
        command = "-lstring",
        exit_code = 0,
        output = "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n> \n",
        error_output = "",
        pending = "",
    },
    .{command = "-e print(...)", exit_code = 0, output = "\n", error_output = "", pending = ""},
    .{command = "- a b", exit_code = 0, output = "", error_output = "", pending = ""},
    .{
        command = "-i -e print(5)",
        exit_code = 0,
        output = "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n5\n> \n",
        error_output = "",
        pending = "",
    },
    .{command = "-", exit_code = 0, output = "", error_output = "", pending = ""},
    .{
        command = "script1.lua -e x",
        exit_code = 0,
        output = "script\t-e\tx\narg\tnil\tnil\tLUA\tscript1.lua\t-e\tx\t2\n",
        error_output = "",
        pending = "",
    },
    .{command = "-e io.write('x')", exit_code = 0, output = "x", error_output = "", pending = ""},
    .{command = "-e print(_PROMPT)", exit_code = 0, output = "nil\n", error_output = "", pending = ""}
]

/** A REPL session's input: expressions, statements, continued lines, errors, _PROMPT and _PROMPT2. */
REPL_INPUT :: "1+1\nlocal x = 1\nlocal\n  local\ty\nlocal1 = 2\nx = \n1\nfor i=1,2 do\nprint(i)\nend\nreturn 1, 2\nerror('e')\nerror({})\nerror(setmetatable({}, {__tostring=function() return 'TS' end}))\n_PROMPT='P> '\n_PROMPT2=setmetatable({}, {__tostring=function() return 'Q>> ' end})\n1 +\n2\n\n'abc'\ns = [[\ny\n]]\nprint(s)\nnil\nnil, nil\nf = function() end\nf\nreturn\nprint = function() error('pe') end\n1\nprint = function() error({}) end\n1\nx x\n"

/** lua.exe's output for REPL_INPUT, standard error merged in order, function addresses as ADDR. */
REPL_OUTPUT :: "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n> 2\n> warning: locals do not survive across lines in interactive mode\n> warning: locals do not survive across lines in interactive mode\n>> stdin:2: <name> expected near 'local'\n> > >> > >> >> 1\n2\n> 1\t2\n> stdin:1: e\nstack traceback:\n\t[C]: in global 'error'\n\tstdin:1: in main chunk\n\t[C]: in ?\n> (error object is a table value)\nstack traceback:\n\t[C]: in global 'error'\n\tstdin:1: in main chunk\n\t[C]: in ?\n> TS\n> P> P> stdin:1: unexpected symbol near '1'\nP> 2\nP> P> abc\nP> Q>> Q>> P> y\n\nP> nil\nP> nil\tnil\nP> P> function: ADDR\nP> P> P> error calling 'print' (stdin:1: pe)\nP> P> error calling 'print' ((null))\nP> stdin:1: syntax error near 'x'\nP> \n"

/** A REPL session whose last line has no newline. */
REPL_INPUT_UNENDED :: "print(\"no newline at end\")"

/** lua.exe's output for REPL_INPUT_UNENDED. */
REPL_OUTPUT_UNENDED :: "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n> no newline at end\n> \n"

/** The scripts CLI_CASES run, by name, as cli.sh's folder had them. */
CLI_SCRIPTS :: string.[
    "script1.lua",
    "print(\"script\", ...)\nprint(\"arg\", arg[-3], arg[-2], arg[-1], arg[0], arg[1], arg[2], #arg)\nreturn 1\n",
    "errobj.lua", "error(setmetatable({}, {__tostring = function() return \"custom error\" end}))\n",
    "errtab.lua", "error({})\n",
    "errnil.lua", "error()\n",
    "errts.lua", "error(setmetatable({}, {__tostring = function() return 12 end}))\n"
]

/**
 * text as the cases compare it, a new string the caller frees: "\r\n" as "\n", each occurrence of program as "LUA", and
 * the address after "function: " as "ADDR".
 */
normalize :: fn(text : string, program : string) -> string {
    out := strings.make_builder(text.count)
    i : usize = 0
    loop {
        if i >= text.count {
            break
        }
        if program.count > 0 && strings.starts_with(strings.slice(text, i, text.count), program) {
            strings.builder_append(&out, "LUA")
            i += program.count
            continue
        }
        if strings.starts_with(strings.slice(text, i, text.count), "function: ") {
            strings.builder_append(&out, "function: ADDR")
            i += 10
            loop {
                if i >= text.count || !is_address_character(text[i]) {
                    break
                }
                i += 1
            }
            continue
        }
        if text[i] == '\r' && i + 1 < text.count && text[i + 1] == '\n' {
            i += 1
            continue
        }
        strings.builder_append(&out, strings.slice(text, i, i + 1))
        i += 1
    }
    result := strings.clone(strings.builder_string(&out)) or_else ""
    strings.free_builder(&out)
    return result
}

/** Whether c can be part of a printed address: a hexadecimal digit, or the 'x' of "0x". */
is_address_character :: fn(c : char) -> bool {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F') || c == 'x'
}

/** How many arguments a run of the interpreter passes at most, the shell's included. */
MAX_ARGUMENTS :: 16

/** A command's arguments: the first count of arguments. */
Arguments :: struct {
    arguments : string[MAX_ARGUMENTS],
    count : usize,
}

/**
 * command split at each space into into's arguments, each a view of command; past MAX_ARGUMENTS, the rest is dropped.
 */
split_command :: fn(command #escaping : string, into : ptr[mut Arguments]) {
    into.count = 0
    start : usize = 0
    for i in 0..=command.count {
        if i == command.count || command[i] == ' ' {
            if into.count < MAX_ARGUMENTS {
                into.arguments[into.count] = strings.slice(command, start, i)
                into.count += 1
            }
            start = i + 1
        }
    }
}

/**
 * Runs the interpreter with arguments in run's folder and empty standard input (see the file's comment).
 *
 * @return What it wrote and its exit code, which the caller frees (output and error_output).
 */
run_interpreter :: fn(
    t : ptr[mut testing.T],
    run : ptr[mut SuiteRun],
    arguments : string[]
) -> Result[os.ProcessResult, testing.Stopped] {
    all : string[MAX_ARGUMENTS]
    testing.require(t, arguments.count + 5 <= MAX_ARGUMENTS, "the arguments fit")?
    if OS == .Windows {
        interpreter_in_folder(t, run)?
        all[0] = "/d"
        all[1] = "/c"
        all[2] = ".\\lua.exe"
        for argument, i in arguments {
            all[i + 3] = argument
        }
        all[arguments.count + 3] = "<"
        all[arguments.count + 4] = "NUL"
        return run_tool(t, "cmd", all[..<arguments.count + 5], run.folder)
    }
    all[0] = "-c"
    all[1] = "exec \"$0\" \"$@\" < /dev/null"
    all[2] = run.interpreter
    for argument, i in arguments {
        all[i + 3] = argument
    }
    return run_tool(t, "sh", all[..<arguments.count + 3], run.folder)
}

/**
 * Runs the interpreter in run's folder with -i and the file input (in that folder) as standard input, standard error
 * merged into standard output: -i, since standard input is a file, not a terminal, which without it would run as a
 * script (lua.c's lua_stdin_is_tty), as C lua.exe does.
 */
run_session :: fn(
    t : ptr[mut testing.T],
    run : ptr[mut SuiteRun],
    input : string
) -> Result[os.ProcessResult, testing.Stopped] {
    if OS == .Windows {
        interpreter_in_folder(t, run)?
        return run_tool(t, "cmd", string.["/d", "/c", ".\\lua.exe", "-i", "<", input, "2>&1"], run.folder)
    }
    return run_tool(t, "sh", string.["-c", "exec \"$0\" -i < \"$1\" 2>&1", run.interpreter, input], run.folder)
}

/** Makes sure run's folder has the interpreter as lua.exe: copied there when it's HEMERA_LUA_INTERPRETER's. */
interpreter_in_folder :: fn(t : ptr[mut testing.T], run : ptr[mut SuiteRun]) -> testing.Outcome {
    local := strings.format("%/lua.exe", run.folder) or_else ""
    defer strings.free_string(local)
    if !run.built && !os.exists(local) {
        testing.require_none(t, os.copy_file(run.interpreter, local), "the interpreter copies into the folder")?
    }
    return .Ok
}

/** The program's name as the interpreter's runs see it (its argv[0]), which normalize writes as "LUA". */
program_name :: fn(run : ptr[mut SuiteRun]) -> string {
    if OS == .Windows {
        return ".\\lua.exe"
    }
    return run.interpreter
}

/** Writes text to the file name in run's folder. */
write_in_folder :: fn(
    t : ptr[mut testing.T],
    run : ptr[mut SuiteRun],
    name : string,
    text : string
) -> testing.Outcome {
    path := strings.format("%/%", run.folder, name) or_else ""
    defer strings.free_string(path)
    testing.require_none(t, os.write_entire_file(path, text), "a file the cases use writes")?
    return .Ok
}

/** Each of cli.sh's command lines exits and writes as lua.exe does, but for those pending a later milestone. */
runs_command_lines_as_lua_exe #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    defer clean_up(&run)
    prepare(t, &run)?
    i : usize = 0
    loop {
        if i + 1 >= CLI_SCRIPTS.count {
            break
        }
        write_in_folder(t, &run, CLI_SCRIPTS[i], CLI_SCRIPTS[i + 1])?
        i += 2
    }
    for c in CLI_CASES {
        split : Arguments
        split_command(c.command, &split)
        result := run_interpreter(t, &run, split.arguments[..<split.count])?
        output := normalize(result.output, program_name(&run))
        error_output := normalize(result.error_output, program_name(&run))
        strings.free_string(result.output)
        strings.free_string(result.error_output)
        testing.note(t, "lua %", c.command)
        if c.pending.count == 0 {
            testing.expect_eq(t, result.exit_code, c.exit_code, "the exit code")
            testing.expect_eq(t, output, expected_output(c), "standard output")
            testing.expect_eq(t, error_output, c.error_output, "standard error")
        }
        else {
            same := result.exit_code == c.exit_code && output == expected_output(c) && error_output == c.error_output
            testing.note(t, "pending: %", c.pending)
            testing.expect(t, !same, "it matches lua.exe now: clear its pending reason")
            testing.end_note(t)
        }
        testing.end_note(t)
        strings.free_string(output)
        strings.free_string(error_output)
    }
    return .Ok
}

/** REPL sessions read from standard input write what lua.exe's do, prompts, results and errors in order. */
runs_repl_sessions_as_lua_exe #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    defer clean_up(&run)
    prepare(t, &run)?
    write_in_folder(t, &run, "repl.txt", REPL_INPUT)?
    write_in_folder(t, &run, "repl_unended.txt", REPL_INPUT_UNENDED)?
    result := run_session(t, &run, "repl.txt")?
    output := normalize(result.output, run.interpreter)
    testing.expect_eq(t, result.exit_code, 0, "the session ends well at the end of input")
    testing.expect_eq(t, output, REPL_OUTPUT, "the session's output")
    strings.free_string(output)
    strings.free_string(result.output)
    strings.free_string(result.error_output)
    unended := run_session(t, &run, "repl_unended.txt")?
    output = normalize(unended.output, run.interpreter)
    testing.expect_eq(t, unended.exit_code, 0, "a last line with no newline")
    testing.expect_eq(t, output, REPL_OUTPUT_UNENDED, "is read and run")
    strings.free_string(output)
    strings.free_string(unended.output)
    strings.free_string(unended.error_output)
    return .Ok
}

normalizes_what_runs_write #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text := normalize("C:\\x\\lua.exe: a\r\nfunction: 0x00001234abcd\tfunction: 000001DC44262C48\n", "C:\\x\\lua.exe")
    defer strings.free_string(text)
    testing.expect_eq(t, text, "LUA: a\nfunction: ADDR\tfunction: ADDR\n", "the path, the line ends and the addresses")
    testing.expect_eq(t, CLI_CASES.count, 42, "every case of cli.sh")
    split : Arguments
    split_command("-e print(1) -v", &split)
    testing.expect_eq(t, split.count, 3, "a command's arguments")
    testing.expect_eq(t, split.arguments[1], "print(1)", "each between spaces")
    return .Ok
}

/** What lua.exe writes for a command line with nothing to run, which starts the REPL on its empty input. */
REPL_AT_ONCE :: "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio\n> \n"

/**
 * c's standard output on this system. The cases were recorded on Windows, where "< NUL" is a character device, which
 * _isatty takes for a terminal, so a command line with nothing to run starts the REPL (REPL_AT_ONCE); elsewhere
 * /dev/null isn't a terminal (isatty), so lua.c runs standard input as an empty script and writes nothing.
 */
expected_output :: fn(c : CliCase) -> string {
    if OS != .Windows && c.output == REPL_AT_ONCE {
        return ""
    }
    return c.output
}

/** A script mixing io.write, file:write and print on standard output, in each of its buffering modes. */
MIXED_OUTPUT_SCRIPT :: "io.write(\"a\") print(\"b\") io.write(\"c\")\nio.stdout:setvbuf(\"full\") io.write(\"d\") print(\"e\") io.stdout:write(\"f\\n\")\nio.stdout:setvbuf(\"no\") io.write(\"g\") print(\"h\") io.write(\"i\\n\")\nio.write(\"no newline at exit\")\n"

/** lua.exe's standard output for MIXED_OUTPUT_SCRIPT ("\r\n" read as "\n"). */
MIXED_OUTPUT :: "ab\ncde\nf\ngh\ni\nno newline at exit"

/*
 * io.write and print write one stream, as C's stdout is one FILE: their output comes in the order the script wrote it,
 * whatever io.stdout's buffering, and what's still buffered at the end, with no newline after it, is written at exit.
 */
mixes_io_write_and_print_in_order #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    defer clean_up(&run)
    prepare(t, &run)?
    write_in_folder(t, &run, "mixed.lua", MIXED_OUTPUT_SCRIPT)?
    result := run_interpreter(t, &run, string.["mixed.lua"])?
    output := normalize(result.output, program_name(&run))
    testing.expect_eq(t, result.exit_code, 0, "the script runs to its end")
    testing.expect_eq(t, output, MIXED_OUTPUT, "in the order it wrote, its last write too")
    testing.expect_eq(t, result.error_output, "", "with nothing on standard error")
    strings.free_string(output)
    strings.free_string(result.output)
    strings.free_string(result.error_output)
    return .Ok
}
