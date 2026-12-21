# Multitasking

There are two main types of multitasking in Hemera.
Regular (preemptive) operating system threads, and cooperatively scheduled fibers.

Code does not need to know which one it is running on. Every function is compiled once, and behaves the same on a
thread, on a fiber, or at compile time. There is no `async`/`await` and no other marking of functions that might
suspend: any function may call `fiber_yield()`, and whether that actually switches to other work is decided by
the runtime.

# Threads

When new threads are created, they are passed a function to start running,
and optionally some data that this function expects. The function will
then start running in a new thread.

The new thread starts with a copy of the creating thread's context (see [Contexts](#contexts)).

```
thread :: runtime.thread_create(work) // with an optional ThreadStack; doesn't start it yet
thread.index = 1 // what current_thread_index() gives on it
runtime.thread_start(thread)
runtime.thread_join(thread) // waits for it, then frees it
```

Each thread has its own carrier block, part of its `Thread`. Its entry, a `#calling_convention(.c) #no_context`
function the system starts the thread at, loads the carrier register with it first, sets `stack_limit` and
`native_stack_limit` 64 KiB above the bottom of the stack the system gave the thread, and calls the function with the
copied context. It ends the thread with the system's exit call rather than returning, since it doesn't keep the carrier
register for whatever called it. Once it reaches its stack's limit, `morestack` takes it onto segments.

Threads start on Windows x64 (`base/runtime/windows.hsc`), on Linux x86-64, AArch64 and RISC-V
(`base/runtime/linux.hsc`) and on macOS x86-64 and AArch64 (`base/runtime/mac.hsc`), where a hosted program's `main`
also starts with an allocator in `runtime.HOSTED_CONTEXT`: the process heap on Windows, and on Linux and macOS the
runtime's own `PageHeap` (`base/runtime/process.hsc`), which keeps a free list for each size class (16 to
128 bytes in steps of 16, then four to each doubling, to 32 KiB), carves blocks with no header from chunks of
mapped pages (64 KiB, doubling to 1 MiB, or four blocks of the biggest classes), gives bigger blocks pages of
their own, and has a lock for each class. Since a block has no header, freeing or resizing it with a size or
alignment other than the one it was allocated with corrupts that heap. The runtime keeps its state for the whole process, like that heap's, in one global the program has for it
(`intrinsics.process_state`).

* On Windows, the system makes each thread's stack, and the carrier block also goes in the thread's thread-local
  storage, where callbacks from foreign code find it.
