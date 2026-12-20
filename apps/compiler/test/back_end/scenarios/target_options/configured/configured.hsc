/*
 * A target built with debug info for release: main returns 42 if its code is told it's built for release, with debug
 * info, in an #if as elsewhere.
 */

package configured

import compiler from "base:compiler"

RELEASE :: #run compiler.current_build_options().configuration == .Release
DEBUG_INFO :: #run compiler.current_build_options().backend_options.debug_info

main :: fn() -> int {
    branched := false
    #if DEBUG_INFO {
        branched = true
    }
    if RELEASE && DEBUG_INFO && branched {
        return 42
    }
    return 1
}
