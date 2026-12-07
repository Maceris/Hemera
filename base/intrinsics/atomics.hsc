package intrinsics

import compiler from "base:compiler"

/*
 * Atomic operations, each on one naturally aligned value.
 *
 * Without a suffix, an operation is sequentially consistent. The suffixes choose a weaker
 * ordering: _acquire for loads and read-modify-writes, _release for stores and
 * read-modify-writes, _acquire_release for read-modify-writes, and _no_fence, which is
 * atomic but orders nothing else.
 *
 * A _weak compare-exchange may fail even when the value matched, which is cheaper on
 * architectures without a single compare-exchange instruction (ARM, RISC-V). Use it in
 * retry loops. Its ordering suffix comes after _weak.
 *
 * They're made by atomic_operations below, so they aren't written out here. Each is named for its
 * operation, then its type, then its ordering, and comes in every type: i8, u8, i16, u16, i32, u32,
 * i64, u64, i128, u128, int, uint, uintptr and rawptr. For a type T:
 *
 *   atomic_load_T[_acquire | _no_fence]
 *       : fn(target: ptr[T]) -> T
 *   atomic_store_T[_release | _no_fence]
 *       : fn(target: ptr[mut T], value: T)
 *   interlocked_and_T, interlocked_or_T, interlocked_xor_T, interlocked_exchange_T,
 *   interlocked_exchange_add_T[_acquire | _release | _acquire_release | _no_fence]
 *       : fn(target: ptr[mut T], value: T) -> T
 *   interlocked_increment_T, interlocked_decrement_T[_acquire | _release | _acquire_release | _no_fence]
 *       : fn(target: ptr[mut T]) -> (old: T)
 *   interlocked_compare_exchange_T[_weak][_acquire | _release | _acquire_release | _no_fence]
 *       : fn(target: ptr[mut T], exchange: T, expected: T) -> (old: T, success: bool)
 *
 * Every interlocked operation gives the value target held before it. A compare-exchange stores
 * exchange only if target held expected, and success says whether it did. For example:
 *
 *   count := atomic_load_u32_acquire(&shared.count)
 *   atomic_store_u64_release(&shared.ready, 1)
 *   before :: interlocked_exchange_add_uint(&total, 4)          // total was before, is now before + 4
 *   old :: interlocked_decrement_u32(&object.references)        // the last reference if old == 1
 *   _, claimed :: interlocked_compare_exchange_u32(&slot.owner, me, 0)
 *
 * To see them all, as Hemera, compile with --show-inserted=atomics.hsc:<the #insert's line>.
 *
 * Each also has a generic form, without the type or the ordering in its name, which takes the
 * ordering as its last argument, a compile-time enum member, and does exactly what the named one does:
 *
 *   count := atomic_load(&shared.count, .ACQUIRE)
 *   atomic_store(&shared.ready, 1, .RELEASE)
 *   old :: interlocked_decrement(&object.references)
 *   _, claimed :: interlocked_compare_exchange_weak(&slot.owner, me, 0, .ACQUIRE)
 *
 * A generic compare-exchange also takes how it's ordered when it fails, after order, which the named ones work out
 * from their suffix (failure_order_of):
 *
 *   _, claimed :: interlocked_compare_exchange_weak(&slot.owner, me, 0, .ACQUIRE, .NO_FENCE)
 */

#insert atomic_operations()

/** How an atomic load is ordered with the loads and stores around it. */
LoadOrder :: enum {
    /** In one order every thread agrees on with every other sequentially consistent operation, and acquiring. */
    SEQUENTIALLY_CONSISTENT,
    /** Later loads and stores stay after it, and see what was done before the release store it reads from. */
    ACQUIRE,
    /** Atomic, but orders nothing else. */
    NO_FENCE,
}

/** How an atomic store is ordered with the loads and stores around it. */
StoreOrder :: enum {
    /** In one order every thread agrees on with every other sequentially consistent operation, and releasing. */
    SEQUENTIALLY_CONSISTENT,
    /** Earlier loads and stores stay before it, and are seen by an acquire load that reads what it stored. */
    RELEASE,
    /** Atomic, but orders nothing else. */
    NO_FENCE,
}

