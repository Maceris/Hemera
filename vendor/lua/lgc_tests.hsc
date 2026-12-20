package lua

import testing from "std:testing"

/*
 * Tests of lgc.hsc's stubs before L4 (l3_review libs 10): what a script reaches raises an error it can catch, rather
 * than ending the program, so the suite reports where a file stops. lua.exe's results are the expectation where it has
 * them; the messages are the port's.
 */

collectgarbage_raises_for_what_isnt_ported_yet #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(pcall(collectgarbage))
        \\print(pcall(collectgarbage, "collect"))
        \\print(collectgarbage("incremental"))
        \\print(collectgarbage("incremental"))
        \\print(pcall(collectgarbage, "generational"))
        \\print(type(collectgarbage("count")), collectgarbage("isrunning"))
        \\local ok, e = pcall(collectgarbage)
        \\print(ok, e, select("#", pcall(collectgarbage)))
        \\print(xpcall(collectgarbage, function(m) return "handled: " .. m end))
        \\local co = coroutine.wrap(function() collectgarbage() end)
        \\print(pcall(co))
    expected :: string.[
        "false\t'luaC_fullgc' is not ported yet",
        "false\t'luaC_fullgc' is not ported yet",
        "incremental",
        "incremental",
        "false\t'luaC_changemode' is not ported yet",
        "number\ttrue",
        "false\t'luaC_fullgc' is not ported yet\t2",
        "false\thandled: 'luaC_fullgc' is not ported yet",
        "false\t'luaC_fullgc' is not ported yet"
    ]
    return expect_snippet(t, code, expected)
}

/* lundump.hsc's luaU_undump before L5: a binary chunk loads as a bad one would, nil and the message */
load_gives_back_binary_chunks_as_not_ported #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(load("\27Lua"))
        \\print(load("\27Lua", "=named"))
        \\print(load("\27Lua", "@file.luac", "b"))
        \\print(load("\27Lua", "chunk"))
        \\print(load("\27Lua", nil, "t"))
        \\local parts = {"\27", "Lua", "more"}
        \\local i = 0
        \\print(load(function() i = i + 1 return parts[i] end, "=reader"))
    expected :: string.[
        "nil\tbinary string: loading a binary chunk is not ported yet",
        "nil\tnamed: loading a binary chunk is not ported yet",
        "nil\tfile.luac: loading a binary chunk is not ported yet",
        "nil\tchunk: loading a binary chunk is not ported yet",
        "nil\tattempt to load a binary chunk (mode is 't')",
        "nil\treader: loading a binary chunk is not ported yet"
    ]
    return expect_snippet(t, code, expected)
}
