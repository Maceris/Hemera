package atomic_store_acquire

import intrinsics from "base:intrinsics"

// A store can't acquire: StoreOrder has no ACQUIRE
main :: fn() {
    value : u32
    intrinsics.atomic_store(&value, 1, .ACQUIRE)
}
