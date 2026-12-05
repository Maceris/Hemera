package compile_time_defaults

import intrinsics from "base:intrinsics"
import compile_time_defaults_lib as lib from "../compile_time_defaults_lib"

// A compile-time parameter a call leaves out takes its default, which binds it as an argument would (docs/types.md)

Counters :: struct {
    count : u32,
    total : u64,
    place : rawptr,
    register : u32le,
}

main :: fn() -> bool {
    small : u8[8] = lib.chunk()
    wide : u8[16] = lib.chunk(16)
    word : u8[4] = lib.bytes_of(cast[u32](1))
    pair : u8[2] = lib.bytes_of(cast[u32](1), 2)
    counters : Counters
    intrinsics.atomic_store(&counters.count, 1)
    _ = intrinsics.atomic_load(&counters.count, .ACQUIRE)
    _ = intrinsics.interlocked_exchange_add(&counters.total, 2)
    _, _ = intrinsics.interlocked_compare_exchange_weak(&counters.place, null, null, .ACQUIRE_RELEASE)
    intrinsics.volatile_store(&counters.register, 3)
    return small.count + wide.count + word.count + pair.count == 30 && !lib.is_loud() && lib.is_loud(.LOUD)
        && intrinsics.volatile_load(&counters.register) == 3
}
