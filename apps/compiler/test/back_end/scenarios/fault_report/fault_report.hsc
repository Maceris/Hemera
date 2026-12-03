/*
 * A hosted program that faults in the way its argument says: with "read", a read of address 0; with "trap", a trap.
 * The runtime's handler reports the fault and the stack (base's runtime/faults.hsc), and the process still ends with the
 * fault's own exit code.
 */
package fault_report

import intrinsics from "base:intrinsics"
import os

read_at :: fn(address : usize) -> u64 {
    return intrinsics.volatile_load_u64(cast[ptr[u64]](cast[rawptr](address)))
}

main :: fn() -> int {
    arguments :: os.arguments()
    if arguments.count < 2 {
        return 1
    }
    if arguments[1] == "trap" {
        intrinsics.trap()
    }
    return cast[int](read_at(arguments.count - 2))
}
