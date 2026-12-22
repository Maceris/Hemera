# Directives

## Compilation

`#assert` is used to check conditions at compile time. If the condition evaluates to false, 
we stop the build and throw an error.

```
#assert size_of(Foo) >= size_of(Bar)
```

The condition is worked out when compiling: literals and named constants, with arithmetic, comparisons, `&&` and `||`,
the bitwise operators and shifts, `cast` from one integer type to another (which wraps, as at run time) or of an enum
member to an integer type, builtins like
`size_of` and `offset_of`, a constant array's `count`, from its type or the elements of its literal, and calls,
which are run at compile time.

```
#assert cast[u32](READ | WRITE) == 3
#assert cast[u8](300) == 44
#assert NAMES.count == 2 // NAMES :: string.["read", "write"]
```

In a function body, `#assert` also sees the function's own constants, which hide the package's names as they do
anywhere in the body: a constant of one name, like `n :: 2`, by its value, worked out with the names it saw where
it's defined, and an array literal's `count`. A variable, or a constant whose value comes from one, isn't known
while compiling, and is an error.

```
name_of :: fn(source : Source) -> string {
    names :: string.["None", "Mouse", "Keyboard"]
    #assert names.count == SOURCE_COUNT
    return names[cast[usize](source)]
}
```

We also have a runtime assert, where the handler can be specified, and the compiler
will behave similarly if you do a `#run assert(/*...*/, "Custom error here")`, but that version
allows for a specific error message instead of the `#assert /* expression */` reporting style.

The runtime `assert` calls `context.assertion_handler` when the assertion is false, which can be changed with
`push_context`. Handlers end the program: `AssertionHandler` is `#never_returns`, so execution never continues
past a failed assertion. If an assertion fails inside a handler, `assert` stops the program with `intrinsics.trap()`
(an illegal instruction) instead of calling the handler again. At compile time, that fails the build.

A hosted program starts with `runtime.printing_assertion_handler`, which writes the message, where the assertion was
and the stack to standard error, then ends the process with `runtime.ASSERTION_EXIT_CODE` (134):

```
assertion failed: count must be positive
    at src/main.hsc:10:18, in check
    0x146a  app.main+0x6a
    0x15bd
    (hemera --symbolize=app.exe 0x146a 0x15bd for files and lines)
```

