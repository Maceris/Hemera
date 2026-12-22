# Lua

A port of [Lua](https://www.lua.org) 5.5 to Hemera, imported as `vendor:lua`: the virtual machine, compiler, collector,
C API and standard libraries, translated from upstream's C file by file, with no C anywhere. It follows upstream's code
as closely as Hemera allows, so later releases can be brought over hunk by hunk, and so upstream's test suite tests it.
This file says which release it matches, how to bring later ones over, and the rules for writing the port.

Status: complete. Every upstream file is ported (`ltests.c` included), with the standalone interpreter, the os and io
libraries, and `lua_host`, a Hemera-styled layer for hosts. Upstream's whole suite passes in both its modes, as do the
port's unit tests in the default build, the test build and a Debug (`-d`) build.

## Where the Port Is

| Upstream | Version | Recorded in |
| --- | --- | --- |
| `lua-5.5.1.tar.gz` from lua.org, sha256 `1c4b4068d67061f2a2231ad2b5422e77acea1487ea9890f6320af614f4373dce` | 5.5.1 | `LUA_RELEASE` in `package_info.hsc` |
| `lua-5.5.1-tests.tar.gz` from lua.org, sha256 `da07b543872dc0bb2ff12aabd0c248578d78df3eb6b67efdc537a46d455c7f31` | 5.5.1 | `test_suite/` |

Update these together whenever a release is brought over, so the next one knows where to start.

On top of 5.5.1 the port has upstream's fixes for the 12 bugs lua.org lists against it, from upstream's repository up
to commit 564aab7622 (16 Dec 2026), each marked `// Upstream: 5.5.1 bug N (commit SHA)`; their tests are in
`upstream_bugs_tests.hsc` (bug 12's in `os_lib/liolib_tests.hsc`), and where they change what 5.5.1's suite expects,
`test_suite/patches` holds upstream's own changes to it. It also has four later fixes of upstream's that lua.org
doesn't list, each marked `// Upstream: from upstream SHA (after 5.5.1)`: 8ce98dd536 (closing a value whose metatable
lost its `__close`), 8bbc486334 (no collection while the debug library inspects another thread), 3fb640072f
(`debug.sethook`'s hook table made whole before it's stored) and bd1578bdc5 (a lines iterator's close error, and
`T.closeerror`); their tests are at the end of `upstream_bugs_tests.hsc` (bd1578bdc5's with a file in
`os_lib/liolib_tests.hsc`). A later release has these fixes already: where its hunks meet a marked line, take the
release's form.

## Layout

| Folder or file | Package | What it holds, from upstream |
| --- | --- | --- |
| `l*.hsc` | `lua` | One file for each of upstream's `.c` files, named as it is (`lvm.hsc` from `lvm.c`), with the types and macros of the matching header (`lobject.h` into `lobject.hsc`) |
| `types.hsc` | `lua` | The core types every file uses: `lobject.h`'s `TValue`, `GCObject`, `TString`, `Table`, `Proto`, the closures and `UpVal`, `lstate.h`'s `lua_State`, `global_State` and `CallInfo`, and `llimits.h`'s |
| `luaconf.hsc` | `lua` | `luaconf.h`'s choices (below) |
| `port.hsc` | `lua` | The port's own helpers: `not_ported`, `LUAI_ASSERT`, `LUA_TESTS` |
| `lverify.hsc` | `lua` | None: the port's verifier of binary chunks (Binary Chunks, below) |
| `*_tests.hsc` | `lua` | None: the port's unit tests, by the file they test |
| `testdata` | | What the unit tests compare against, read with `#file_data`: `luac/`, chunks with C `luac -l -l`'s listings of them and an error corpus with `luac -p`'s messages (`luac_listing_tests.hsc`, written by `tools/luac_listings.py`), and C `luac`'s dumps of them, `NAME.luac` and `NAME.s.luac` with `-s` (`lundump_tests.hsc`, made by hand: `luac -o NAME.luac NAME.lua`); `vm/` and `ldo/`, scripts with C `lua`'s output (`lvm_tests.hsc`, `ldo_lua_tests.hsc`); `hexfloat_glibc.tsv`, glibc's `%a` (`lstrlib_tests.hsc`) |
| `ltests.hsc`, `ltests_testc.hsc` | `lua` | `ltests.c` and `ltests.h`: the test build's lock checks, debug allocator, heap checker and T library (below) |
| `package_info.hsc` | `lua` | The release followed |
| `os_lib` | `lua_os`, imported from `vendor:lua/os_lib` | `loslib.c` and `liolib.c` whole, the file loaders of `lauxlib.c` and `lbaselib.c`'s `loadfile` and `dofile`, at the Os tier; `cfile.hsc` is C's `FILE` and `system.hsc` what the C library gives them (files, pipes, clocks, time zones) |
| `host` | `lua_host`, imported from `vendor:lua/host` | The port's own Hemera-styled layer over the C API: owned VM and reference handles, scripts that wait, budgets, reflection conversion |
| `tools/lua` | | `lua.c`, the standalone interpreter, which runs the test suite |
| `test_suite` | | Upstream's suite, its `.lua` files unchanged under its license, `ltests.c` ported, and the driver that runs it |
| `tools` | | `skeleton.py`, which wrote the skeleton (Tools, below), and `luac_listings.py`, which writes `testdata/luac`'s listings and error messages from a C `luac` |
| `tools/bench` | | Benchmarks against C Lua, and the retained-UI workload through `lua_host` (Benchmarks, below) |
| `tools/fuzz` | | The differential fuzzer against C Lua (Fuzzing, below) |
| `LICENSE.txt` | | Upstream's MIT license, which the port is under too |

## Bringing Later Releases Over

1. Download the release and its tests from lua.org and check their sums against lua.org's.
2. Diff the new release's `src/` against the one recorded above, file by file.
3. Apply each hunk to the file of the same name here, keeping the port's rules; where a hunk touches a line marked
   `// Upstream`, check whether the note still holds.
4. Replace `test_suite/testes` with the new suite and check the port's patches (`test_suite/patches`) still apply to
   it: the driver applies them to a copy of the suite at every run and fails if one doesn't, so a patch that a release
   made needless (its upstream fixes now in the suite) goes, and one whose context moved is made again. Then run it.
5. Rebuild the C reference (plan.md 5.3) at the new release and remake what the unit tests compare against it
   (`testdata`, Layout above): `python -I tools/luac_listings.py <luac> testdata/luac` for the listings and error
   messages, each `NAME.luac` and `NAME.s.luac` with `luac -o` (and `-s`), and `vm/`'s and `ldo/`'s `.ref` files from
   C `lua`'s output, normalized as their tests' comments say. Diff each against the old: a change is either the
   release's (take it) or a port bug. `hexfloat_glibc.tsv` is glibc's `%a`, not Lua's: check it only when the release
   changes `lua_number2strx` or `lstrlib.c`'s `%a`.
6. Run the differential fuzzer (Fuzzing, below) with the new release's own C build as `--c`: the release has the
   fixes the fixed reference (`fixed.patch`) adds to 5.5.1. `allow.py`'s entries for 5.5.1's bugs go with it, and a
   fixed reference is made again only when bugs are listed against the new release.
7. Update the table above and `LUA_RELEASE`.

## Names

Upstream's C names are kept everywhere in `vendor:lua`, unlike vendor:imgui's snake case: `luaV_execute`, `luaH_get`,
`lua_State`, `TValue`, `setobj2s`, `LUA_TNIL`, `OP_MOVE`. The port is read side by side with upstream, and a search
for a name finds both. `lua_host` is the port's own and uses Hemera's names.

| Upstream | Port |
| --- | --- |
| A function | A function of the same name |
| A macro that's a value | A constant of the same name |
| A macro that takes arguments | A function of the same name; one that takes an lvalue (`setobj`, `setnilvalue`) takes a pointer |
| A `typedef` of a number (`lua_Integer`, `lu_byte`, `Instruction`) | An `alias` of Hemera's type, same name |
| An `enum` (`OpCode`, `RESERVED`, `TMS`) | An enum of the same name, `#backed_by` the smallest unsigned type that holds it, its members upstream's names |
| A name that's one of Hemera's keywords | With `_` after it, as vendor:imgui does |

## Types

| Upstream | Port | Notes |
| --- | --- | --- |
| `lua_Integer`, `lua_Unsigned`, `lua_Number` | `i64`, `u64`, `f64` | `luaconf.h`'s defaults |
| `int`, `unsigned int`, `lu_byte`, `ls_byte`, `size_t` | `i32`, `u32`, `u8`, `i8`, `usize` | |
| `Value` (a C `union`) | `struct #union`, upstream's members | `TValue` is `Value` plus a `u8` tag, 16 bytes, upstream's tag bits kept |
| `StkId` | `alias u32`, an index into `L.stack`, a view of the stack's slots | Upstream's `L->stack.p` is index 0, so `savestack`/`restorestack` are identities and `StkIdRel` is `struct { p : StkId }`. `s2v(L, o)` takes `L`, so a copy between two threads' stacks names each: `setobj2s(to, i, s2v(from, j))`, never `setobjs2s` |
| `const Instruction *pc`, `CallInfo.u.l.savedpc` | `u32`, an index into the proto's code | |
| A proto's arrays (`k`, `code`, `p`...), a table's `node`, the string table's `hash` | Views, whose count is always the size field upstream keeps beside them (`sizek`, `sizenode`) | `luaM_growvector(L, &f.k, n, &f.sizek, limit, what)` sets both |
| `TString.contents` and a short string's inline bytes | One view of the string's bytes, without the `'\0'` after them | `getstr(ts)` is that view |
| `Table.array` | `rawptr`, between the backward values and the tags, as upstream | Read only through `ltable`'s `getArrVal`, `getArrTag` and `lenhint` |
| A pointer upstream sets to `NULL` | An optional, `ptr[mut T]?`; a function value too (`hook`, `panic`, a continuation) | `G(L)` and `gcvalue` unwrap with `bit_cast`, as upstream assumes them set |
| `L->errorJmp` | `L.nerrorJmp` (protected calls running) and `L.errorstatus` (what the innermost reads) | A `lua_longjmp` would live on the C stack, which the heap can't point to |
| `const char *` text Lua reads | `string` | |
| `const char *` walked by pointer (`lstrlib`'s matcher, `llex`, `l_str2d`) | An index into a view; NULL for "no match" is `-1` | Hemera has no pointer arithmetic on typed pointers |
| A struct ending in `x[1]` (`TString`, `Udata`, `CClosure`, `LClosure`) | A fixed header, allocated with room after it for the elements, read through a view over the room | Upstream's size formulas kept (`sizeCclosure`); `udata_uv(u)`, `cclosure_upvalue(cl)` and `lclosure_upvals(cl)` give the views |
| `GCObject *` and its casts (`gco2t`, `obj2gco`) | `ptr[mut GCObject]`, cast to and from the object's own type | Every GC object starts with upstream's `CommonHeader` fields, in order |
| `lua_CFunction` | `alias fn(L : ptr[mut lua_State]) -> Result[i32, Thrown]` | A function value, stored in a `TValue` or a `CClosure` |
| `lua_KFunction`, `lua_Hook`, `lua_Reader`, `lua_Writer`, `lua_WarnFunction` | Function values, their `void *ud` a `rawptr` marked `#escaping` | |
| `lua_Alloc` | `runtime.Allocator`, `global_State.allocator` | `memlimit` caps the bytes it holds for the state (plan.md 2.5): `capbytes(g)`, what the collector counts (`gettotalbytes`) plus what's held through `l_stateallocf` (`allocfbytes`: `luaL_Buffer`'s boxes and the external strings `luaL_pushresult` makes of them, which upstream leaves out of `GCdebt`; the pacing still does). `lua_Alloc` stays only for external strings, as `l_stateallocf` |
| A function's `...` (`lua_pushfstring`) | `args : any...` | |

## Errors and Yields

C Lua unwinds with `longjmp`. Hemera has neither that nor exceptions, so **every function that can raise returns
`Result[T, Thrown]`, and each call passes a raise on with `?`**. `Thrown` carries nothing: the status is in the
`lua_State` and the error object on its stack, where upstream keeps them. `luaD_throw` records the status and returns
the `Thrown`; `luaD_rawrunprotected` is the one place a raise is caught. A yield is a raise of `LUA_YIELD`, caught by
`lua_resume`, and finished on the next resume by upstream's own `unroll`/`luaV_finishOp`.

`Thrown` is `#owned`, so a raise nothing passes on or catches is a compile error (E4035): no error can be lost.

**A coroutine closing itself.** `lua_closethread(L, L)` (`coroutine.close` of the running coroutine) closes its
variables, then raises its status (`LUA_OK` when closing went well) with `luaD_throw`, ending the resume that ran
it. It may do so only where the coroutine can yield, so the raise reaches that resume; elsewhere it raises "cannot
close self when non-yieldable", inside a C function's `lua_pcall` with no continuation too (its function runs
non-yieldable, in upstream as here) and inside `lua_cpcall`, whose function runs non-yieldable likewise. This is
upstream's fix for 5.5.1 bugs 4 and 6, which removed `luaD_throwbaselevel` (and with it the port's `throwbase` flag
that let a raise skip inner protected calls).

