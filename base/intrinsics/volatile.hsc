package intrinsics

import compiler from "base:compiler"

/*
 * Volatile loads and stores, for memory-mapped device registers.
 *
 * Each one is exactly one access of the given width, which the compiler never removes,
 * merges, splits or invents, and never reorders with other volatile accesses. They are
 * not atomic and don't order other memory accesses or other CPUs; use the atomic fences
 * for that.
 *
 * Not for sharing memory between threads, which needs atomics.
 *
 * Each width has its own, named for it, and volatile_load and volatile_store are them for any
 * integer of 1, 2, 4 or 8 bytes, byte-ordered ones like u32le included, as the named ones of its
 * size are: volatile_load(&registers.status) where status is a u32le.
 */

/**
 * Require that T has volatile accesses: an integer of 1, 2, 4 or 8 bytes, byte-ordered ones included.
 *
 * @param T The type to check.
 */
Volatile #constraint :: fn(T : type) {
    //HEMERA(gap): size_of(T) isn't worked out in a constraint, where T is a type value, so the types are listed
    compiler.require(
        T == u8 || T == i8 || T == u16 || T == i16 || T == u32 || T == i32 || T == u64 || T == i64 || T == int || T == uint
            || T == uintptr || T == u16le || T == i16le || T == u32le || T == i32le || T == u64le || T == i64le || T == u16be
            || T == i16be || T == u32be || T == i32be || T == u64be || T == i64be,
        "% has no volatile accesses: they're on integers of 1, 2, 4 or 8 bytes",
        T
    )
}

/**
 * Read a value with one volatile access, as volatile_load_u8 to volatile_load_u64 do.
 *
 * @param source Where it is, naturally aligned, like a device register; it's read exactly once.
 * @return What was there, in the byte order T says: the target's for a plain integer.
 */
volatile_load : fn[T : Volatile](source : ptr[T]) -> T : ---
/**
 * Write a value with one volatile access, as volatile_store_u8 to volatile_store_u64 do.
 *
 * @param target Where it goes, naturally aligned, like a device register; it's written exactly once.
 * @param value What to write, in the byte order T says: the target's for a plain integer.
 */
volatile_store : fn[T : Volatile](target : ptr[mut T], value : T) : ---

/**
 * Read a byte with one volatile access.
 *
 * @param source The byte, like a device register; it's read exactly once.
 * @return What was there.
 */
volatile_load_u8 : fn(source : ptr[u8]) -> u8 : ---
/**
 * Read two bytes with one volatile access, in the target's byte order.
 *
 * @param source Where they are, aligned to 2 bytes as a u16 is; they're read exactly once.
 * @return What was there.
 */
volatile_load_u16 : fn(source : ptr[u16]) -> u16 : ---
/**
 * Read four bytes with one volatile access, in the target's byte order.
 *
 * @param source Where they are, aligned to 4 bytes as a u32 is; they're read exactly once.
 * @return What was there.
 */
volatile_load_u32 : fn(source : ptr[u32]) -> u32 : ---
/**
 * Read eight bytes with one volatile access, in the target's byte order.
 *
 * @param source Where they are, aligned to 8 bytes as a u64 is; they're read exactly once.
 * @return What was there.
 */
volatile_load_u64 : fn(source : ptr[u64]) -> u64 : ---

/**
 * Write a byte with one volatile access.
 *
 * @param target The byte, like a device register; it's written exactly once.
 * @param value What to write.
 */
volatile_store_u8 : fn(target : ptr[mut u8], value : u8) : ---
/**
 * Write two bytes with one volatile access, in the target's byte order.
 *
 * @param target Where they go, aligned to 2 bytes as a u16 is; they're written exactly once.
 * @param value What to write.
 */
volatile_store_u16 : fn(target : ptr[mut u16], value : u16) : ---
/**
 * Write four bytes with one volatile access, in the target's byte order.
 *
 * @param target Where they go, aligned to 4 bytes as a u32 is; they're written exactly once.
 * @param value What to write.
 */
volatile_store_u32 : fn(target : ptr[mut u32], value : u32) : ---
/**
 * Write eight bytes with one volatile access, in the target's byte order.
 *
 * @param target Where they go, aligned to 8 bytes as a u64 is; they're written exactly once.
 * @param value What to write.
 */
volatile_store_u64 : fn(target : ptr[mut u64], value : u64) : ---
