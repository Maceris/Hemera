package intrinsics

import runtime from "base:runtime"

/**
 * Copy bytes from one place to another, where the two may overlap, like C's memmove.
 *
 * @param dest Where the bytes go: len bytes there are written.
 * @param source Where they come from: len bytes there are read, as they were before the copy, even where they overlap
 *     dest.
 * @param len How many bytes. 0 copies nothing.
 */
mem_copy : fn(dest : mut rawptr, source : rawptr, len : usize) : ---
/**
 * Copy bytes from one place to another that doesn't overlap it, like C's memcpy, which can be faster than mem_copy.
 *
 * @param dest Where the bytes go: len bytes there are written.
 * @param source Where they come from: len bytes there are read. They mustn't overlap dest's; if they do, what's
 *     written is undefined.
 * @param len How many bytes. 0 copies nothing.
 */
mem_copy_non_overlapping : fn(dest : mut rawptr, source : rawptr, len : usize) : ---
/**
 * Set bytes to zero, like C's memset with 0. The optimizer may leave the write out when nothing reads the bytes after;
 * secure_zero is for when it mustn't.
 *
 * @param target The first byte to zero.
 * @param len How many bytes. 0 writes nothing.
 */
mem_zero : fn(target : mut rawptr, len : usize) : ---
/**
 * Set bytes to zero always, even when nothing reads them after, for wiping secrets (docs/memory.md, Secrets).
 *
 * The write is volatile, so the optimizer can't leave it out as it can mem_zero's.
 *
 * @param target The first byte to zero.
 * @param len How many bytes. 0 writes nothing.
 */
secure_zero : fn(target : mut rawptr, len : usize) : ---
/**
 * Store what a T starts with where target points: zeros, but for its fields' defaults (docs/types.md, Structs).
 *
 * The value is written in place rather than copied there, so a relative pointer in it stays where it's stored. It's
 * what new does when has_defaults(T) is true.
 *
 * @tparam T The type to start, bound from target.
 * @param target Where the T is; all size_of(T) bytes there are written, and whatever was there is lost.
 */
store_defaults : fn[T](target : ptr[mut T]) : ---

/*
 * The float functions a CPU does in an instruction (docs/types.md, Floats). Each takes a float or a vector of floats,
 * and works lane by lane on a vector; the compiler works out the type from the first argument, and the others are of
 * the same type. They're exact: the one result IEEE 754 defines, the same on every target. Where the target lacks the
 * instruction, like an x86-64 CPU without SSE4.1 or FMA, the compiler does the same with other instructions, never
 * calling a C library.
 */
/**
 * Give the square root of a float, correctly rounded.
 *
 * @tparam F The type: f16, f32 or f64, or a vector of them.
 * @param x The number. Negative numbers have no square root here.
 * @return The float nearest the square root, of the same type; NaN for a negative x or a NaN, infinity for infinity,
 *     and x itself for either zero, so -0 gives -0.
 */
square_root : fn[F](x : F) -> F : ---
/**
 * Round a float down, to the whole number at or below it.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param x The number.
 * @return The greatest whole number not above x, of the same type: floor(-0.5) is -1. Whole numbers, infinities and
 *     zeros are given back as they are, keeping their sign, and a NaN stays a NaN.
 */
floor : fn[F](x : F) -> F : ---
/**
 * Round a float up, to the whole number at or above it.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param x The number.
 * @return The least whole number not below x, of the same type: ceil(-0.5) is -0, keeping the sign. Whole numbers,
 *     infinities and zeros are given back as they are, and a NaN stays a NaN.
 */
ceil : fn[F](x : F) -> F : ---
/**
 * Round a float toward zero, dropping its fraction.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param x The number.
 * @return The whole number between x and zero nearest x, of the same type and sign: trunc(-1.5) is -1, trunc(-0.5)
 *     is -0. Whole numbers, infinities and zeros are given back as they are, and a NaN stays a NaN.
 */
trunc : fn[F](x : F) -> F : ---
/**
 * Round a float to the nearest whole number, halfway cases to the even one, as IEEE 754's default rounding does.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param x The number.
 * @return The nearest whole number, of the same type and sign: 0.5 gives 0, 1.5 and 2.5 give 2, -0.5 gives -0.
 *     Whole numbers, infinities and zeros are given back as they are, and a NaN stays a NaN.
 */
round_even : fn[F](x : F) -> F : ---
/**
 * Convert a float to an integer type without saturating, rounding toward zero: what cast does for a number in the
 * type's range, a few instructions less, for code that has proved its value is one (docs/operators.md, Casting
 * operators). Past the range, an infinity or a NaN gives a value the program can't rely on.
 *
 * @tparam T The integer type, given explicitly, or a vector of them as many lanes as x has:
 *     to_integer_unchecked[i32](x).
 * @param x The float: f32 or f64, or a vector of them; a number within T's range.
 * @return x without its fraction, as T.
 */