The public C API keeps this shape: a `lua_*`/`luaL_*` function that can raise returns `Result[..., Thrown]`, where
upstream would call the panic function outside a protected call. `// Upstream: errors return to the host instead of
panicking`.

## What Differs From C Lua

The port runs upstream's code and passes upstream's suite. Where it differs, it's for one of three reasons: Hemera has
no C to lean on, a host should be safe from the scripts it runs, or a host needs something C Lua leaves to the
embedder. Each change is marked `// Upstream` where it's made.

* **Errors come back to the host** (Errors and Yields, above): a raise outside any protected call is a `Result` the
  host must handle, never a call of the panic function and an `abort`.
* **No C.** There are no C modules: `package.loadlib` and the C searchers say "dynamic libraries not enabled", as a
  C Lua built without `LUA_USE_DLOPEN` does. `lua_newstate` takes a Hemera allocator and a seed; `luaL_newstate`'s
  seed hashes an address but no time (the package has no clock). The decimal point is always `'.'` and strings compare
  byte by byte (no C locale). Numbers are written by Hemera's formatter (its `g` exact as C's printf), `%a` by the
  port's own writer, and output ends lines in `"\n"` on every platform.
* **The package does no I/O.** Output, `debug.debug`'s input and `require`'s file searches go through host functions
  (`lua_setwritef`, `lua_setreadf`, `lua_setpackagef`); `os_lib` installs the process's own, with the os and io
  libraries.
* **Broken invariants end the program instead of corrupting memory.** Hemera proves every index in bounds; where it
  can't see upstream's invariant, a `// Bounds:` check ends the program if the invariant is ever broken, where C would
  read or write out of bounds. Stack slots are indexes, so a reallocated stack leaves none dangling.
* **Binary chunks are verified as they load** (Binary Chunks, below), and the VM checks the type of each register
  whose type only run time knows, so a hand-made chunk can't reach memory C Lua would let it.
* **`lua_setlocal` never writes a C function's slots, `lua_getlocal` reads them only as a call or return hook's
  transferred values, and `lua_setupvalue` never writes a C closure's upvalues** (Writing the Code, below): additions
  for memory safety, as the debug library reaches them.
* **Budgets and memory caps** (Memory and Budgets, below): `lua_setbudget` and `lua_setmemlimit` are additions, and
  the library's long loops charge the budget.