/** How an atomic read-modify-write, like an interlocked operation, is ordered with the loads and stores around it. */
MemoryOrder :: enum {
    /**
     * In one order every thread agrees on with every other sequentially consistent operation, and both of the others.
     */
    SEQUENTIALLY_CONSISTENT,
    /** Its read acquires, as an ACQUIRE load does. */
    ACQUIRE,
    /** Its write releases, as a RELEASE store does. */
    RELEASE,
    /** Both. */
    ACQUIRE_RELEASE,
    /** Atomic, but orders nothing else. */
    NO_FENCE,
}

/**
 * Require that T has atomic operations: an integer of 1, 2, 4, 8 or 16 bytes, or a rawptr.
 *
 * @param T The type to check.
 */
Atomic #constraint :: fn(T : type) {
    compiler.require(
        T == rawptr
            || T == i8
            || T == u8
            || T == i16
            || T == u16
            || T == i32
            || T == u32
            || T == i64
            || T == u64
            || T == i128
            || T == u128
            || T == int
            || T == uint
            || T == uintptr,
        "% has no atomic operations: they're on integers and rawptr",
        T
    )
}

/**
 * Read a value atomically, as atomic_load_T with order's suffix does.
 *
 * @param target The value, naturally aligned.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held.
 */
atomic_load : fn[T : Atomic, order](target : ptr[T], order : LoadOrder = .SEQUENTIALLY_CONSISTENT) -> T : ---
/**
 * Write a value atomically, as atomic_store_T with order's suffix does.
 *
 * @param target Where it goes, naturally aligned.
 * @param value What to write.
 * @param order How it's ordered: sequentially consistent unless given.
 */
atomic_store : fn[T : Atomic, order](
    target : ptr[mut T],
    value : T,
    order : StoreOrder = .SEQUENTIALLY_CONSISTENT
) : ---
/**
 * Bitwise-and a value into target atomically.
 *
 * @param target The value to change, naturally aligned.
 * @param value What to and it with.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held before.
 */
interlocked_and : fn[T : Atomic, order](
    target : ptr[mut T],
    value : T,
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT
) -> T : ---
/**
 * Bitwise-or a value into target atomically.
 *
 * @param target The value to change, naturally aligned.
 * @param value What to or it with.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held before.
 */
interlocked_or : fn[T : Atomic, order](
    target : ptr[mut T],
    value : T,
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT
) -> T : ---
/**
 * Bitwise-exclusive-or a value into target atomically.
 *
 * @param target The value to change, naturally aligned.
 * @param value What to exclusive-or it with.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held before.
 */
interlocked_xor : fn[T : Atomic, order](
    target : ptr[mut T],
    value : T,
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT
) -> T : ---
/**
 * Replace a value atomically.
 *
 * @param target The value to replace, naturally aligned.
 * @param value What to put there.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held before.
 */
interlocked_exchange : fn[T : Atomic, order](
    target : ptr[mut T],
    value : T,
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT
) -> T : ---
/**
 * Add to a value atomically, wrapping as + does.
 *
 * @param target The value to add to, naturally aligned.
 * @param value What to add.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held before.
 */
interlocked_exchange_add : fn[T : Atomic, order](
    target : ptr[mut T],
    value : T,
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT
) -> T : ---
/**
 * Add one to a value atomically, wrapping as + does.
 *
 * @param target The value to add to, naturally aligned.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held before.
 */
interlocked_increment : fn[T : Atomic, order](
    target : ptr[mut T],
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT
) -> (old : T) : ---
/**
 * Take one from a value atomically, wrapping as - does.
 *
 * @param target The value to take from, naturally aligned.
 * @param order How it's ordered: sequentially consistent unless given.
 * @return What target held before: 1 when this made it 0.
 */
