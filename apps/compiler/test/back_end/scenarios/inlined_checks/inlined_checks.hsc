/*
 * A small helper whose check ends the program through a function taking #caller_location, called from a loop: the
 * location goes as the address of a constant (docs/calling_convention.md, Large Values), so the helper costs LLVM's
 * inliner little and is inlined. main gives 42 if every slot read back.
 */
package inlined_checks

import intrinsics from "base:intrinsics"
import os
import runtime from "base:runtime"

Stack :: struct #scoped {
    slots : mut int[],
}

// Ends the program, naming the caller.
overrun :: fn(location := #caller_location) #never_returns {
    runtime.assert(false, "a slot past the stack's end", location)
    intrinsics.trap()
}

// Slot i, checked.
slot_of :: fn(stack : ptr[Stack], i : usize) -> ptr[mut int] {
    if i >= stack.slots.count {
        overrun()
    }
    return &stack.slots[i]
}

main :: fn() -> int {
    storage : int[8]
    stack := Stack.{ slots = storage }
    // os.arguments().count is 1, so nothing's folded away before it runs
    one :: os.arguments().count
    for i in 0..<8 * one {
        slot_of(&stack, i)^ = cast[int](i)
    }
    total := 0
    for i in 0..<8 * one {
        total += slot_of(&stack, i)^
    }
    // 0 + 1 + ... + 7
    return total + 14
}