* **`LUA_EXTRASPACE`** is a pointer's size in every build: the test build keeps its lock beside it (The Test Build).
* **Dispatch is a `switch`** (C Lua's `LUA_USE_JUMPTABLE` 0): Hemera has no computed goto.
* **Some objects are bigger.** An `UpVal` is 48 bytes, C's 40, since it keeps its stack level (`types.hsc`), and a
  `Table` is bigger too, so `collectgarbage("count")` gives more than C's for the same objects, and the collector
  paces itself on those bytes (a fresh `tools/lua` counts about 37 KB, C's 21 KB).
* **A NaN is written `nan`, or `-nan` with its sign bit set**, on every platform, as glibc writes them (MSVC's C
  library writes `-nan(ind)`): by `tostring`, `%g` and the other float conversions, and `%a`.
* **Files are binary on every platform** (`os_lib/cfile.hsc`): `io` reads and writes `"\n"` as it is, where Windows'
  C library turns it into `"\r\n"` for a file opened without `'b'`. A Windows console is the exception: the `"\r\n"`
  ending a typed line is read as `"\n"`, as C's text mode reads it.
* **`os` behaves as glibc's on every platform** (`os_lib/loslib.hsc`, `system.hsc`): `os.date` is the port's own
  `strftime`, in the C locale, taking C99's conversions everywhere (upstream's Windows build takes fewer); `os.time`
  normalizes fields as glibc's `mktime`; the local time zone comes from `TZ` (a zone file's name or path, or a POSIX
  rule) or `/etc/localtime`, read as glibc reads them, except on Windows, where it's the system's; `os.clock` is the
  process's CPU time (the UCRT's `clock` is wall time); `os.setlocale` knows only `"C"`.
* **The standalone interpreter** (`tools/lua`) has no C signals, so Ctrl+C ends it rather than stopping the running
  chunk; no readline library, so no line editing or history; and no `LUA_MAXINPUT`: a line is read whole, where
  upstream's `fgets` takes one longer than 511 bytes as several.

Speed: on the benchmarks the port takes 1.0 to 1.8 times the time of C Lua as its users get it (computed goto), and
0.95 to 1.7 times that of C Lua built with a `switch`, as the port dispatches, both without assertions; `tables` is
the slowest on x86-64, and the Mac's dispatch-heavy ones are the furthest from the jump-table build (Benchmarks,
Results, for each host and which targets are met). Coroutine-heavy code is faster than C's on Windows. Writing floats
is the slow spot: Hemera's float formatting takes microseconds a number (`tostring` of a float,
`string.format('%g')`), so float-heavy output runs several times slower than C's, and a budget charges each float
conversion hundreds of steps or more (Memory and Budgets).

## Memory and Budgets

Two limits a host sets on a state, which every thread of it shares; neither is upstream's.

* **The memory cap**, `lua_setmemlimit(L, bytes)` (0 for none): every byte the state holds, counted as `lua_memusage`
  counts them, `luaL_Buffer`'s boxes included. Past it an allocation runs an emergency collection, then fails with
  `LUA_ERRMEM` ("not enough memory"), which `pcall` catches.