interlocked_decrement : fn[T : Atomic, order](
    target : ptr[mut T],
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT
) -> (old : T) : ---
/**
 * Store exchange in target atomically, if target holds expected.
 *
 * @param target The value to compare and replace, naturally aligned.
 * @param exchange What to store when target holds expected.
 * @param expected What target has to hold.
 * @param order How it's ordered when it stores: sequentially consistent unless given.
 * @param failure_order How it's ordered when it doesn't store, which only reads: as order's own read unless given, so
 *     ACQUIRE for ACQUIRE_RELEASE and NO_FENCE for RELEASE (failure_order_of). It may be stronger than order's, like
 *     .ACQUIRE with .RELEASE; a retry loop often gives .NO_FENCE, since it reads again anyway.
 * @return What target held before, and whether exchange was stored.
 */
interlocked_compare_exchange : fn[T : Atomic, order, failure_order](
    target : ptr[mut T],
    exchange : T,
    expected : T,
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT,
    failure_order : LoadOrder = failure_order_of(order)
) -> (old : T, success : bool) : ---
/**
 * Store exchange in target atomically, if target holds expected, but maybe not even then: success can be false when
 * the value matched. It's cheaper where there's no single compare-exchange instruction (ARM, RISC-V), so it's for retry
 * loops.
 *
 * @param target The value to compare and replace, naturally aligned.
 * @param exchange What to store when target holds expected.
 * @param expected What target has to hold.
 * @param order How it's ordered when it stores: sequentially consistent unless given.
 * @param failure_order How it's ordered when it doesn't store, as interlocked_compare_exchange takes it.
 * @return What target held before, and whether exchange was stored.
 */
interlocked_compare_exchange_weak : fn[T : Atomic, order, failure_order](
    target : ptr[mut T],
    exchange : T,
    expected : T,
    order : MemoryOrder = .SEQUENTIALLY_CONSISTENT,
    failure_order : LoadOrder = failure_order_of(order)
) -> (old : T, success : bool) : ---

/**
 * Give how a compare-exchange ordered by order is ordered when it fails, unless it's given another: as order's read,
 * since a failure stores nothing to release.
 *
 * @param order How the compare-exchange is ordered when it stores.
 * @return ACQUIRE for ACQUIRE and ACQUIRE_RELEASE, NO_FENCE for RELEASE and NO_FENCE, and SEQUENTIALLY_CONSISTENT for
 *     SEQUENTIALLY_CONSISTENT.
 */
failure_order_of :: fn(order : MemoryOrder) -> LoadOrder {
    match order {
        case .SEQUENTIALLY_CONSISTENT => return .SEQUENTIALLY_CONSISTENT
        case .ACQUIRE, .ACQUIRE_RELEASE => return .ACQUIRE
        case .RELEASE, .NO_FENCE => return .NO_FENCE
    }
}

/**
 * Keep the compiler from moving later loads and stores before earlier loads, without ordering what the CPU does.
 *
 * It emits no instructions: it's for memory only this CPU sees, like what an interrupt handler on it shares with the
 * code it interrupts.
 */
compiler_fence_acquire : fn() : ---
/**
 * Keep the compiler from moving later loads and stores before earlier loads, or earlier loads and stores after later
 * stores, without ordering what the CPU does.
 *
 * It emits no instructions: it's for memory only this CPU sees.
 */
compiler_fence_acquire_release : fn() : ---
/**
 * Keep the compiler from moving earlier loads and stores after later stores, without ordering what the CPU does.
 *
 * It emits no instructions: it's for memory only this CPU sees.
 */
compiler_fence_release : fn() : ---
/**
 * Keep the compiler from moving any load or store across it, store-to-load included, without ordering what the CPU
 * does.
 *
 * It emits no instructions: it's for memory only this CPU sees.
 */
compiler_fence_sequentially_consistent : fn() : ---

/** Keep later loads and stores from moving before earlier loads, for the compiler and the CPU. */
fence_acquire : fn() : ---
/**
 * Keep later loads and stores from moving before earlier loads, and earlier loads and stores from moving after later
 * stores, for the compiler and the CPU.
 */