to_integer_unchecked : fn[T](x : any) -> T : ---
/**
 * Multiply two floats and add a third, rounding once: x × y + z exactly, then rounded, which separate * and + may
 * not give, as the product is rounded first there.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param x The first factor.
 * @param y The second factor.
 * @param z What's added to the product.
 * @return The float nearest x × y + z, of the same type; NaN if any is a NaN, or the product is 0 × infinity, or
 *     infinities of opposite signs are added; infinities as the arithmetic gives them otherwise.
 */
fused_multiply_add : fn[F](x : F, y : F, z : F) -> F : ---
/**
 * Give the lesser of two floats, as IEEE 754-2019's minimum: a NaN wins, and -0 is less than +0.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param x One number.
 * @param y The other, of the same type.
 * @return The lesser, of the same type; a NaN if either is a NaN, and -0 for a -0 and a +0 in either order.
 */
minimum : fn[F](x : F, y : F) -> F : ---
/**
 * Give the greater of two floats, as IEEE 754-2019's maximum: a NaN wins, and +0 is greater than -0.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param x One number.
 * @param y The other, of the same type.
 * @return The greater, of the same type; a NaN if either is a NaN, and +0 for a -0 and a +0 in either order.
 */
maximum : fn[F](x : F, y : F) -> F : ---
/**
 * Give a float's magnitude with another's sign.
 *
 * @tparam F The type: f32 or f64, or a vector of them.
 * @param magnitude Where the bits but the sign come from: its magnitude, infinity, or NaN with its payload.
 * @param sign Where the sign bit comes from, a NaN's and zero's included.
 * @return magnitude with sign's sign bit, of the same type: copy_sign(2, -0) is -2.
 */
copy_sign : fn[F](magnitude : F, sign : F) -> F : ---

/**
 * Stop the program immediately by executing an illegal instruction (ud2 on x86-64, brk on AArch64),
 * which the OS treats as an abnormal termination. Doesn't depend on the OS, so it works in
 * freestanding builds too.
 *
 * Nothing in the program runs after it, deferred code included. At compile time, fails the compilation instead.
 */
trap #never_returns : fn() : ---

/**
 * Fill addresses with the return addresses of the current call stack, innermost first.
 *
 * Walks the base pointer chain, across stack segments, and through the fiber resume loop.
 * Costs nothing until called.
 * Turning the addresses into function names and lines is done separately, from debug info
 * (runtime.function_at).
 *
 * At compile time the compiler fills this in from its own interpreter's frames.
 *
 * @param addresses Where the return addresses go, from the first element on. Its count is the most that are written;
 *     elements past the result are left as they were.
 * @param skip How many frames to leave out beyond those always skipped: the first address is in the caller of the
 *     function that calls this, and 1 starts one frame further out.
 * @return How many addresses were written, from 0 to addresses.count; fewer than the count when the stack ends first.
 */
capture_stack_trace : fn(addresses : mut rawptr[], skip : usize = 0) -> usize : ---

/**
 * Give where the program's image starts in memory, so an address can be given relative to it, which is
 * the same every run: PE/COFF's __ImageBase, or ELF's __ehdr_start.
 *
 * @return The image's first byte; null where it isn't known, like an ELF image whose headers a linker script left out
 *     of memory, an object format that's neither, or compile-time code.
 */
image_base : fn() -> rawptr : ---

/**
 * Give the start and name of each Hemera function in the program, for naming the frames of a stack trace
 * (runtime.function_at).
 *
 * @return The table, read-only and good for the whole run; empty unless the program was built with debug info
 *     (--debug), and empty in compile-time code.
 */
function_names : fn() -> runtime.FunctionName[] : ---

/**
 * Give the program's import table (docs/compilation.md, Typed Libraries): each export of a typed library it calls,
 * which runtime.bind_libraries binds before main.
 *
 * @return The table, which the program holds for its whole run; empty for a program that calls no typed library, and
 *     in compile-time code.
 */
library_imports : fn() -> runtime.LibraryImports : ---

/**
 * Give the program's coverage counters, for a fuzzer (docs/testing.md, Fuzzing): one for each basic block of the
 * program's code, each bumped every time the block runs, wrapping past 255.
 *
 * @return The counters, which the fuzzer zeroes before an input and reads after; empty unless the program was built
 *     with hemera --fuzz or TargetOptions.coverage, and in compile-time code.
 */
coverage_counters : fn() -> mut u8[] : ---

