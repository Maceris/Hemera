package generic_atomics

import intrinsics from "base:intrinsics"

/*
 * base/intrinsics' generic atomics and volatile accesses, each with the ordering given or left to its default: 42 when
 * each gives what its named form would
 */

Shared :: struct {
    count : u32,
    total : u64,
    owner : uintptr,
    small : u8,
    place : rawptr,
}

main :: fn() -> int {
    shared : Shared
    intrinsics.atomic_store(&shared.count, 5, .RELEASE)
    if intrinsics.atomic_load(&shared.count, .ACQUIRE) != 5 {
        return 1
    }
    if intrinsics.atomic_load(&shared.count) != 5 {
        return 2
    }
    if intrinsics.interlocked_exchange_add(&shared.total, 7, .ACQUIRE_RELEASE) != 0 || shared.total != 7 {
        return 3
    }
    if intrinsics.interlocked_increment(&shared.count) != 5 || shared.count != 6 {
        return 4
    }
    if intrinsics.interlocked_decrement(&shared.count, .NO_FENCE) != 6 || shared.count != 5 {
        return 5
    }
    old, swapped := intrinsics.interlocked_compare_exchange(&shared.owner, 9, 0, .ACQUIRE)
    if old != 0 || !swapped || shared.owner != 9 {
        return 6
    }
    old, swapped = intrinsics.interlocked_compare_exchange(&shared.owner, 10, 0)
    if old != 9 || swapped {
        return 7
    }
    with { done := false }
    loop {
        _, done = intrinsics.interlocked_compare_exchange_weak(&shared.owner, 11, 9, .RELEASE)
    } while !done
    if shared.owner != 11 {
        return 8
    }
    // Ordered apart when it fails: storing it releases, failing it acquires, stronger than RELEASE's own NO_FENCE
    old, swapped = intrinsics.interlocked_compare_exchange(&shared.owner, 12, 0, .RELEASE, .ACQUIRE)
    if old != 11 || swapped || shared.owner != 11 {
        return 13
    }
    old, swapped = intrinsics.interlocked_compare_exchange_weak(&shared.owner, 12, 11, .ACQUIRE_RELEASE, .NO_FENCE)
    if old != 11 || shared.owner != (if swapped { cast[uintptr](12) } else { cast[uintptr](11) }) {
        return 14
    }
    if intrinsics.failure_order_of(.ACQUIRE_RELEASE) != .ACQUIRE || intrinsics.failure_order_of(.RELEASE) != .NO_FENCE
        || intrinsics.failure_order_of(.SEQUENTIALLY_CONSISTENT) != .SEQUENTIALLY_CONSISTENT {
        return 15
    }
    if intrinsics.interlocked_or(&shared.small, 0x0f) != 0 || intrinsics.interlocked_and(&shared.small, 0x3c, .RELEASE) != 0x0f
        || intrinsics.interlocked_xor(&shared.small, 0xff) != 0x0c || shared.small != 0xf3 {
        return 9
    }
    if intrinsics.interlocked_exchange(&shared.place, cast[rawptr](&shared)) != null || shared.place != cast[rawptr](&shared) {
        return 10
    }
    register : u32le
    intrinsics.volatile_store(&register, 0x12345678)
    if intrinsics.volatile_load(&register) != 0x12345678 {
        return 11
    }
    wide : u64
    intrinsics.volatile_store(&wide, 3)
    if intrinsics.volatile_load(&wide) != 3 {
        return 12
    }
    return 42
}