* On Linux, without a C library, everything is a system call (`intrinsics.x86_64.syscall`): a thread's stack is
  mapped pages (1 MiB), the thread starts with `clone` (`intrinsics.x86_64.clone_thread`, which starts it on that
  stack at its entry), `thread_join` waits on the thread's ID, which the kernel clears when it exits
  (`CLONE_CHILD_CLEARTID`), and `wait_on_value` is a private `futex` wait. A program that links C starts threads
  with `pthread_create` instead, on the same mapped stacks, so C works on them (see
  [compilation.md](compilation.md#linking-c-on-linux)).
* On macOS, every program goes through libSystem: a thread's stack is mapped pages (1 MiB), the thread starts with
  `pthread_create` on it, `thread_join` is `pthread_join`, and `wait_on_value` is `os_sync_wait_on_address`. The
  carrier block also goes in a thread-local variable, which libSystem sets up for every thread, where callbacks from
  foreign code find it.
* On a system where a thread starts with only the stack pointer and argument it's given, the runtime maps the
  thread's stack itself (256 KiB, or the `Fixed` size asked for), its entry loads the carrier register before anything
  else, and `thread_join` waits for the system to say the thread ended, then unmaps the stack. Where the system has no
  wait on an address, `wait_on_value` spins, as without an operating system.

## Values That Stay on Their Thread

Some values can't safely be used from two threads, like a `LocalPtr`, whose counts change without atomics. A struct
marked `#thread_bound` says so, and the places that hand a value to another thread, marked `#crosses_threads` on the
parameter, won't take one (E4036):

```
_ = runtime.thread_create(worker, memory.share(&shared)) // a SharedPtr counts atomically: fine
_ = runtime.thread_create(worker, memory.share(&local)) // error: LocalPtr[int] is #thread_bound
```

* **A type is thread-bound** when it's marked, or when anything it can reach is: its fields, array elements and union
  payloads, and what its pointers and views point to. `#thread_bound(condition)` decides per instance of a generic, as
  `SharedPtr[T, atomic]` is `#thread_bound(!atomic)`.
* **The crossing points** in base and std are `thread_create`'s and `fiber_create`'s `data` (a pool's fibers move
  between its threads), `spawn`'s, and `channel_send`'s `value`. A function that hands work to another thread marks its
  parameter the same way. An `any` given to one is checked by the value's own type, which is known where it's given.
* **Moving owners across.** An `#owned` value given to a thread's data moves to it (see
  [memory.md](memory.md#owned-types)); `channel_send` gives the value back when the channel is closed, so it's still the
  sender's to release.
* **What isn't checked:** values reached through an `any` or a `rawptr`, and context extensions, which a new thread
  copies, since their types aren't known where the thread is made. And nothing here proves there are no data races: two
  threads changing what one `ptr[mut T]` points to still needs locks, atomics or channels (see
  [memory.md](memory.md#data-races)).

# Fibers

Fibers are cooperatively scheduled, with runtimes that share
tasks among one or more threads. The fiber runtimes can be user-defined,
though there is an implementation in the standard library, `std/fiber`'s pools (see [Fiber Pools](#fiber-pools)).

A fiber is a function, some data, its own small stack, and its own root context. A scheduler runs fibers on one or
more OS threads, called *carriers*. A suspended fiber may be resumed on a different carrier than the one it was
suspended on.

The design goals are:

* Cheap yields and resumes, on the order of a function call or two.
* Many idle fibers: the target is a million suspended fibers in at most 1.5 GB of runtime overhead
  (about 1.5 KiB each), not counting what the program itself allocates per task.
* No function coloring, and a single compiled copy of every function.
* Working on systems that enforce hardware control-flow integrity: x86 CET shadow stacks,
  AArch64 Guarded Control Stacks (GCS), pointer authentication (PAC), and indirect branch tracking (IBT/BTI).

## Yielding

`fiber_yield()` means "now would be a good time to do other work". It is a hint, and the runtime is free to ignore
it and return immediately. It declines when:

* The carrier has no fiber scheduler (plain threads), or the code is running at compile time.
* There are foreign (C) frames on the current stack, see [Foreign Code](#foreign-code).
* The code is inside a no-yield region, see [Carriers](#carriers).
* The scheduler has nothing else worth running.

From the calling function's point of view, the only observable differences between a yield that switched and
one that didn't are that time passed, and that the code may be running on a different OS thread afterwards.

## Waiting

Waiting for something (I/O, a timer, a lock) can't rely on `fiber_yield()` alone, because a declined yield returns
immediately. Waiting goes through `runtime.park` instead (`base/runtime/park.hsc`): if the fiber can be suspended, it
is suspended until it's woken. If it can't (for the same reasons a yield would decline, or on a plain thread), `park`
blocks the thread instead.

Functions that wait look the same either way: `read(socket)` suspends the fiber when it can, and blocks the thread
when it can't.

Every fiber and every thread has one `Waiter`, in its `Fiber` or its carrier block, since it waits for one thing at a
time. Waiting on something puts the waiter on that thing's list, then parks; whoever finishes the thing takes it off
and wakes it:

```
waiter :: runtime.current_waiter()
runtime.prepare_wait(waiter) // WAITING
// put waiter on the thing's list, under its lock
runtime.park(waiter) // returns once woken
// elsewhere, any thread: take it off the list, then
runtime.wake(waiter)
```

* A fiber parks through its scheduler's `park_function`, in the carrier block like `yield_function`: it switches back
  to the scheduler, which only then marks the waiter `PARKED`, with a compare and exchange from `WAITING`.
* `wake` exchanges the state for `WOKEN`. If it was `PARKED`, the fiber is suspended and nothing else will queue it,
  so `wake` does, through the fiber's `wake_function`, which its scheduler set: a `std/fiber` fiber goes back into its
  own pool, whichever thread wakes it. If it was still `WAITING`, the fiber is still switching away: the scheduler's
  compare and exchange fails, and it queues the fiber itself. Either way exactly one of them does.
* A thread waits on the state with `wait_on_value`, and `wake` wakes it.

`std/concurrency` builds on this, so that a fiber waiting parks and a thread blocks:

* `Mutex`: waiters are served in order, and unlocking hands the lock straight to the first of them.
* `Condition`: `condition_wait(&condition, &mutex)` joins the condition's list, then unlocks the mutex and parks,
  and locks it again once woken by `condition_signal` or `condition_broadcast`. Joining before unlocking means a
  signal from whoever takes the mutex next isn't missed. Waits can end without a signal of their own, so they go in a
  loop that checks what they wait for.
* `Channel[T, capacity]`: a queue of values between fibers and threads, made from a mutex and two conditions.
  `channel_send` waits for room and `channel_receive` for a value; `channel_close` makes sends fail, and receives
  fail once what's left is taken.

## Fiber Pools

A program chooses, thread by thread, whether a thread runs fibers, and whose. `std/fiber`'s runtime is a **pool**:
a queue of fibers that any number of threads share, each running it as a carrier with `run_carrier(pool)`. One
program can have threads that run no pool, and several pools, each with its own threads. A game might start a thread
per core, all sharing one pool, and leave its main thread without one. A thread that runs no pool can still spawn
fibers into one, and `fiber_yield` on it just returns.

```
pool :: fiber.create_fiber_pool()
fiber.spawn(pool, work, data) // from any thread
fiber.close_pool(pool) // nothing more from outside; fibers can still spawn
// On each of the pool's threads: runs fibers until the pool is closed and they've all finished
fiber.run_carrier(pool)
```

Fibers move between the pool's carriers, never between pools:

* Each carrier has a queue of its own, a ring that it adds to at one end and takes from at the other. The pool has a
  shared queue too, behind a lock.
* A carrier runs fibers from its own queue first. With none left, it takes from the shared queue: one to run, and its
  share of the rest (the queue divided among the carriers) into its own queue. With nothing there either, it takes
  half of another carrier's queue, which other carriers do with a compare and exchange on the queue's head. Every so
  many turns it looks at the shared queue first, so fibers there aren't left waiting.
* A fiber spawned on one of the pool's fibers goes to that carrier's queue. Others go to the shared queue. When a
  carrier's queue is full, half of it moves to the shared queue.
* A fiber that yields goes to the back of the shared queue, so whichever carrier is free next resumes it. It's queued
  only once it has switched away, so no other carrier can resume it while it's still running.
* A carrier with nothing to run looks a few more times, then sleeps until the pool's work epoch changes
  (`runtime.wait_on_value`: `WaitOnAddress` on Windows, a `futex` on Linux, `os_sync_wait_on_address` on macOS). Adding work changes the epoch and wakes one sleeping
  carrier; closing the pool, or its last fiber finishing, wakes them all. A carrier reads the epoch before it looks for
  work, so work added in between makes its wait return at once. Without an operating system to sleep on, the wait is
  a spin, which suits a kernel that gives a pool its own CPUs.

Fibers are made and freed with the pool's allocator, which its carriers use at the same time, so it has to be safe
for that.

## Stacks

Each fiber has its own stack, made of one or more segments. A fiber's stack never moves, so frames keep the same
address for their whole lifetime, across yields and across carriers.

* The first segment is part of the fiber's own allocation, see [Memory Budget](#memory-budget).
* Every function checks for stack overflow in its prologue, comparing the stack pointer against the current carrier's
  `stack_limit`. When a function needs more room than is left, it calls `morestack`, which runs the function
  on a new segment and switches back when it returns.
  Small leaf functions skip the check. The details are in [calling_convention.md](calling_convention.md).
* Segments come from a per-carrier cache, not directly from the OS, so there are no guard pages or memory mappings
  per fiber. The last segment a fiber left is kept as the carrier's spare, so a function call that keeps crossing
  a segment boundary in a loop doesn't allocate and free a segment each time.
* A suspended fiber only holds the segments its live frames are in.

Plain threads run their Hemera code on segmented stacks too, the same way fibers do: a thread starts on the stack the
system gave it, with its `stack_limit` 64 KiB above that stack's end, and once it reaches that, `morestack` takes it
onto segments, as many as it needs. Deep recursion works the same on a thread as on a fiber, and nothing has to guess
a thread's stack size up front. (`ThreadStack`'s choice of a small first segment for every thread isn't done yet.)

Each thread also has a **native stack**: one contiguous stack, used only where Hemera code isn't running.
That's foreign calls (see [Foreign Code](#foreign-code)), signal handlers (see [Signals](#signals)), and the
scheduler's own work on threads that run fibers.

* On systems that create every thread with a stack of their own (Linux, Windows, macOS), that stack is the native stack.
* On systems where a thread starts with only the stack pointer it's given, the native stack is allocated on the
  thread's first foreign call, with the size given when the thread was created. Threads that never call foreign code
  never allocate one.

A thread can ask for one fixed stack instead (`ThreadStack.Fixed` in `base/runtime/thread.hsc`), for code that must
not allocate once it has started. Running out of a fixed stack is a deterministic error rather than a fault on a guard
page. Freestanding programs, like kernels, always run on fixed stacks, since they have no allocator for `morestack`
(see [compilation.md](compilation.md#freestanding-programs)).

Since frames never move, pointers to stack variables stay valid across yields, even when a fiber moves to
another OS thread. The compiler checks that they can't outlive the frame they point into,
see [memory.md](memory.md#pointers-to-the-stack).

## Suspending and Resuming

Suspending a fiber saves its callee-saved registers on its own stack, records where its innermost frame continues,
and switches back to the scheduler. Nothing is copied.

Resuming does not jump straight back into the suspended frames. Instead, a small runtime loop re-enters the
innermost frame with a real `call`, and when that frame returns to the loop, it re-enters the next frame out the
same way, and so on. Frames that the fiber resumes and then returns from normally never come back to the loop.

Re-entering with a real `call` means every `ret` goes to an address that a matching `call` pushed, which is what
shadow stacks check, and return addresses never need to be rewritten. This works with only the carrier thread's own
shadow stack, so fibers don't need a shadow stack each.

The cost is that a suspended fiber's return addresses wait in ordinary memory, on its own stack, and are trusted when
it resumes: code that can overwrite them there decides where the fiber goes. The landing pads bound that, since the
loop re-enters each frame with an indirect branch, which can only land just after a call (`endbr64`, `bti j`,
`lpad`), and on AArch64 each return address is also signed (see
[compilation.md](compilation.md#control-flow-integrity)). A mode with a shadow stack for each fiber would close the gap,
at the cost of that stack's memory per fiber; it isn't planned until something needs it.

Yielding costs O(1). Resuming costs O(1), plus one pass through the loop for each suspended frame that returns.
The protocol is described in [calling_convention.md](calling_convention.md#suspending-and-resuming-a-fiber).

## Foreign Code

Foreign functions (C, and anything else using the platform's convention) can't run on small segments,
and can't be suspended, since their frames may hold anything.

* A call to a foreign function switches to the thread's native stack first (allocating it on systems that don't
  provide one, see [Stacks](#stacks)), and increments the carrier's `foreign_depth`. Both are undone when the call
  returns.
* If foreign code calls back into Hemera, the callback runs on the carrier's stack, and any yield inside it declines
  because `foreign_depth > 0`. Waiting inside a callback blocks the carrier.
* If foreign code blocks, the carrier is blocked too. Schedulers may add carriers to make up for that.

## Signals

The runtime installs its signal handlers to run on an alternate signal stack for each carrier, since a signal
delivered on a small segment, a fiber's or a thread's, could overflow it. Signal handlers installed by foreign
libraries without an alternate stack can overflow a segment, the same as in Go.

# Contexts

The context follows the logical call chain, not the OS thread: it is what the caller set up, and it can only be
changed for a scope, with `push_context` (see [control_flow.md](control_flow.md#push-context)).
Functions can't modify the context they were given.

* Threads and fibers each get a root context, copied by value from the context of whoever created them.
  A fiber's root context lives in the fiber's own allocation.
* A pushed context lives in the frame that pushed it. Frames never move, so it stays valid
  while its block runs, whichever carrier that happens on.
* What a context *points to* (the allocator's data, the logger, the random number generator) is shared by every
  thread and fiber that inherited it, and fibers can run on several carriers at once. Anything reachable from a
  context given to a new thread or fiber must be thread-safe, or owned by that thread or fiber.
  A non-thread-safe temporary allocator is the usual mistake.
* The context doesn't contain anything about where the code is running (which OS thread, which scheduler).
  That changes underneath a fiber when it moves between carriers, so it lives in the carrier block instead.

## Context Extensions

Programs and libraries can't add fields to `Context`. A program with one owner, like a kernel, uses `user_data`.
For state from several libraries at once, the context has a chain of typed extensions, each a
`ContextExtension` node with a key (a `type`), a data pointer and the next node:

```
node := runtime.extension_node(&connection_state) // in front of the current chain
push_context with_connection (extensions = &node) {
    handle_request() // runtime.get_extension(ConnectionState) finds connection_state, here and in callees
}
```

* Pushing an extension doesn't allocate. The node can live in the pushing frame, and is gone with the block,
  like the rest of the pushed context. Inner pushes shadow outer extensions of the same type.
* Threads and fibers created inside the block get their own copy of the chain, in memory they own and free with
  themselves (`runtime.copy_extensions`), so they never depend on the frame that pushed a node.
  Copying costs one allocation per new thread or fiber, sized by the chain, which is usually a few nodes.
* `get_extension` walks the chain, so it costs one step per node. A hot path can look an extension up once and
  pass the pointer down.
* Adding extension types never changes `Context`'s layout, so it doesn't break separately compiled code.
* `std/locale` keeps the `Locale` human-facing text is written in this way: set for a scope, and otherwise the
  process's own (`runtime.locale_name`), so nothing that isn't meant for a person changes with it.

## Assertion Handlers

`context.assertion_handler` is inherited like the rest of the context, so every thread and fiber created from
the same context shares one handler:

* Handlers must be thread-safe, since several threads or fibers can fail at once.
* `assert` calls the handler inside a no-yield region, so the failing fiber isn't suspended while its handler runs,
  and no other fiber runs on that carrier in the meantime. A handler that waits (writing a log over the network,
  say) blocks its carrier, which is acceptable for a program that is about to stop.
* An assertion that fails inside a handler traps immediately, instead of calling the handler again.
* Handlers end the whole program, not just the failing fiber. Ending only the fiber would skip its `defer`
  statements and could leave locks held for other fibers.

# Carriers

Every OS thread that runs Hemera code has a carrier block: a small, runtime-owned structure describing the current
execution environment. It holds:

* `stack_limit`, read by every function prologue
* the current stack segment, and a spare
* `foreign_depth` and `no_yield_depth`
* the current fiber, the scheduler's yield function and data, if a scheduler is running on this thread
* bookkeeping for switching between the scheduler and fibers
* the carrier's index

Hemera code keeps a pointer to the carrier block in a register that is never used for anything else
(`r14` on x86-64, `x28` on AArch64, `s11` on RISC-V). Both platform conventions preserve those registers, so foreign code leaves it
alone. It is loaded from the OS's thread-local storage only at the boundaries: when a thread starts, and when foreign
code calls back into Hemera. Fiber switches never save or restore it, so a resumed fiber always sees the carrier
it is actually running on.

This isn't a mutable global variable in the language's sense. User code can't name it, and the language's
semantics don't depend on it. It is per-thread execution state, in the same category as the stack pointer or the
stack itself. Per-call-chain state, like an allocator, belongs in the context.

`base` and `std` code can get at the carrier block with `intrinsics.carrier()`. Since any call might yield and
move the fiber to another carrier, a carrier pointer is only valid until the next call that could yield. Code that
needs per-carrier state (allocator caches, run queues) does it inside a no-yield region:

```
runtime.no_yield_enter()
defer runtime.no_yield_exit()
// fiber_yield() declines in here, so this is still the same carrier
```

`runtime.current_thread_index()` gives the index of the carrier running the caller. It can be different after any
call that might yield.

# Memory Budget

The target is 1.5 GB of runtime overhead for a million idle fibers, or 1536 bytes each. Each fiber is a single
allocation of `FIBER_BLOCK_SIZE` bytes, which is calculated from its parts:

| Part                                                         | Constant                   | Approximate size |
|--------------------------------------------------------------|----------------------------|------------------|
| Fiber struct: state, resume state, links, waiter, root context | `size_of(Fiber)`         | 160 bytes        |
| Stack guard                                                  | `STACK_GUARD`              | 256 bytes        |
| Usable stack in the first segment                            | `FIBER_INITIAL_STACK_SIZE` | 1024 bytes, 1536 on RISC-V |
| Total                                                        | `FIBER_BLOCK_SIZE`         | 1440 bytes       |

That leaves 96 bytes of each fiber's share of the budget for the allocator's own overhead. On RISC-V, whose frames save
more registers (twelve callee-saved ones and `ra`), the first segment is 1536 bytes, so a fiber that can't grow, as in
a kernel whose stack checks trap, has room for as many frames; its block is 1952 bytes, over the target. Most of `Fiber` is its root
context (72 bytes); a suspended fiber's registers and resume state are on its own stack, and the resume loop's state
while it runs is in the carrier block, so the `Fiber` keeps only where they are.

While suspended, the fiber's callee-saved registers and resume state are on its stack: 64 bytes for x86-64, or 80
with SSE (Windows too, where Hemera's functions use System V's registers, see
[calling_convention.md](calling_convention.md#windows-x64)), 112 for AArch64, or 176 with floating point, and 112 for
RISC-V, or 224 with floating point.

A fiber that suspends with its frames inside the first segment costs exactly the block. One that suspends deeper
holds another segment (`STACK_SEGMENT_SIZE`, 1 KiB by default) for each segment its frames reach into.
So the budget holds as long as typical waits happen with about a kilobyte of frames on the stack, which is
something to measure on real servers. The sizes are constants in `base/runtime/fiber.hsc`.

Not included are the scheduler's queues, and whatever the program allocates per task.

# Compile Time

At compile time the compiler may run fibers however it likes (fake threads, running them to completion one at a
time), and `fiber_yield()` may do nothing. Functions see the same interface either way.