/**
 * Give the integer constants the program's code compares with for equality, or switches on, for a fuzzer to put in its
 * inputs (docs/testing.md, Fuzzing): magic numbers, tags and the like, which changing bytes at random seldom comes on.
 *
 * @return Each constant once, as a u64, its bits zero-extended, at most 4096 of them, those past 1 only; empty unless
 *     the program was built with hemera --fuzz or TargetOptions.coverage, and in compile-time code.
 */
coverage_constants : fn() -> u64[] : ---

/**
 * Give the stack pointer, for code that sets up its own stack limit, like a kernel's entry before it
 * has a carrier block.
 *
 * @return The stack pointer where it's called. Frames below it may change at any call, so it's for comparing, not for
 *     reading what's there.
 */
stack_pointer : fn() -> rawptr : ---

/**
 * Hint that the caller is spinning, waiting for another thread or CPU to change something:
 * pause on x86-64, yield on AArch64. Nothing on targets without such an instruction.
 *
 * It's only a hint: it doesn't order memory, and the caller still has to read what it waits for atomically.
 */
spin_hint : fn() : ---

/*
 * Branch hints (docs/control_flow.md, Likely and Unlikely Branches), like C's __builtin_expect: the optimizer lays out
 * the path a condition almost never takes out of the way, and gives its values registers last. They're only hints:
 * each gives back its condition, and the program does the same with or without them, only faster or slower. A hint
 * counts where it's the condition of an if or a loop's while, or what one compares; a function that returns one passes
 * on its value, but not the hint.
 */
/**
 * Hint that a condition is almost always true, as for a fast path that a rare case leaves.
 *
 * @param condition The condition, evaluated as written.
 * @return condition, unchanged.
 */
likely : fn(condition : bool) -> bool : ---
/**
 * Hint that a condition is almost always false, as for a debug hook, an error or a slow path.
 *
 * @param condition The condition, evaluated as written.
 * @return condition, unchanged.
 */
unlikely : fn(condition : bool) -> bool : ---
/**
 * Hint that a condition is almost always expected; likely and unlikely are this with true and false.
 *
 * @param condition The condition, evaluated as written.
 * @param expected What condition almost always is. Only a constant, like true or a constant's value, is a hint; with
 *     anything else the call just gives back condition.
 * @return condition, unchanged.
 */
expect : fn(condition : bool, expected : bool) -> bool : ---

/*
 * The compiler's services to compile-time code (docs/compilation.md, Compile-Time Execution), which
 * runtime.COMPILE_TIME_CONTEXT is made of. Only compile-time code can call them; a call in code
 * compiled into a program is an error.
 */
/**
 * Print a log line from compile-time code, with format_string's placeholders filled in from params.
 *
 * @param level How serious it is. ERROR and FATAL fail the build; the others are only printed.
 * @param format_string The text, with placeholders (docs/format_strings.md).
 * @param params The values for the placeholders, in order.
 * @param location Where the line is reported as coming from.
 */
compile_time_log : fn(
    level : runtime.LogLevel,
    format_string : string,
    params : any[],
    location : runtime.SourceCodeLocation
) : ---
/**
 * Allocate memory for compile-time code, from the compiler's own heap.
 *
 * @param size How many bytes.
 * @param alignment What the address is a multiple of: a power of two. 0, or one that isn't a power of two, gives 16.
 * @return The memory, uninitialized, which lasts until the compile-time code finishes or compile_time_free gives it
 *     back; null if there's no memory.
 */
compile_time_allocate : fn(size : usize, alignment : usize) -> mut rawptr : ---
/**
 * Give back memory compile_time_allocate gave compile-time code.
 *
 * @param memory What compile_time_allocate returned. Null, or an address it didn't give this run, is ignored.
 */
compile_time_free : fn(memory : rawptr) : ---
/**
 * Fail the build with message at location, and stop the compile-time code there.
 *
 * @param message What went wrong, reported as an assertion's failure.
 * @param location Where the error is reported.
 */
compile_time_fail #never_returns : fn(message : string, location : runtime.SourceCodeLocation) : ---

/**
 * Fill addresses with the return addresses of a suspended fiber's call stack, starting from its innermost frame, as
 * capture_stack_trace does for the running one. For debugging stuck fibers.
 *
 * @param fiber The fiber, which is only read; it should be suspended.
 * @param addresses Where the return addresses go. Its count is the most that are written.
 * @return How many were written, from 0 to addresses.count; 0 for a fiber that is running, finished, or hasn't
 *     started.
 */
capture_fiber_stack_trace : fn(fiber : ptr[runtime.Fiber], addresses : mut rawptr[]) -> usize : ---
