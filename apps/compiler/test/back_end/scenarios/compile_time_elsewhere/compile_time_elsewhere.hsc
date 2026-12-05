package compile_time_elsewhere

import runtime from "base:runtime"

/**
 * Double a count, reporting a negative one on standard error: compile-time code that reaches base's output, through
 * the target system's functions, without running it.
 *
 * @param count The count.
 * @return Twice count.
 */
doubled :: fn(count : int) -> int {
    if count < 0 {
        buffer := runtime.output_buffer(.ERROR)
        runtime.output_text(&buffer, "negative\n")
        runtime.output_flush(&buffer)
    }
    return count * 2
}

/** Worked out at compile time, on the host, whatever the program's system. */
SIX :: doubled(3)

main :: fn() -> int {
    return SIX - 6
}
