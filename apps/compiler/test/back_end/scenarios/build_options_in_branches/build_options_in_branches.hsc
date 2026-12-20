package build_options_in_branches

/*
 * #if on constants worked out from compiler.current_build_options, in a program built with debug info and unoptimized:
 * each branch reads the program's options, not the ones compile-time code is compiled with, and a constant an #if
 * reads keeps the program's value elsewhere. main gives 42 when they do, 1 if an #if took the wrong branch, and 2 if
 * a constant read elsewhere has another value.
 */

import compiler from "base:compiler"

DEBUG_INFO :: #run compiler.current_build_options().backend_options.debug_info
UNOPTIMIZED :: #run compiler.current_build_options().backend_options.optimization_level == .O0
DEBUG :: #run compiler.current_build_options().configuration == .Debug

main :: fn() -> int {
    branches := 0
    #if DEBUG_INFO {
        branches += 1
    }
    #if UNOPTIMIZED {
        branches += 1
    }
    #if DEBUG {
        branches += 1
    }
    if branches != 3 {
        return 1
    }
    if !DEBUG_INFO || !UNOPTIMIZED || !DEBUG {
        return 2
    }
    return 42
}
