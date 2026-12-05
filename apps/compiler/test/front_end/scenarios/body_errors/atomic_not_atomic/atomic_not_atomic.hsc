package atomic_not_atomic

import intrinsics from "base:intrinsics"

// A float has no atomic operations, so its generic atomic can't be made
main :: fn() -> f64 {
    value : f64
    return intrinsics.atomic_load(&value, .ACQUIRE)
}