fence_acquire_release : fn() : ---
/** Keep earlier loads and stores from moving after later stores, for the compiler and the CPU. */
fence_release : fn() : ---
/**
 * Make a full barrier, for the compiler and the CPU: no load or store moves across it, store-to-load ordering
 * included, which acquire and release fences don't give.
 */
fence_sequentially_consistent : fn() : ---

/**
 * Make the atomic operations' declarations, from three lists: the types they come in, the orderings each kind of
 * operation takes, and the operations themselves, each with its signature.
 *
 * It runs when the package is compiled, through the #insert above; a list longer than AtomicDeclarations holds fails
 * the build.
 *
 * @return A declaration for each operation, in each type and each ordering, as one list of code.
 */
atomic_operations :: fn() -> compiler.Code {
    types :: compiler.Code.[
        compiler.type_code(i8),
        compiler.type_code(u8),
        compiler.type_code(i16),
        compiler.type_code(u16),
        compiler.type_code(i32),
        compiler.type_code(u32),
        compiler.type_code(i64),
        compiler.type_code(u64),
        compiler.type_code(i128),
        compiler.type_code(u128),
        compiler.type_code(int),
        compiler.type_code(uint),
        compiler.type_code(uintptr),
        compiler.type_code(rawptr)
    ]
    load_orderings :: string.["", "_acquire", "_no_fence"]
    store_orderings :: string.["", "_release", "_no_fence"]
    read_modify_write_orderings :: string.["", "_acquire", "_acquire_release", "_no_fence", "_release"]

    made : AtomicDeclarations
    for T in types {
        type_name :: compiler.code_text(T)
        for ordering in load_orderings {
            add_atomic(&made, #code {
                #insert compiler.name("atomic_load_", type_name, ordering) : fn(
                    target : ptr[#insert T]
                ) -> #insert T : ---
            })
        }
        for ordering in store_orderings {
            add_atomic(&made, #code {
                #insert compiler.name("atomic_store_", type_name, ordering) : fn(
                    target : ptr[mut #insert T],
                    value : #insert T
                ) : ---
            })
        }
        for ordering in read_modify_write_orderings {
            // Each gives the value from before
            for operation in string.["and", "exchange", "exchange_add", "or", "xor"] {
                add_atomic(&made, #code {
                    #insert compiler.name("interlocked_", operation, "_", type_name, ordering) : fn(
                        target : ptr[mut #insert T],
                        value : #insert T
                    ) -> #insert T : ---
                })
            }
            for operation in string.["increment", "decrement"] {
                add_atomic(&made, #code {
                    #insert compiler.name("interlocked_", operation, "_", type_name, ordering) : fn(
                        target : ptr[mut #insert T]
                    ) -> (old : #insert T) : ---
                })
            }
            for weak in string.["", "_weak"] {
                add_atomic(&made, #code {
                    #insert compiler.name("interlocked_compare_exchange_", type_name, weak, ordering) : fn(
                        target : ptr[mut #insert T],
                        exchange : #insert T,
                        expected : #insert T
                    ) -> (old : #insert T, success : bool) : ---
                })
            }
        }
    }
    // The rest hold no code, which a list leaves out
    return compiler.list(made.codes)
}

/** The declarations atomic_operations makes, in the first count of codes. */
AtomicDeclarations :: struct {
    /** Room for the declarations, each one's code; those past count hold no code. */
    codes : compiler.Code[1024],
    /** How many of codes are made, from 0 to 1024. */
    count #at_most(codes.count) : usize,
}

/**
 * Add a declaration to those atomic_operations makes.
 *
 * @param made Where it goes, after the count already there.
 * @param code The declaration. If made is already full, it's left out, and the build fails with an error at the
 *     caller.
 */
add_atomic :: fn(made : ptr[mut AtomicDeclarations], code : compiler.Code) {
    if made.count < made.codes.count {
        made.codes[made.count] = code
        made.count += 1
    }
    else {
        compiler.report_error(#source_location, "more atomic operations than AtomicDeclarations holds")
    }
}
