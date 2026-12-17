/*
 * A package the build package imports, whose own #run code runs without the build's permissions
 * (docs/compilation.md, Compile-Time Permissions).
 */
package imported

import compiler from "base:compiler"

/** Whether this package's #run code was granted running programs: never, whatever the command line says. */
GRANTED :: #run compiler.build_permissions().run_processes