The stack is its return addresses, innermost first, starting in `assert` (or where it was inlined), as offsets into
the program's image, which are the same every run. With debug info, each is followed by the Hemera function it's in,
and `hemera --symbolize` gives their files and lines (see [compilation.md](compilation.md#debug-info)). Freestanding
programs start with `MINIMAL_CONTEXT`'s `trap_assertion_handler`, which traps.

The checks the language does at run time fail the same way, through `context.assertion_handler` with a message
saying what went wrong:

* integer division or remainder by zero
* unwrapping an empty optional

Running out of stack, on a target that doesn't grow its stacks, traps instead (see
[calling_convention.md](calling_convention.md#prologue-stack-check)).

A hardware fault, like reading memory that isn't there or a trap, doesn't go through the handler, as nothing can
continue past one, but on Windows on x86-64, Linux on x86-64, AArch64 and RISC-V, and macOS, the runtime reports it the
same way before the process ends (base's `runtime/faults.hsc`): what it was, then the stack from the faulting
instruction outward. A trap instruction is "illegal instruction" where it raises SIGILL, and "trap instruction" on
AArch64, where it raises SIGTRAP. The process still ends as the fault would have ended it, with the same exit code or
signal, so a debugger or crash reporter sees it unchanged:

```
fault: access violation reading address 0x0
    0x1a2b  app.parse+0x4b
    0x1c05  app.main+0x35
    (hemera --symbolize=app.exe 0x1a2b 0x1c05 for files and lines)
```

On Windows only faults in the program's own image are reported, since a DLL may handle its own; on Linux and macOS the
handler runs on an alternate signal stack each thread is given (64 KiB), so it has room after the stack runs out. Only
the first fault is reported.

Array indexes aren't checked at run time, since they must be proven in bounds at compile time
(see [types.md](types.md#bounds-checking)). Integer overflow isn't a check either: it wraps (two's complement).

`#if` used to conditionally include sections of code, evaluated (as in chosen, not executed) at compile time.
The boolean expression is executed at compile time, but the block is either included in the code or not. 
Also used with `#else_if` and `#else`.

```
foo :: fn() {
    #if OS == .Windows {
        init_socket()
    }
}
```

`OS` and `TARGET_ARCH`, the target's members of `compiler.OperatingSystem` and `compiler.Architecture`, are values
as well, so they can be compared in ordinary code and constants too (`ON_WINDOWS :: OS == .Windows`).

`#is_compile_time` evaluates to `true` during compile time and `false` during run time.

An `if` whose condition `#is_compile_time` decides, alone or through `!`, `&&` and `||` (like
`#is_compile_time && !allowed()`), only has the branch that can run generated. So a function can call what only works
at compile time, like `compiler.report_error`, in a branch that only compile-time code takes, and still be used in the
program. Both branches are checked.

`#code(expression)` and `#code { statements }` quote code, giving a `compiler.Code`, and `#insert` in a quote puts a
value there: code, a type or a literal. Outside a quote, `#insert` puts code into the program: in a body, at the top
level of a file, or among a struct's, union's or enum's members or a `match`'s or `switch`'s cases (see
[compilation.md](compilation.md#code-values)). A [`#macro`](#macro) call is an `#insert` of what the macro gives.

`#run` specifies code should be run during compile time. It is followed by an expression to execute.

When the `#run` directive appears at the top level of a file, it is executed when that file gets processed (each unique file should be processed once).
When included in the body of a function, it is executed when that function is processed.
When included in places like the right-hand side of an expression, function arguments, etc. it will be evaluated as an expression and the result used as if it were
a constant value. Its type is the one the expression has at run time: `N :: #run 3 + 4` is still untyped, fitting any
number type, but an `if` gives an `int`, so `LIMIT :: #run (if SMALL { 3 } else { 128 })` is one, and
`LIMIT : u32 : #run (if SMALL { 3 } else { 128 })` a `u32`.

```
#run println("I am processing a file")

example :: fn() {
    #run println("I am processing example()")

    // equivalent to writing some_fn(21), assuming fibonacci() behaves as expected
    some_fn(#run fibonacci(8))
}
```

## Constants

### `#externally_initialized`

`#externally_initialized` on a top-level constant means its value is only the initial contents of the program's image.
Something outside the program, like a bootloader, a loader or a tool run after linking, may replace it before the program starts,
and the program sees the replaced value. It's placed after the identifier in a declaration.

```
MEMORY_MAP_REQUEST #externally_initialized #section(".limine_requests") :: MemoryMapRequest.{
    id = u64.[COMMON_MAGIC_0, COMMON_MAGIC_1, 0x67cf3d9d378a806f, 0xe304acdfc50c3c62],
}

memory_map :: fn() -> ptr[MemoryMapResponse]? {
    // Read from the image at run time, never replaced by the initializer's null
    return MEMORY_MAP_REQUEST.response
}
```

* It's always in the output, even if nothing in the program uses it.
* Reads at run time load it from the image. The compiler never replaces a read with the initializer, but may still assume
  the value doesn't change while the program runs.
* It's still a constant: it can't be assigned to, and `&` gives a `ptr[T]`, not a `ptr[mut T]`.
* Reading it at compile time is an error, since the value isn't known until the program is loaded. Its address and
  `size_of`/`align_of` are fine.

This isn't a mutable global. The value is fixed before the program's first instruction, and is the same for every reader
for the whole run, the same way relocations already fill in addresses when a position-independent program is loaded.

### `#section`

`#section(name)` places an `#externally_initialized` constant in the output section `name`, for a linker script to place.
It's only allowed together with `#externally_initialized`. Every other constant goes in the read-only data section on
platforms that have one.

The compiler doesn't promise an order between constants in the same section.
When an order matters, put them in separate sections and order those in the linker script.

```
REQUESTS_START #externally_initialized #section(".limine_requests_start") :: REQUESTS_START_MARKER
REQUESTS_END #externally_initialized #section(".limine_requests_end") :: REQUESTS_END_MARKER
```

## Control

`#at_least_once` causes a loop operation to occur at least once, skipping the first condition check. This is equivalent to turning a C while loop into a do-while loop.

`#fall_through` is used in switch statements to fall through (continue on) to the next case.

`#reverse` indicates a loop over a range should be done in reverse, for example:

```
for i in 0..=10 #reverse {
    println(value)
}
```

## Enums

`#backed_by(x)` is used to specify `x` as the backing type, which must be one of the unsigned integer types (u8, u16, u32, u64, u128). By default enums are backed by uint.

## Functions

### `#constraint`

`#constraint` after a function's name makes it a constraint, which generics can name to say what they need from their
parameters (see [types.md](types.md#constraints)):

```
Equatable #constraint :: fn(T : type) {
    require_equality(T)
}
```

A constraint only runs at compile time, while generics that use it are checked, so it's made of `base/compiler`'s
requirements (`compiler.require_*`, `compiler.require`, `compiler.note`, and `compiler.require_any` for
alternatives), calls to other constraints, and what compile-time code can always do. It's never generated into the program.

### `#macro`

`#macro` after a function's name makes it a macro: a function giving a `compiler.Code`, called as `name!(...)`, whose
code is put where the call is, hygienically (see [compilation.md](compilation.md#macros)):

```
swap #macro :: fn(a : compiler.Code, b : compiler.Code) -> compiler.Code {
    return #code {
        temporary := #insert a
        #insert a = #insert b
        #insert b = temporary
    }
}
```

`#export` on a function marks it as part of a library or program's public interface.
This is placed after the identifier in a declaration. A typed library's `#export` functions are its interface, which
programs call through it (see [compilation.md](compilation.md#typed-libraries)).

```
example #export :: fn() {
    /* ... */
}
```

An `#export` is exported by its own name, or by `#link_name("symbol")` when that has to be different, as for a name a
Hemera identifier can't have, like C's `_Exit`. Hemera code still calls it by its own name; the symbol is only what's
outside the program sees. A typed library's interface lists its exports by their own names.

```
exit_now #export #link_name("_Exit") #calling_convention(.c) #no_context :: fn(code : i32) #never_returns {
    /* ... */
}
```

You could in theory put this on a function inside other functions, as they are effectively hoisted out anyway.
However that is a fairly confusing thing to do, since it's visible outside the program by name but must be passed 
around by function pointer inside the program, so it's discouraged.

`#calling_convention(.interrupt)` makes a function an interrupt handler, entered by the CPU instead of called
(x86-64 only). It is also placed after the identifier, and is part of the function's type.
See [calling_convention.md](calling_convention.md#interrupt-functions).

```
timer_interrupt #calling_convention(.interrupt) :: fn(frame : ptr[x86_64.InterruptFrame]) {
    /* ... */
}
```

`#calling_convention(.entry)` and `#calling_convention(.syscall_entry)` make a function a kernel entry point, which gets
the interrupted code's registers as an `x86_64.RegisterFrame`, or an `aarch64.RegisterFrame` on AArch64, which has
`.entry` only.
See [calling_convention.md](calling_convention.md#entry-functions).

A function type written on its own takes the same directives after its results, so a pointer to a function in another
convention, like one in a table the firmware hands a UEFI program, says how it's called. A call through it follows
that convention, as a call to a declared function with it does:

```
TextOutput :: struct {
    reset : fn(this : rawptr, extended : bool) -> usize #calling_convention(.c) #no_context,
    output_string : fn(this : rawptr, text : ptr[u16]) -> usize #calling_convention(.c) #no_context,
}
```

### `#never_returns`

`#never_returns` marks a function that never returns to its caller, like `os.exit` or `intrinsics.trap`.
It's part of the function's type. On a declaration it's placed after the identifier, and in a function type after the signature.

```
exit #never_returns :: fn(code : int) {
    /* ... */
}
trap #never_returns : fn() : ---
AssertionHandler :: alias fn(location : SourceCodeLocation, message : string) #never_returns
```

* The function has no results.
* Its body can't `return` or reach its end: every path ends in a call to another `#never_returns` function, or in a
  `loop` with no `break` out of it. Declarations without a body (`---`), like intrinsics and foreign functions, are trusted.
* For the caller, code after the call is unreachable, as after a `return`, so a path ending in one needs no return value.
* The caller's `defer`s don't run, since the call never returns and its scopes are never left.
* A `#never_returns` function can be used where the same function type without it is expected, but not the other way around.
* The compiler gives the function LLVM's `noreturn` attribute, and puts `unreachable` after every call to it,
  including calls through function pointers.

A call to it has no value, but fits wherever a value is expected, since there's never a value to use: `lookup(key) or_else exit(1)` is fine.

### `#no_context`

`#no_context` marks a function that's called without a context, and has no prologue stack check, since it may start
before there's a carrier block. It's part of the function's type, placed like `#never_returns`. Its body sets up a
carrier block and pushes a context before calling anything that needs them, and can call intrinsics and other
`#no_context` functions until then (see [control_flow.md](control_flow.md#functions-without-a-context)). It's for
functions entered from outside Hemera, usually with `#calling_convention(.c)` (see
[calling_convention.md](calling_convention.md#functions-entered-from-outside)).

```
kernel_entry #calling_convention(.c) #no_context :: fn() #never_returns {
    /* ... */
}
```

### `#foreign`, `#library` and `#link_name`

A foreign function, written in C or anything else that uses the platform's convention, is declared without a body and
marked `#foreign`, naming the library it comes from. The library is a constant made by `#library("name")`, declared
once and used by every function from it, in the same package or an imported one:

```
KERNEL32 :: #library("kernel32")

GetCurrentThreadId #foreign(KERNEL32) : fn() -> u32 : ---
ExitProcess #foreign(KERNEL32) : fn(code : u32) #never_returns : ---
multi_byte_to_wide_char #foreign(KERNEL32) #link_name("MultiByteToWideChar") : fn(/* ... */) -> i32 : ---
```

* The function is linked by its own name, or by `#link_name("symbol")` when that's different.
* Its type uses the platform's C convention, without a context, like `#calling_convention(.c) #no_context`, so it can't
  have those directives itself, nor `#export`.
* The program is linked with every library its foreign functions come from: `name.lib` for PE/COFF outputs, and
  `-lname` for ELF and Mach-O. On Linux that also links the C library, dynamically (see
  [compilation.md](compilation.md#linking-c-on-linux)); a macOS program always links libSystem (see
  [compilation.md](compilation.md#macos-programs)).
* A parameter that's a function, or an optional one, is a function C calls with its own convention, so its type has
  to be a `.c` function's, like `fn(name: cstring) -> b32 #calling_convention(.c)`: a Hemera function given there
  would be entered as if it were one.
* Calls go through a shim that runs the function on the thread's own stack, see
  [calling_convention.md](calling_convention.md#calls-to-foreign-code). So do calls through a `.c` function value
  without a context, like one a library hands out by name. Only x86-64, AArch64 and RISC-V are supported.
* Each parameter and the result is a scalar that fits a register: an integer, a floating-point value, a boolean, an
  enum, or a pointer (`cstring`s, function values and optional pointers included, null for None), or a struct, taken
  or given by value as the platform's C convention passes the same C struct (see below).
* A struct passed by value can hold only those scalars, with `f32` and `f64` the only floating-point ones, and structs
  and fixed arrays of them, `#packed` and `#union` ones included; it has at least one scalar. C's convention for the
  target decides where it goes, from its size and what's in it:
  * Windows x64 and x86-64 UEFI (Microsoft's convention): a struct of 1, 2, 4 or 8 bytes is in one integer register,
    whatever's in it. Any other is copied by the caller, which passes a pointer to the copy. A result of another size
    is written where the caller says, a pointer it passes before the parameters.
  * System V x86-64 (Linux, macOS, others): a struct of up to 16 bytes, every member at a multiple of its size, is
    split into 8-byte halves, each in an integer register if anything in it is an integer or a pointer, else in a
    vector register; when there aren't registers left for all of it, it's copied onto the stack, as is any larger
    or misaligned struct. A result is given back the same way in `rax`, `rdx`, `xmm0` and `xmm1`, or, when it would be
    copied, written where the caller says, a pointer it passes before the parameters.
  * AArch64 (AAPCS64, on Linux and Apple's systems): one to four floating-point values of one size, and nothing else,
    are in as many consecutive vector registers; any other struct of up to 16 bytes is in one or two integer
    registers. When there aren't enough left for all of it, it's copied onto the stack, and the rest of that kind of
    register goes unused. A larger struct is copied by the caller, which passes a pointer to the copy; a larger
    result is written where the caller says, in `x8`.
  * RISC-V (LP64D, on Linux): one or two floating-point values, or one and an integer, are each in a register of
    their kind, while there are enough of both; any other struct of up to 16 bytes is in one or two integer registers,
    or on the stack once they're used. A larger struct is copied by the caller, which passes a pointer to the copy; a
    larger result is written where the caller says, a pointer it passes before the parameters. A `#union` isn't taken
    apart: its bytes are in integer registers.
* A Hemera `.c` function, with a context or without, takes and gives structs by value the same way when C calls it, as
  a callback does.
* A call through a `.c` function value passes and gives them the same way, as a call by name does.
* A struct by value is an error for now (E5002) among a `#variadic_after` function's parameters, and when it holds
  anything else, like a `string`, a view or a vector.
* A variadic C function is declared with `#variadic_after`, below.
* One the bounds proof can trust to write no memory the program holds values in is marked `#writes_nothing`, below.

### `#variadic_after`

A C function that takes a variable number of arguments, like `printf`, `openat` or `fcntl`, is declared `#foreign` with
the arguments a call passes, and marked `#variadic_after(n)`, where `n` is how many of its parameters are C's fixed
ones. The ones after them are passed as C passes the arguments of `...`, which on some platforms isn't where a fixed
argument of the same type goes (see [calling_convention.md](calling_convention.md#calls-to-foreign-code)):

```
LIBC :: #library("c")

open_at #foreign(LIBC) #link_name("openat") #variadic_after(3) : fn(
    at : i32,
    path : cstring,
    flags : i32,
    mode : u32
) -> i32 : ---
print_two #foreign(LIBC) #link_name("printf") #variadic_after(1) : fn(format : cstring, a : i32, b : f64) -> i32 : ---
print_text #foreign(LIBC) #link_name("printf") #variadic_after(1) : fn(format : cstring, text : cstring) -> i32 : ---
```

* `n` is an integer literal, from 0, every parameter variadic, as C23's `f(...)`, to how many parameters there are.
  When it's all of them, a call passes no variadic arguments, but is still made as a call to a variadic function.
  It has to be how many fixed parameters C's prototype has: where a platform passes variadic arguments elsewhere, as
  on Apple's AArch64, a fixed parameter declared variadic goes where the function doesn't look for it.
* Each call passes the arguments the declaration lists, typed as any call's. To pass other ones, declare the function
  again, with the same `#link_name`, for each form a program uses.
* C's default argument promotions widen what's passed as a variadic argument, and the function reads it as the wider
  type, so each parameter after the `n`th has to be one they leave as it is: an integer or an enum of 32 or 64 bits,
  an `f64`, or a pointer (`rawptr`, `ptr[T]`, a `cstring`, a `.c` function value, or an optional pointer, null for
  None). An `f32`, a `bool`, an integer of 8 or 16 bits or a struct is an error (E4014): widen it to the type C reads.
* It's only for `#foreign` functions, and such a function can only be called: a function value's type has no place for
  how C passes the variadic arguments, so naming it anywhere but in a call is an error (E4014).

### `#writes_nothing`

`#writes_nothing` after a function's name, a `#foreign` one or one with a body, says it writes no memory the program
holds values in: only memory of its own, like a heap's bookkeeping or the system's, or memory it hands out or takes
back, like an allocation's bytes before the program stores anything in them. The bounds proof then keeps what's known
across a call to it, as it does across a call to a function whose body writes nothing
([types.md](types.md#what-a-call-keeps)); without it, a call to a foreign function may write anything the program's
pointers reach. It also says the function stores no function value through what it's given, so a call through a value of
a type it's given doesn't become one that may be anything.

```
KERNEL32 :: #library("kernel32")

HeapAlloc #foreign(KERNEL32) #writes_nothing : fn(heap : rawptr, flags : u32, size : usize) -> rawptr : ---
```

* It's a promise the compiler can't check: a function marked with it that writes a value the program holds, like
  `ReadFile` into a buffer or one that fills in a struct, can make the proof keep a fact that's no longer true, and an
  index it proved go out of bounds. Mark only functions that write nothing the program reads back as values.
* On a function with a body, it's trusted over what the body is worked out to write. That's for a body whose writes
  the proof can't see as narrowly as they are, like a wrapper of a system call that maps pages: the call is an intrinsic
  given integers, which may write anything, as `read` would into the buffer it's given an address of.
* It's only for functions (E4014).

### `#allow`

`#allow("hemera:W2001", ...)` after a declaration's name hides those warnings in the declaration: from the line its name is
on to its last, whoever reports them. Each is a pattern as `--allow` takes them
([compilation.md](compilation.md#allowing-and-denying-warnings)): a warning's `prefix:code`, `prefix:*` or `*`.

```
// Latin and Cyrillic in one name, on purpose
total_итог #allow("hemera:W2001") :: 1
```

* It's for a package's declarations: one in a function is part of the function's, whose name takes it.
* A warning reported elsewhere, like where the name is used, isn't hidden.
* Its arguments are read as they're written, so they're string literals; anything else, or none, is an error (E4046).

### `#no_inline`

`#no_inline` after a function's name keeps its code out of its callers: each call to it is a call. The optimizer decides
well what to inline most of the time, but not always: a large function inlined into a small hot one can keep that one
from being inlined in turn, or leave its callers short of registers. Put it on a function called on a slow path from a
fast one, once a measurement says it helps.

```
grow_table #no_inline :: fn(table : ptr[mut Table]) {
```

* It changes how fast a program runs and how big it is, never what it does.
* It's only for functions with a body (E4014).

### `#threaded_dispatch`

`#threaded_dispatch` after a function's name is for one that runs an interpreter's loop: each turn fetches an instruction
and goes through a `switch` on it. The code from the loop's start to the `switch` is copied to the end of every case, each
copy jumping straight to the next instruction's case, as C interpreters do with computed goto. That saves the jump back
to the loop's start, and gives each case a branch of its own to predict what follows it by.

```
run #threaded_dispatch :: fn(vm : ptr[mut Vm], code : Instruction[]) {
    loop {
        instruction :: fetch(vm, code)
        switch instruction.operation {
            case .Add: // ...
            case .Jump: // ...
        }
    }
}
```

* It changes how fast a program runs and how big it is, never what it does. How much faster depends on the processor: a
  lot on some, and hardly at all on others, so measure it.
* It's for a `switch` of at least 8 cases over an integer or an enum, and a short start to each turn, up to about 50 of
  the processor's instructions. A branch off that start for something rare, like calling a hook, is fine, and isn't
  copied. A loop that isn't like that is generated as it would be without the directive.
* The function isn't inlined, as with `#no_inline`.
* It's only for functions with a body (E4014), and does nothing with `-O0`.

### `#test`

`#test` after a function's name marks it as a test, which a runner finds through reflection (`FunctionInfo.is_test`)
and runs: `parses #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome`. See [testing.md](testing.md).

### `#tags`

`#tags(...)` after `#test` names the test's tags, constants of type `testing.Tag`, which decide whether a run includes
it: `downloads #test #tags(testing.SLOW) :: fn(...)`. Reflection gives each as the code that names it
(`FunctionInfo.test_tags`). See [testing.md](testing.md#tags).

### `#constant_time`

A function whose parameters or results are secrets is marked `#constant_time`, like
`keys_equal #constant_time :: fn(a: ptr[Key], b: ptr[Key]) -> bool`, so it shows in its signature. One that works with
no secret is warned about. A generic's instances needn't be marked. See [memory.md](memory.md#secrets).

### `#target_features`

A function whose code uses CPU features beyond the target's, like AES instructions on an x86-64 CPU that may not have
them, names them, and is only called once the CPU is known to have them:

```
encrypt_block #target_features("aes") :: fn(keys: ptr[v128[11]], block: v128) -> v128 {
    state := block ~ keys[0]
    for round in 1..<10 {
        state = x86_64.aes_encrypt_round(state, keys[round])
    }
    return x86_64.aes_encrypt_last(state, keys[10])
}

if (x86_64.cpuid(1).ecx & (1 << 25)) != 0 {
    cipher = encrypt_block(&keys, block)
}
```

* The names are LLVM's for the architecture, separated by commas, like `"aes,pclmul"`. Each is added to the target's
  own features, which the function keeps, along with the carrier register being kept for the program
  (see [calling_convention.md](calling_convention.md#carrier-register)).
* Only a function with a body has them, since it's its code that uses them.
* Calling it on a CPU without them is an illegal instruction, so check first, like with `cpuid`.

## Function Parameters

### `#caller_location`

`#caller_location` is a function parameter's default value: the location of the code calling the function, as a
`runtime.SourceCodeLocation`, with the file, function, line and column. Since it's the caller's, it's only a
parameter's default; anywhere else is an error (E4014). For the location where code is written, there's
`#source_location` ([Values](#values)).

```
check :: fn(ok : bool, message : string, location := #caller_location) {
    if !ok {
        compiler.report_error(location, message) // Points at the call to check
    }
}
```

### `#crosses_threads`

`#crosses_threads` marks a parameter whose value goes to another thread, like a new thread's data or what a channel
sends, so it can't be given anything `#thread_bound`. It's placed after the parameter's name, with `#escaping`, which
such a parameter usually is too. See [multitasking.md](multitasking.md#values-that-stay-on-their-thread).

```
channel_send :: fn[T, capacity : usize](
    channel : ptr[mut Channel[T, capacity]],
    value #escaping #crosses_threads : T
) -> T?
```

### `#escaping`

`#escaping` marks a parameter that the function may keep after it returns, for example by storing it on the heap.
Callers can't pass anything that points into their stack to it.
Parameters that carry pointers and aren't marked can't be kept. See [memory.md](memory.md#escaping-parameters).

It is placed after the parameter's name, and is part of the function's type.

```
register :: fn(registry : ptr[mut Registry], name #escaping : string) {
    /* ... */
}
Callback :: alias fn(data #escaping : any)
```

## Structs

`#align(n)` is used to align to `n` bytes, for example `struct #align(8) {...}` aligns the struct to at least 8 bytes.
It only raises the alignment; with `#packed`, it sets it exactly (see [types.md](types.md#memory-layout)).
`#packed` is used to remove padding between fields in a struct
`#union` turns the struct into a c-style union, where every field is located at the same offset and share memory
`#scoped` is used for structs meant to hold pointers into the stack and be passed around by pointer, like parsers and iterators over a stack buffer.
Values of these structs can never be stored on the heap. See [memory.md](memory.md#scoped-structs).
`#unrestricted` is used for structs that never point into the stack, like allocators: their values can be stored anywhere,
and passing one to a function doesn't tie what it returns to the stack. See [memory.md](memory.md#unrestricted-structs).
It also goes after the type of a distinct alias of a pointer, like `Device :: distinct alias rawptr #unrestricted`, for
handles a library gives out, which never point into the program's stack. See
[memory.md](memory.md#unrestricted-handles).
`#owned(release)` is used for structs whose values are resources, like files: each has one owner, which releases it
with `release` or moves it on, and the compiler checks every path does. `#owned(release, condition)` decides for each
instance of a generic. It goes on a union too. See [memory.md](memory.md#owned-types).
`#thread_bound` is used for structs whose values can't leave the thread they were made on, like a reference count kept
without atomics; `#thread_bound(condition)` decides for each instance. They can't be given to a `#crosses_threads`
parameter. See [multitasking.md](multitasking.md#values-that-stay-on-their-thread).
`#secret` is used for structs whose values are secrets, like keys, which can't decide timing; it also goes after a
distinct alias's type, like `Word :: distinct alias u32 #secret`. See [memory.md](memory.md#secrets).

### `#release`

`#release` after a parameter's or a local's name releases it, with its type's release function, where its scope ends,
as a `defer` written there would. It can't be moved. See [memory.md](memory.md#owners).

```
consume :: fn(file #release : File) -> int {
    /* ... */
}
buffer #release :: make_buffer(4096)
```

## Values

`#file_path` is the path to the file in which this directive appears.

`#source_location` is the location where it's written, as a `runtime.SourceCodeLocation`, with the file, function,
line and column, like `#caller_location` gives the caller's: for something to report about the code it's in, like
`compiler.report_error(#source_location, "...")` in a `#run`.

`#line` is the line it's on, a `u32` counted from 1, as `SourceCodeLocation.line` is.

`#package_name` is the name of the package it's in, from the package statement, as a `string`: the usual prefix for
the codes of what the package's compile-time code reports ([Diagnostics](compilation.md#diagnostics)).
`#file_data("path")` is the contents of a file, read when the program is compiled, as a `u8[N]` with `N` the file's
size. The path is relative to the folder of the file the directive is in. Data a program needs but shouldn't keep in
source, like a font, an image or a table, goes in the program this way, without a step that turns it into a constant
first.

```
FONT :: #file_data("fonts/console.psf")

load_font :: fn() -> Font {
    return parse_font(FONT) // FONT is a u8[N], so it passes as a u8[]
}
```

It's a compile error if the file can't be read, or if the path isn't a string literal. Like any constant, the bytes are
part of the program's read-only data, and a constant can hold a view of them too, like a table of files whose `data`
is a `u8[]`.

