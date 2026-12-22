/*
 * A local declared with --- isn't given a value (docs/types.md): its bytes are what the stack held, not zeros, so a big
 * buffer costs nothing until it's written. The test looks at the code generated for it, not at what it reads.
 */

package uninitialized

/** Writes through at, so what it points at stays memory. */
fill #export("fill") :: fn(at : ptr[mut u8[4096]], value : u8) {
    at[0] = value
}

left_alone #export("left_alone") :: fn(value : u8) -> u8 {
    buffer : u8[4096] = ---
    fill(&buffer, value)
    return buffer[0]
}

zeroed #export("zeroed") :: fn(value : u8) -> u8 {
    buffer : u8[4096]
    fill(&buffer, value)
    return buffer[0]
}

main :: fn() -> int {
    if left_alone(20) + zeroed(22) != 42 {
        return 1
    }
    return 42
}
