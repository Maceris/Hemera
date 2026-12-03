package main

// Neither is in std, so both are base's: no location needed
import runtime
import compiler
// std has this one
import fake_io

LIMIT :: runtime.ASSERTION_EXIT_CODE

Small #constraint :: fn(T : type) {
    compiler.require_integer(T)
}
