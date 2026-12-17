/*
 * A build package for the back end's test of compile-time permissions: its step runs a program through std/os's
 * run_process, which checks the permissions itself, so it works only when the command line grants --allow-run. A
 * package it imports is never granted them. The step reports a warning with the program's exit code, and one if the
 * imported package's #run code was granted them, which it shouldn't be.
 */
package build

import compiler from "base:compiler"
import imported from "../imported"
import os from "std:os"

#if OS == .Windows {
    SHELL :: "cmd.exe"
    FLAG :: "/c"
}
#else {
    SHELL :: "/bin/sh"
    FLAG :: "-c"
}

runs_a_shell :: fn(inputs: compiler.TargetOutput[]) -> bool {
    if imported.GRANTED {
        compiler.report_warning(#source_location, "an imported package's #run was granted the build's permissions")
    }
    finished :: match os.run_process(SHELL, string.[FLAG, "exit 7"]) {
        case Ok(result) => result
        case Error(error) => {
            compiler.report_error(#source_location, "can't run the shell: %", error)
            return false
        }
    }
    compiler.report_warning(#source_location, "the shell exited with %", finished.exit_code)
    return finished.exit_code == 7
}

build :: fn() {
    _ = compiler.add_step(runs_a_shell, compiler.BuildNode.[])
}

#run build()