* **The budget**, `lua_setbudget(L, steps)` (`LUA_NOBUDGET` for none), read back with `lua_getbudget`: the steps code
  may still take, a step being about one instruction's time. Charged are each instruction of a thread with a count
  hook, a step per `LUAI_BUDGETBYTES` (8) bytes allocated, and the library's long loops, which charge their work as
  they go: a pattern's items and a plain find's bytes, `table.sort`'s comparisons, the elements `table.move`,
  `insert`, `remove`, `concat` and `unpack` go through, and the pieces the string library writes one at a time
  (`string.rep`'s copies, `byte` and `char`'s values, `format`'s bytes and conversions, `pack` and `unpack`'s options,
  `gsub`'s positions and replacements, `utf8.char`'s arguments), each priced by its measured time. Work that grows
  with a value's length is charged before it's done: the `utf8` library's byte loops, comparing two long strings and
  finding a long-string key, reading a string as a numeral, an `__index` or `__newindex` chain's hops, `unpack`'s
  "z" scan, and a print's line. A float's conversion to text (`tostring`, concatenation, `format`'s `%f`, `%e`, `%g`)
  is charged by the digits and exponent it works through, a stopgap priced on base's present formatting
  (`luaO_floatsteps`); a full collection, `collectgarbage()`'s or an emergency one, by the bytes it goes over, after
  it. A table's long walks are charged after them too: a lookup or insertion that follows a hash chain past 8 links
  (integer and float keys hash with no seed, so a script can make them collide), a step per 2 links, and a `next`
  that goes over more than 16 empty entries; the hashes, the layout and `pairs`' order stay C Lua's (a hash part of 8
  nodes or more keeps its state's address for it, 8 bytes more than C Lua's). Each call is
  charged its whole work: none has its first steps free. Once it's spent,
  "budget exceeded" is raised before each instruction and at each library check, and no `pcall` catches it; a host's
  own `lua_pcall`, `lua_resume` and `lua_closethread` still give their status.

`lua_host` builds its budgets on these: a run that's out of budget yields where it can, and the script goes on at
its next run (`host/budget.hsc`).

## Binary Chunks

`load` and `string.dump` work as upstream's, with upstream's format, so the dumps are `luac`'s byte for byte. Each
function a binary chunk holds is checked as it loads by `lverify.hsc` (upstream's `luai_verifycode` hook, empty in C):
every operand in its range, every jump inside the code, the instruction pairs the VM assumes (a test and its jump, an
arithmetic opcode and its `MMBIN`), and a return at the end. A chunk `luac` made always passes; a hand-made one passes
only where it reads as one `luac` could have made, as far as memory is concerned, its line information included.
Its header says what's checked and what isn't. A register read before it's written isn't: it holds what was there
last, which can be a value a C function left (a buffer's box, its metatable), so the library functions reachable that
way check their arguments where upstream trusts them (`lauxlib.hsc`'s `boxgc`, `os_lib`'s time zone cache's `__gc`).
`tools/fuzz --mode dump` runs mutated chunks through all of it (Fuzzing). `lua_host` still loads binary chunks only
for trusted callers (`load_binary`).

## lua_host

`host` (package `lua_host`, imported from `vendor:lua/host`) is the layer a Hemera program uses to run Lua without the
C API's stack: an owned `Vm` over a state, `Ref`s that pin Lua values and must be released, `Value`s that carry
nil, booleans, numbers, copied strings and refs across, scripts that wait in memory on tokens and tags under a
budget, a sandboxed `_ENV` granting only what the host chooses, reflection conversion of Hemera values, and handles
for host objects. It's built only on the C API's public functions. `host/package_info.hsc` lists its API by part.

## Writing the Code

* **One Hemera file per upstream `.c` file**, in upstream's order, keeping upstream's comments. A helper of the port's
  own goes next to what uses it.
* **Macros are functions of the same name**, in the `.hsc` of their header's `.c` (`lobject.h`'s `ttisnil` in
  `types.hsc`, which holds `lobject.h`'s, `lstate.h`'s and `llimits.h`'s, and `lgc.h`'s `iswhite` in `lgc.hsc`). One
  that takes an lvalue (`setobj`, `setnilvalue`) takes a pointer to it. `cast_int` and the other `cast_` macros are
  Hemera casts, and `l_likely` is its condition.
* **A view type given as a type argument keeps its `mut` in parentheses**: `Result[(mut T[]), Thrown]`; written
  `Result[mut T[], Thrown]`, the `mut` is the argument's and the view comes back read-only.
* **Memory goes through `lmem.hsc`'s generic functions**: `luaM_newvector(L, n, TValue)?`, `luaM_freearray(L, v)`,
  `luaM_growvector(L, &v, n, &size, limit, "what")?`, `luaM_new(L, T)?`, `luaM_free(L, p)`. A new block is zeroed.
* **A thread is stored as a handle**: `onheap(L)` (lstate.hsc) gives `L` as an `#unrestricted` `lua_StateHandle`, since
  `L` is passed through every raiser and `#escaping` would spread through them all.
* **Output goes through the state's write function.** The package reaches no files, so `lua_writestring`,
  `lua_writeline` and `lua_writestringerror` (types.hsc) write through the `lua_WriteFunction` that
  `lua_setwritef` sets; with none, output is dropped. `lua_writestringerror` takes a string, not a format: write the
  pieces in turn. A line ends in `"\n"` alone on every platform, where C's text-mode stdout writes `"\r\n"` on
  Windows: the bytes written are the bytes Lua made, the same everywhere (`os_lib/output.hsc`). `lua_writeline` doesn't
  flush, where upstream's `fflush`es stdout: the write function flushes as it sees fit (os_lib's process write is
  line-buffered on standard output, and flushes it before anything goes to standard error).
* **Parser frames are on the heap.** Upstream keeps the parser's state on the C stack, each frame linked from the one
  before it: `ls->fs = fs` in `open_func`, `fs->bl = bl` in `enterblock`. Hemera can't let a frame that's older
  point at a newer one on the stack, so:
  * `luaD_protectedparser`'s `SParser` (the token buffer, `Dyndata`, and a copy of the caller's `ZIO`) is on the heap
    (`newsparser`, `freesparser`), and so is `luaY_parser`'s `LexState`. `newsparser` runs before the protected call,
    so it gives null rather than raise when there's no memory, and its callers return `LUA_ERRMEM` as a parse would.
  * Each `FuncState` and `BlockCnt` comes from `newfuncstate(ls)` / `newblockcnt(ls)`, and is given back by a `defer
    releasefuncstate(ls, fs)` / `defer releaseblockcnt(ls, bl)` right after it, where upstream's local would go out
    of scope. A raise gives them back too, and `freesparser` frees them.
  * A `FuncState` keeps its `LexState` as a `LexStateHandle`, read with `fsls(fs)` where upstream writes `fs->ls`.
  * `ConsControl` and `LHS_assign` stay on the stack as upstream's, `#scoped`: they're only ever set where they're
    made. Their `expdesc` `v` is a pointer to one beside them in the maker's frame, since a value loaded from a
    `#scoped` struct counts as local (docs/memory.md, Deep Pointers) and couldn't be passed on by pointer.
* **Buffers (`luaL_Buffer`) never point into themselves.** Upstream's `B->b` points at the buffer's own `init` array
  on the C stack until the buffer grows into a box (a userdata on the Lua stack); Hemera won't let a struct on the
  stack hold a pointer into itself, so:
  * `b` is the box's bytes (its count is `size`) once there's a box, and **empty** while `init` is used;
    `buffonstack(B)` is `B.b.count > 0`.
  * `luaL_buffaddr(B)` gives the current bytes, the box's or `init`'s, from the `ptr[mut luaL_Buffer]`, without storing
    them; its count is `B.size` and the contents are its first `B.n`. Code never reads `B.b` itself.
  * `luaL_prepbuffsize(B, sz)` (and `luaL_buffinitsize`, `luaL_prepbuffer`) gives the free area as a `mut u8[]`, from
    `B.n` to `B.size`, at least `sz` bytes: write into it from index 0, then `luaL_addsize(B, k)`. It's valid until the
    buffer next grows, as upstream's pointer is.
  * `B.L` is the thread as a handle (`onheap`). Declare the buffer as a local, `b : luaL_Buffer`, and pass `&b`.
  * The stack protocol is upstream's exactly: `luaL_buffinit` pushes a placeholder, which becomes the to-be-closed box
    when the buffer grows, and `luaL_pushresult` replaces it with the result; between them the placeholder or box stays
    where upstream expects it (the top, or just below the value for `luaL_addvalue`). The placeholder is a null light
    userdata, since upstream's, the buffer's own address, can't go into the Lua stack.
  * A box's block comes from `lua_getallocf`'s `lua_Alloc` over the state's allocator, and `luaL_pushresult` hands it
    to the result as an external string with room for the `'\0'` after it.
* **Library tables (`luaL_Reg`) are views without upstream's `{NULL, NULL}` sentinel**: `luaL_setfuncs(L, l, nup)`
  and `luaL_newlib` take a `luaL_Reg[]`, and a null `func` is a placeholder, as upstream's. `luaL_checkoption`'s list
  is a `string[]` likewise.
* **linit can't name io's and os's openers.** `stdlibs` keeps upstream's ten entries in the order of their
  `LUA_<libname>K` bits, but io's and os's openers are in `os_lib` (package `lua_os` imports `lua`, so `lua` can't
  name them). A host that grants them hands linit `os_lib`'s openers with `luaL_setoslibs` before `luaL_openlibs`,
  which then opens or preloads them in upstream's order; with none handed over, `luaL_openselectedlibs` skips them.
* **What the libraries ask of the OS goes through host functions**, set before `luaL_openlibs`, so this package does
  no I/O of its own: output through the write function (`lua_setwritef`), `debug.debug`'s input through
  `lua_setreadf`, and `require`'s file searches, file loads and `LUA_PATH` through `lua_setpackagef`. With none set,
  nothing is written, nothing is read, and `require` finds no file. `os_lib` installs the process's own
  (`lua_setprocesswrite`, `lua_setprocessread`, `lua_setprocesspackage`); its `ProcessInput` is the one reader of
  standard input, shared by `io.stdin`, `debug.debug`, `luaL_loadfilex(NULL)` and the REPL, as C's `stdin` is.
  Package paths use POSIX defaults on every platform (`"/"`, no `"!"`).
* **`lua_setlocal` (and `debug.setlocal`) never writes a C function's slots** ("(C temporary)"): it returns NULL (nil)
  as for a missing local, popping nothing, since a C function keeps pointers into its arguments (a gsub replacement
  function could otherwise unanchor the subject, which C Lua then reads freed).
* **`lua_getlocal` (and `debug.getlocal`) reads a C function's slots only in its own call or return hook**, and only
  the values that hook transfers (`lua_getinfo`'s `ftransfer`, `ntransfer`: its arguments before it runs, its results
  after); for any other it gives NULL (nil), pushing nothing, as for a missing local, since a C function keeps private
  state there (a buffer's box, whose `__gc` a script could call while the function writes into the block).
  `// Upstream: an addition (memory safety)`; `test_suite/patches/db_port.patch` and `coroutine_port.patch`.
* **`lua_setupvalue` (and `debug.setupvalue`) never writes a C closure's upvalues**: NULL (nothing), popping nothing,
  as for an upvalue that doesn't exist, since a C function trusts what it keeps there (gmatch's state, coroutine.wrap's
  thread, io.lines' file, math.random's state) and would read a value of another type as it. `lua_getupvalue` still
  reads them: what the libraries keep there is a value Lua code may use anyway or a userdata with no metatable, which
  no Lua function writes into. `// Upstream: an addition (memory safety)`; `test_suite/patches/api_port.patch`.
* **A parameter whose pointer is stored on the heap is `#escaping`** (docs/memory.md, Escaping Parameters):
  `setsvalue(L, obj, x #escaping : ptr[mut TString])`, and so a function passing its own parameter on to one. Objects
  loaded through pointers or made by `luaC_newobj` are unrestricted already, so this is needed only along such chains.
* **No mutable globals.** Upstream has none but constant tables (`luaP_opmodes`, `luaT_typenames_`, `luai_ctype_`, the
  libraries' `luaL_Reg` arrays): those are constant arrays, or built by `#run` where upstream computes them.
* **`goto`.** Hemera has none. A backward `goto` to the top of a block (`retry` in `luaD_precall`, `init` in
  `lstrlib`'s `match`) is a `loop` whose body ends in `break`, the `goto` a `continue`. A forward one to shared code
  (`no_save` in `llex`, `dflt` in `match`) is a block left with `break`, or the shared code a small function.
  `luaV_execute`'s `startfunc`, `returning` and `ret` are nested loops around the dispatch loop: `goto startfunc` is
  `break 3` (the `switch`, the dispatch loop and the `returning` loop), and `goto ret` is `break 2`. Each is marked
  `// Upstream: goto <label>`.
* **`break` inside a `switch` leaves the `switch`**, as in C, and counts as a level for `break N`. Hemera's cases
  don't fall through, so a `break` at a case's end can be left out; upstream's `vmbreak` is `break`.
* **Registers are read through the frame view** `R`, the stack from `base` on, made where upstream's `updatebase`
  re-reads `base`, and indexed through `reg(R, idx)`, which checks `idx` against it (one compare per register access).
  Stacks are upstream's size, with no slack: a suspended coroutine costs what it does in C (plan.md 2.3).
* **A change in behavior has a comment starting `// Upstream`**, saying what upstream does and why this doesn't.
* **A check that's only there for the bounds checks has a comment starting `// Bounds:`**, saying what it can't
  prove without it, and so does one guarding memory reached around the prover (a view made over a raw block, the
  array part's pointer arithmetic). Before adding one, try the form Hemera proves: a loop over a view's elements
  (`for &o in f.k`) rather than over a count kept beside it, or the view's own count rather than its size field.
* **A workaround for a problem in Hemera itself has a comment starting `// Hemera:`**, with a minimal program showing
  it, so it can go when Hemera is fixed.
* **A function not ported yet has the body `not_ported("lvm.c's luaV_concat")`**, which ends the program saying so.
* **`lua_assert` and `api_check`** are `assert`s under `LUAI_ASSERT` (`port.hsc`): on by default, off with
  `--setting=lua_assert=off` (Building and Testing), and always on in the test build.
* **Number formats** are Hemera's: `"%.15g"` is `"%{.15g}"`; `%a` is the port's own writer, since Hemera has none.

## luaconf.h

The port fixes `luaconf.h`'s choices: `lua_Integer` is `i64`, `lua_Number` is `f64`, `LUAI_MAXCCALLS` 200,
`LUA_IDSIZE` 60, `LUAI_MAXSTACK` 1000000, `LUA_COMPAT_GLOBAL` on (upstream's default, which the suite expects:
`global` isn't reserved) and every other `LUA_COMPAT_*` off, the decimal point always `'.'`, and `LUA_EXTRASPACE` a
pointer's size.

## Building and Testing

From `vendor/lua`, with the `hemera` on the PATH:

```
hemera --check --test .                         check the package and its unit tests, building nothing
hemera --test . -o unit.exe && unit.exe         the unit tests
hemera tools/lua -o lua.exe                     the standalone interpreter
```

`os_lib` and `host` are built and tested the same way from their own folders. Settings, each `--setting=NAME=VALUE`
and each a package constant in `port.hsc`:

| Setting | What it does |
| --- | --- |
| `lua_assert=off` | Drops `lua_assert` and `api_check` (`LUAI_ASSERT`, on by default): for releases and benchmarks. The `// Bounds:` checks stay |
| `lua_tests=on` | The test build (below): `ltests.h`'s lock checks, debug allocator and smaller limits, and the T library |
| `lua_hardmemtests=on`, `lua_hardstacktests=on` | The stress builds (below) |

A Debug build (`-d`) carries symbols, so a trace names its functions, and passes the same tests as the Release one,
the suite included, at about the same speed (on Windows, all.lua takes 1.0 s in basic mode either way and 4.2 s in
full mode against Release's 4.0 s; `fib`, `loops` and `spectral` 0-7% longer, asserts on in both). Routine runs use
Release.

Upstream's suite runs from its driver, `test_suite`, which runs all.lua and each of its files alone, in basic mode (the
default build, `_U` set) and full mode (the test build, with the T library), and checks each passes:

```
hemera --setting=lua_tests=on tools/lua -o lua_tests.exe
cd test_suite
hemera --test --test-tags=lua_suite . -o suite.exe
HEMERA_LUA_INTERPRETER=<full path>/lua.exe HEMERA_LUA_TEST_INTERPRETER=<full path>/lua_tests.exe suite.exe
```

Without the two variables the driver builds the interpreters itself. The tag `lua_suite_heavy` adds heavy.lua and
verybig.lua's heavy parts (minutes, and much memory); main.lua, which needs a Unix shell, and files.lua's Unix parts run
on a Linux machine (`test_suite/linux_vm.hsc`, `HEMERA_LUA_LINUX_INTERPRETER` and `HEMERA_LUA_LINUX_TEST_INTERPRETER`).

## The Test Build

`--setting=lua_tests=on` (`LUA_TESTS` in `port.hsc`, off by default) builds what upstream builds with `ltests.h`, which
the suite's internal tests need:

* `LUAI_ASSERT` on, whatever `lua_assert` is set to.
* `lua_lock` and `lua_unlock` check that the core is entered and left in turn. A raise leaves the core locked, as
  upstream's longjmp does. The lock (ltests.h's `struct L_EXTRA`) has 16 bytes of its own in each thread's `LX`,
  before the extra space (`LUAI_LOCKSPACE`), where ltests.h makes it the whole extra space: a host has its
  `LUA_EXTRASPACE` in every build.
* `luaL_newstate` makes the state on the debug allocator (`debug_newstate`): each block with a header and marks, counted
  in all and by type, under the limits `T.totalmem` and `T.alloccount` set. Each state on it (`T.newstate`'s share it)
  is counted, and when the last one closes, `checkfinalmem` asserts every block came back, as upstream's `atexit` check
  does, and the allocator's data (`Memcontrol`) is freed. A test can have these checks counted rather than asserted
  (`DebugReport`).
* `luai_tracegc` calls the registry's `tracegc` function, and `tools/lua` opens the `T` library.
* `ltests.h`'s smaller limits, each a constant that follows the setting where upstream defines it: `LUAL_BUFFERSIZE` 23,
  `MINSTRTABSIZE` 2, `MAXIWTHABS` 3, `STRCACHE_N` and `STRCACHE_M` 23 and 5, `MAXINDEXRK` 1, `LUAI_MAXSTACK` 68000,
  `LUAI_MAXCCALLS` 180, and `LUA_COMPAT_GLOBAL` off.

Of the rest of `ltests.h`, three things don't apply to the port: `l_sprintf`'s prefill of its buffer (the port writes
numbers through its own buffers, never `sprintf`), `LUA_USE_JUMPTABLE` 0 (`luaV_execute` is always a `switch`), and
`LUAI_STRICT_ADDRESS` 0 (stack slots are indexes, which a reallocation leaves valid). The undefs of `lua_strx2number`
and `lua_number2strx` follow the setting: the default build writes `%a` with `lua_hexfloat_format` (glibc's printf's
output, every flag and precision), and the test build with upstream's own writer, which raises for modifiers, as
ltests.h's build does; both read hex numbers with upstream's own `lua_strx2number`. Two more follow the setting,
constants in `lmathlib.hsc`: `LUA_COMPAT_MATHLIB` adds `math.atan2`, `cosh`, `sinh`, `tanh`, `pow` and `log10`,
and `LUA_RAND32` runs the random generator on 32-bit halves (upstream's code for machines without a 64-bit integer,
selected by an `#if`), which gives the same numbers as the 64-bit one.

The code of `ltests.hsc` compiles in every build and its own tests run in the default one, on a state they make with
`debug_newstate`. The port's unit tests run in both builds (`hemera --test --setting=lua_tests=on .`). Under the
setting:

* A test calling the core's own functions (`luaD_call`, `luaD_pcall`, the lexer) holds the lock as the API would
  (`open_counted_in_core`, `enter_core`), and so does a test C function that does, so the C functions and readers
  the core calls leave it and come back as the checks expect.
* Expectations that depend on a limit follow it: the string table's size (`MINSTRTABSIZE` 2 grows while the state is
  made, and those growths are the allocations whose failure a new state survives), `MAXINDEXRK`, `MAXIWTHABS`'s
  absolute lines in `T.listcode`, `LUA_COMPAT_GLOBAL` and `LUA_COMPAT_MATHLIB`, and `%a` without modifiers.
* Left out, each saying why: the comparisons with `luac`'s listings and dumps (`MAXINDEXRK` and `MAXIWTHABS` change
  the code), two tests needing more stack than `LUAI_MAXSTACK` 68000, `%a`'s modifiers, and lauxlib's warning
  functions, which switch with `lua_setwarnf` inside `lua_warning`'s lock, which the checks refuse (upstream's test
  build never installs them).

### Stress Builds

Two more settings stand for upstream's `HARDMEMTESTS` and `HARDSTACKTESTS`, off by default and independent of
`lua_tests`:

* `--setting=lua_hardmemtests=on` (`LUA_HARDMEMTESTS`, `condchangemem`): a full collection at every chance to collect,
  while the collector runs: each `luaC_checkGC`, the VM's three `checkGC`s, `lua_gc`'s `LUA_GCSTEP`, and each new table
  key (an emergency one there). An object the core leaves unanchored across one is freed at once.
* `--setting=lua_hardstacktests=on` (`LUA_HARDSTACKTESTS`, `condmovestack`): the stack reallocated at its size at every
  `luaD_checkstack` that has the room already, and in `luaD_shrinkstack` when it doesn't shrink. A view or pointer into
  the stack kept across one reads freed memory.

Run the unit tests and the suite under them, as upstream's heavy tests, with the setting on every build (here from
`vendor/lua`; the suite's driver takes the interpreters it's given, the test build for L4's files):

```
hemera --test --setting=lua_hardmemtests=on . -o hard.exe && hard.exe
hemera --setting=lua_hardmemtests=on tools/lua -o lua_hard.exe
hemera --setting=lua_hardmemtests=on --setting=lua_tests=on tools/lua -o lua_hard_tests.exe
cd test_suite
hemera --test --test-tags=lua_suite . -o suite.exe
HEMERA_LUA_INTERPRETER=<full path>/lua_hard.exe HEMERA_LUA_TEST_INTERPRETER=<full path>/lua_hard_tests.exe suite.exe
```

and the same with `lua_hardstacktests`. Both are slower: the unit tests take minutes rather than seconds. The unit
tests that only see what the settings change are left out under them, each saying why: under `LUA_HARDMEMTESTS`, those
pinning when finalizers run, objects' ages or how many collections ran; under `LUA_HARDSTACKTESTS`, Lua stack
overflows (each call moves the whole stack: quadratic) and the tests failing each allocation in turn (the stack's moves
are allocations too, whose failure is ignored, as upstream's). Tests that build objects through the core's internals,
anchored nowhere, stop the collector while they do (`state_for_internals_tests`).

## Tools

`tools/skeleton.py` wrote the skeleton: every upstream function as a stub with its Hemera signature, every type, and
each header's simple constants, with upstream's tables and function-like macros as comments to port. It reads clang's
JSON AST of each upstream file, so it sees upstream after the preprocessor, and it works out which functions can raise
over the call graph (its docstring says how). It never overwrites a file that exists unless told to, so it can be run
again for a new release into an empty folder and the result diffed against the port.

```
clang -std=c99 -DLUA_USE_JUMPTABLE=0 -Xclang -ast-dump=json -fsyntax-only lvm.c > <ast folder>/lvm.json  (each .c)
python -I tools/skeleton.py <upstream src> <ast folder> <output folder>
```

## Benchmarks

`tools/bench` holds the benchmarks the port is measured by against C Lua 5.5.1, and `bench.py`, which runs them:

| Benchmark | What it exercises |
| --- | --- |
| `fib`, `loops`, `fannkuch`, `spectral`, `nbody`, `methods` | Dispatch: calls, integer and float arithmetic, `for` loops, array reads and writes, method calls through `__index` |
| `binary_trees` | The collector: many small tables made and dropped |
| `strings`, `gsub` | Strings: concatenation, `string.format`, `rep`, `upper`; patterns, captures, `gsub` with a string, a table and a function, `gmatch`, a plain `find` |
| `tables` | `table.insert` and `table.remove` at the end and in the middle (through `lua_geti`/`lua_seti`), `#` |
| `coro_ui` | 1000 coroutines, 50 resumed per frame, in plain Lua |

```
hemera --setting=lua_assert=off tools/lua -o lua_bench.exe
python -I tools/bench/bench.py RUNS c=<C lua.exe> port=lua_bench.exe [name=path ...] [--only=fib,spectral] [--timeout=S]
```

Each `name=path` is an interpreter, the first the baseline; a path is taken from the folder `bench.py` is run in (the
benchmarks run in `tools/bench`, so it's made absolute first), and a bare name not found there from the `PATH`. Each
interpreter runs each benchmark once untimed, a warm-up, then RUNS timed times, the interpreters taking turns run by
run so a drift in the machine's speed falls on all alike; the table gives the minimum and median wall time and the
minimum's ratio to the baseline's. Every run's output is compared with the baseline's, line endings made the same (C
Lua writes `\r\n` on Windows), and a difference, a nonzero exit, a run past the timeout (600 s) or an interpreter
that doesn't start is flagged on its row rather than stopping the rest; an unknown `--only` name is an error.
Benchmarks need a quiet machine and a Release build without `--debug` (CodeView turns `luaV_execute`'s `switch` into
a chain of compares, plan.md 2.8), with asserts off.

The reference is upstream's own build at `-O2 -DNDEBUG`, twice: `-DLUA_USE_JUMPTABLE=1` (computed goto, what C Lua's
users get, and what the targets are against) and `=0` (a `switch`, the port's dispatch, which separates dispatch from
everything else). The targets (plan.md 5.3): within 1.5x of the jump-table build on dispatch-heavy code, 1.2x on
collector- and string-heavy code.

`tools/bench/ui` is the retained-UI workload through `lua_host`, with no C counterpart: 1000 scripts suspended in one
Vm, each in a sandboxed env granting two actions (a table converted to a struct and back, and a table with no result);
each frame runs 50 of them in turn with a budget of 100 steps, which about half spend before they yield. It prints the
frames' times (minimum, median, 99th percentile, maximum, mean); the target is under 1 ms a frame.

```
hemera --setting=lua_assert=off tools/bench/ui -o lua_ui_bench.exe && lua_ui_bench.exe [FRAMES]
```

To measure another host, cross-build the port for it from Windows (`--os=linux`; for the Mac `--arch=aarch64
--vendor=apple --os=macosx --sysroot=<a macOS sysroot>`: without `--arch` the binary is x86-64 and runs under Rosetta)
and build C Lua on the host (on macOS `clang -std=c99 -O2 -DNDEBUG -DLUA_USE_MACOSX -DLUA_USE_JUMPTABLE=1` over `src`'s
files but `luac.c`, with `-lm -lreadline`). On a Mac run `bench.py` under `caffeinate -dimsu`: a Mac reached over SSH
otherwise sleeps mid-run, and the medians take the sleep.

### Results

Measured at the end of L7 (21 Dec 2026), 7 timed runs each after a warm-up, the port with asserts off, its ratios from
the minimums. Windows: an i9-12900K. Linux: a 4-core VMware VM on that machine (Debian 13), C Lua cross-compiled from
Windows against glibc. macOS: an M2 Pro (arm64). Targets: 1.5x on `fib`, `loops`, `fannkuch`, `spectral`, `nbody`,
`methods`; 1.2x on `binary_trees`, `strings`, `gsub`, `tables`; no target on `coro_ui`.

Windows:

| Benchmark | C jump table, min / median | C switch, min / median | Port, min / median | Port / jump table | Port / switch | Target |
| --- | --- | --- | --- | --- | --- | --- |
| `binary_trees` | 1.981 / 1.987 s | 2.023 / 2.026 s | 2.552 / 2.563 s | 1.29 | 1.26 | 1.2x: **missed** |
| `coro_ui` | 0.900 / 0.902 s | 0.936 / 0.938 s | 0.253 / 0.257 s | 0.28 | 0.27 | none |
| `fannkuch` | 0.912 / 0.916 s | 1.022 / 1.025 s | 1.419 / 1.423 s | 1.56 | 1.39 | 1.5x: **missed** |
| `fib` | 0.358 / 0.361 s | 0.381 / 0.385 s | 0.478 / 0.481 s | 1.34 | 1.25 | 1.5x: met |
| `gsub` | 0.720 / 0.725 s | 0.713 / 0.719 s | 0.784 / 0.788 s | 1.09 | 1.10 | 1.2x: met |
| `loops` | 0.348 / 0.352 s | 0.489 / 0.491 s | 0.485 / 0.488 s | 1.39 | 0.99 | 1.5x: met |
| `methods` | 0.748 / 0.752 s | 0.716 / 0.736 s | 0.934 / 0.944 s | 1.25 | 1.30 | 1.5x: met |
| `nbody` | 1.127 / 1.161 s | 1.168 / 1.191 s | 1.403 / 1.440 s | 1.24 | 1.20 | 1.5x: met |
| `spectral` | 0.285 / 0.288 s | 0.290 / 0.292 s | 0.361 / 0.362 s | 1.27 | 1.24 | 1.5x: met |
| `strings` | 0.161 / 0.163 s | 0.167 / 0.168 s | 0.200 / 0.203 s | 1.24 | 1.20 | 1.2x: **missed** |
| `tables` | 1.415 / 1.425 s | 1.428 / 1.430 s | 2.425 / 2.441 s | 1.71 | 1.70 | 1.2x: **missed** |

Linux:

| Benchmark | C jump table, min / median | C switch, min / median | Port, min / median | Port / jump table | Port / switch | Target |
| --- | --- | --- | --- | --- | --- | --- |
| `binary_trees` | 1.305 / 1.664 s | 1.314 / 1.353 s | 1.571 / 1.588 s | 1.20 | 1.20 | 1.2x: met |
| `coro_ui` | 0.201 / 0.204 s | 0.248 / 0.251 s | 0.244 / 0.251 s | 1.21 | 0.98 | none |
| `fannkuch` | 1.031 / 1.034 s | 1.107 / 1.108 s | 1.435 / 1.435 s | 1.39 | 1.30 | 1.5x: met |
| `fib` | 0.361 / 0.362 s | 0.371 / 0.372 s | 0.495 / 0.497 s | 1.37 | 1.33 | 1.5x: met |
| `gsub` | 0.690 / 0.704 s | 0.705 / 0.716 s | 0.690 / 0.691 s | 1.00 | 0.98 | 1.2x: met |
| `loops` | 0.485 / 0.487 s | 0.508 / 0.523 s | 0.493 / 0.497 s | 1.02 | 0.97 | 1.5x: met |
| `methods` | 0.794 / 0.800 s | 0.766 / 0.782 s | 1.069 / 1.087 s | 1.35 | 1.40 | 1.5x: met |
| `nbody` | 1.238 / 1.244 s | 1.204 / 1.230 s | 1.479 / 1.484 s | 1.19 | 1.23 | 1.5x: met |
| `spectral` | 0.271 / 0.272 s | 0.305 / 0.306 s | 0.403 / 0.406 s | 1.49 | 1.32 | 1.5x: met |
| `strings` | 0.114 / 0.116 s | 0.119 / 0.120 s | 0.150 / 0.150 s | 1.32 | 1.26 | 1.2x: **missed** |
| `tables` | 1.417 / 1.419 s | 1.422 / 1.423 s | 2.442 / 2.449 s | 1.72 | 1.72 | 1.2x: **missed** |

macOS:

| Benchmark | C jump table, min / median | C switch, min / median | Port, min / median | Port / jump table | Port / switch | Target |
| --- | --- | --- | --- | --- | --- | --- |
| `binary_trees` | 1.225 / 1.230 s | 1.359 / 1.360 s | 1.558 / 1.563 s | 1.27 | 1.15 | 1.2x: **missed** |
| `coro_ui` | 0.225 / 0.230 s | 0.300 / 0.305 s | 0.250 / 0.251 s | 1.11 | 0.83 | none |
| `fannkuch` | 1.092 / 1.097 s | 1.266 / 1.267 s | 1.589 / 1.592 s | 1.46 | 1.26 | 1.5x: met |
| `fib` | 0.304 / 0.305 s | 0.439 / 0.440 s | 0.500 / 0.500 s | 1.64 | 1.14 | 1.5x: **missed** |
| `gsub` | 0.589 / 0.591 s | 0.589 / 0.595 s | 0.683 / 0.685 s | 1.16 | 1.16 | 1.2x: met |
| `loops` | 0.357 / 0.358 s | 0.602 / 0.604 s | 0.573 / 0.574 s | 1.61 | 0.95 | 1.5x: **missed** |
| `methods` | 0.764 / 0.773 s | 0.842 / 0.848 s | 0.945 / 0.952 s | 1.24 | 1.12 | 1.5x: met |
| `nbody` | 1.241 / 1.286 s | 1.431 / 1.466 s | 1.478 / 1.515 s | 1.19 | 1.03 | 1.5x: met |
| `spectral` | 0.245 / 0.248 s | 0.390 / 0.391 s | 0.434 / 0.437 s | 1.77 | 1.11 | 1.5x: **missed** |
| `strings` | 0.134 / 0.136 s | 0.140 / 0.140 s | 0.140 / 0.140 s | 1.04 | 1.00 | 1.2x: met |
| `tables` | 1.894 / 1.909 s | 1.902 / 1.913 s | 2.599 / 2.607 s | 1.37 | 1.37 | 1.2x: **missed** |

So plan.md 5.3's targets: the dispatch target (1.5x) is met on every benchmark on Linux, on all but `fannkuch` (1.56)
on Windows, and on `fannkuch`, `nbody` and `methods` on macOS but missed on `fib`, `loops` and `spectral` (1.61-1.77).
The collector and string target (1.2x) is met by `gsub` everywhere, `strings` on macOS and `binary_trees` on Linux
(1.20), and missed by `tables` everywhere (1.37-1.72), `binary_trees` on Windows and macOS (1.27-1.29) and `strings`
on Windows and Linux (1.24-1.32).

The retained-UI workload (built with asserts off, three runs of 2000 frames of 50 runs each) has a median frame of
42-43 us on Windows, 37 us on Linux and 29-31 us on macOS, a 99th percentile of 155-157, 78-80 and 61-78 us, and a
slowest frame of 185-265, 102-226 and 67-112 us: the 1 ms target is met on every host. (With asserts on, as the
L7 review's run was, Windows' median is about 49 us.)

What the misses come from, as L7's speed work measured them; what's left of each needs a change to the compiler or
Hemera's runtime, not the port:

* **Dispatch, on the Mac** (`fib` 1.64, `loops` 1.61, `spectral` 1.77). There C Lua's own `switch` build is 1.45,
  1.69 and 1.59 times its jump-table build on these, and the port is within 0.95-1.14 of the `switch` build: the cost
  is a `switch` against computed goto, which Hemera doesn't have (plan.md 2.8's last step, a compiler feature). On
  x86-64 the two C builds are within 1.13 of each other but for `loops` on Windows (1.40) and `coro_ui` on Linux
  (1.23).
* **Bounds checks in the VM and inlining** (`fannkuch` 1.56 on Windows, 1.39 against the `switch` build). Each
  register access and `code[pc]` is checked against its view, which verified bytecode makes needless; with them
  unchecked (an unsafe experiment) `fannkuch` was 9% faster and `spectral` 27%. Removing them needs a prover fact the
  compiler doesn't have: that a verified function's operands are in range. And with no no-inline hint, LLVM inlines
  `luaH_psetint` where keeping it out of line would let `luaH_fastseti` inline (8% on `fannkuch`).
* **`tables`** (1.37-1.72, the same against the `switch` build, so not dispatch): `table.insert` and `remove` go
  through `lua_geti`/`lua_seti`, whose `index2value` and `luaH_psetint` inline into them badly; a no-inline hint was
  worth 19% in the experiment.
* **`binary_trees`** (1.27-1.29 on Windows and macOS, 1.20 on Linux): every new block is zeroed (`lmem.hsc`, where
  C's `realloc` leaves it as it is; about 5%), besides the dispatch and bounds costs above.
* **`strings`** (1.24 on Windows, 1.32 on Linux, 1.04 on macOS): measured while Hemera still
  zeroed a `luaL_Buffer` on the stack though it's declared `---`. It doesn't any more: 1.15 on Windows, within the
  1.2x target; Linux and macOS haven't been measured again.

`coro_ui` has no target: on Windows the port takes 0.28 of C's time, since C Lua yields with `longjmp`, which Windows'
C library does by unwinding the stack, and the port's yields are returns; elsewhere it's 1.11-1.21.

## Fuzzing

`tools/fuzz` is a differential fuzzer: it runs random Lua programs on C Lua and on the port's `tools/lua`, and
compares what they print and how they end. It's a Python driver (`fuzz.py`, whose docstring gives every option) over
a generator (`gen.py`) and an allow-list (`allow.py`). Every program is a function of its seed: program k of a run is
seed + k, so `--seed S --programs 1` gives program S again, and a run repeats exactly.

The reference is C Lua 5.5.1 with upstream's fixes for the 12 bugs the port carries (Where the Port Is, above):
5.5.1's `src` copied, patched with those commits' hunks (and bd1578bdc5's), and built with the flags of the
computed-goto reference build, out of this tree beside the other reference builds (its `build_fixed.sh` and
`fixed.patch`). Against plain 5.5.1 instead, give `--c-551`: the allow-list's entries for 5.5.1's own bugs then apply.

```
hemera --setting=lua_assert=off tools/lua -o lua_rel.exe
hemera tools/lua -o lua_asserts.exe
python -I tools/fuzz/fuzz.py --c <fixed C lua.exe> --port lua_rel.exe --port lua_asserts.exe --minutes 30 --out <folder>
```

`--out` is required; `--c` too, but in dump mode. `--port` may be given for several builds (both, as above: an
assertion is a finding too); `--programs N` runs N programs instead of a time (100 when neither is given); `--cases`
sets an expr program's cases (60); `--jobs` how many programs run at once (6). Findings go to the `--out` folder, one
`.lua` file each, with both sides' output, exit and error output in a comment at its top, and a summary line ends the
run: programs, cases, time, new findings and the allow-list's counts.

It has three modes:

* `--mode expr` (the default): programs of 60 cases, each an expression or a small block run inside a `pcall` that
  prints its results or its error message. The cases cover integers and floats at their edges, arithmetic, bitwise
  operators, integer division and modulo, comparisons, concatenation and coercions, `tostring`/`tonumber` (with
  bases), `string.format` (every conversion, flags, widths and precisions), the string library with random patterns
  (`find`, `match`, `gmatch`, `gsub` with each kind of replacement), `string.pack`/`unpack`/`packsize`, the math
  library (`exp`, `log` with and without a base, the trigonometric functions), the table library and `sort`, numeric
  `for` loops at the edges, `utf8` (its lax mode too), metamethods (the string metatable's called directly too),
  coroutines (yields across `pcall`, `xpcall`'s handler, `sort`, `gsub` and from inside metamethods and `__close`),
  varargs, error messages, error objects of every type through `pcall` and `xpcall`'s handlers (one with
  `__tostring`), to-be-closed variables left every way, `goto` and closures over loop variables, `load` with an
  environment, a reader and a mode, `math.random`'s sequences after `math.randomseed`, 5.5's syntax (`global`,
  `...t`, const and close locals, read-only loop variables), float keys and their normalisation, and library
  functions called with arguments of any type (their argument checks). A block that may not compile runs as a chunk
  of its own, so its syntax error is its result. Literals are put behind a call now and then, so both the constant
  folder and the VM compute each operation. A program may end with an uncaught error or `os.exit`, and every program
  prints `@done` last. A case whose line differs, or that one side printed and the other didn't, is run alone, its
  expression tree shrunk while it still differs, and written to the findings folder; one that differs only after the
  cases before it is written with them (`context_*`). When every line agrees, different exit codes, error output or
  a missing `@done` are a finding of the whole program (`exit_*`).
* `--mode parse`: generated programs and windows of the suite's files, mutated by bytes and tokens, loaded on both
  sides (the syntax errors compared); the generated ones that load also run, without `os`, `io` and `load` and under
  an instruction limit. The outputs are compared source by source, line by line (a line one side lacks is a
  difference), and then the exit codes and error output. What a source printed and how its run ended are compared
  only in sources without `^`, `%`, `fmod`, `sqrt`, `exp`, `log`, a trigonometric function, a NaN or a hex float
  format (`%a`, `%q`), which a mutated program can't tell apart as `expr` does; loads are compared in all.
* `--mode dump`: the port alone. Functions are dumped with `string.dump`, their bytes changed, and loaded back in
  binary mode: lverify must refuse the chunk, or the chunk must run safely (in a coroutine, under an instruction
  limit, in a small environment), with the debug library reading its (mutated) line information: the active lines,
  a line hook asking each event's frame for its source and line, and tracebacks. A fault names its iteration, and
  the finding's rerun line runs that iteration alone (its last two arguments are the first iteration and the count; a
  sixth saves the chunk, and the dump it came from, to a file). A fault may need the state earlier iterations left, so
  rerun from an earlier first iteration when it doesn't repeat alone.

On the port's side a timeout where C finishes, an exit code other than 0 or 1, or an abort is a fault, reported apart
from divergences. Before comparing, the driver takes out what differs between Windows' and glibc's C libraries rather
than between the implementations: C's text-mode `\r\n` line ends, a NaN's spelling (`-nan(ind)`), `%p`'s addresses
and the interpreter's path in an error message. What remains and isn't the port's bug is in `allow.py`, each entry
with its reason. The driver decides three of them by running parts of the diverging case alone:

* `libm-last-bits`: std:math's `pow` (which `^` calls), `exp`, `log` and trigonometric functions round differently
  from libm's for some arguments (`lmathlib_tests.hsc`). Measured over 20,000 random arguments each against the
  reference, each is at most 1 ulp off, and `math.log` with a base other than 2 and 10 (two logarithms divided) up
  to 3. The driver runs each `^` and such call in the case alone, printing its result's bits, and allows the case
  only when one of them differs, and each that does is within its limit (`ULP_LIMITS`: 2, and 4 for a log with a
  base) or has one that differs inside it; a later `%`, `floor` or `tostring` can make those ulps any difference.
* `nan-sign-and-spelling`: a NaN's sign comes from whichever C library function made it (`fmod(x, 0)` is a positive
  NaN in UCRT, a negative one in std:math), and a negative one is spelled `-nan(ind)` by UCRT, `-nan` by the port;
  once it's a string or packed bytes, the difference can become any other (a length, a match's position). The driver
  allows a divergence when an expression in the case is a NaN on both sides with different bits, a negative NaN on
  both, or a string that differs and holds `nan` on both sides; a positive NaN the sides agree on allows nothing.
* `fmod-argument-order`: `math.fmod` with two bad arguments blames #1 here, #2 in the clang-built reference (upstream
  checks them as `fmod`'s arguments, in an order C leaves unspecified; `lmathlib.hsc`'s `math_fmod`). Allowed only
  when C, given the call's first argument and 1, blames #1 too.

The others match the lines themselves:

* `ucrt-subnormal-hex`: `%a` and `%q` write a subnormal as glibc does (`0x0.fffffffffffffp-1022`); the reference
  build's UCRT normalizes it (`0x1.ffffffffffffep-1023`), the same value.
* `ucrt-hex-modifiers`: the reference build's UCRT has no flags, width or precision for `%a`, which the port writes as
  glibc does; a mutated format with them goes on, in the port, to what C never reaches.
* `address-text`: an address the normalization can't see, since it reached the output escaped (`\ddd`) or, when a
  mutation broke the prelude's `esc`, only as a string's length (the port's `0x` makes it 2 longer).
* Only with `--c-551`: `border-choice` (the length of a table with holes is any of its borders, and 5.5.1 bug 5's
  fix keeps the length hint where C 5.5.1 resets it; allowed only when the traces have as many entries, first differ
  at two borders, and every length the port gave is a border), and `5.5.1-bug-2`, `5.5.1-bug-3`, `5.5.1-bug-11`
  (`for` loops with a NaN, `(-0.0 - 0)`, a hex float's long exponent; `upstream_bugs_tests.hsc`).

`%a` with flags, width or precision isn't generated, since the reference build's UCRT has none (its tests are in
`lstrlib_tests.hsc`, against glibc's output). The fuzzer runs on Windows against the reference build there; on
another host give it that host's C Lua, built the same way (the normalizations above are no-ops for glibc's output).

## Licenses

| What | From | License | Its notice |
| --- | --- | --- | --- |
| The library, the interpreter | Lua 5.5.1, Copyright (C) 1994-2026 Lua.org, PUC-Rio | MIT | `LICENSE.txt` |
| `test_suite` | The Lua 5.5.1 test suite and its `ltests.c`, by the same authors under the same license | MIT | `test_suite/LICENSE.txt` |

Each ported file's header names the upstream file it's translated from and says it's under `LICENSE.txt`.
