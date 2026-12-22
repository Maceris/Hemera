# Compilation

An important note is that we have arbitrary compile-time execution.
This means that it ***is not safe*** to compile untrusted code,
just like it would not be safe to build with untrusted makefiles.

If dealing with potentially untrusted code, any IDE that will
automatically compile the code or do something like request that a language server
calculate values should be avoided, or opened in a safe mode which avoids such operations.

## Compilation Stages

1. Lexing
2. Parsing
3. Type Checking
4. MLIR Generation
5. Compile-Time Execution
6. Optimization
7. LLVM IR Generation
8. Optimization
9. Executable Generation (backend)

```
File Import --> Parse --> Type Check <--\
    /|\/|\                     |        |
     |  \--------+-------------+        |
     |           |            \|/       |
     |           |     Type Deduction --/
     |          \|/
 Execution <--- MLIR Generation 
                 |
                \|/
            Optimization
                 |
                \|/
           LLVM IR Generation
                 |
                \|/
            Optimization
                 |
                \|/
        Executable Generation
```

A syntax error doesn't end a file's parse: each one is reported, and the parser goes on. A line left unfinished, as
while it's typed, keeps its statement: a name missing after a `.`, or an operand missing after an operator at the
end of a line or before a closing bracket, is reported, and the rest of the statement is parsed. An operand on the
next line is the statement's own only if it's indented further than the operator's line starts. A statement with
another error is skipped to the next line that starts at or left of it, outside any block it opened, and a top-level
declaration or import with one to the next line that starts with a name or directive at the line's start. A block
still open at the file's end is taken to have ended before the first declaration at a line's start in it, as its }
most likely went missing there. A top-level declaration with a syntax error anywhere in it isn't checked, so names it
declares are unknown to the rest of the program until it's fixed.

## Checking Without Building

`hemera --check` checks a program and stops before generating it, writing nothing: no MLIR, object file or program.
Some compile-time code only runs as a program is generated, like a `#run` statement in a function, which runs as its
function is generated, or a constant whose value calls a function, worked out when code using it is generated. So a
check goes through what generating would reach, from the entry function and every `#export` on, through what each
function calls and names, and runs that code as generating would, without generating anything. It reports what a full
build would up to generating, and exits as one would, but for what only generating finds: code generation that can't
handle something yet (E5002), and MLIR that isn't valid, which is a compiler bug (E5003). A typed library, whose
interface needs its types' hashes, and `--generate-all` are generated as for a build.

For a build package, the build's own code runs as usual and adds its targets. Each target is then checked and run
through the build's checks (`add_check`), and the build's steps don't run, since they'd use what the targets built. The compiler writes nothing, but the build's code and checks run as they always do, so whatever they write
themselves is still written. `--check` takes the place of `-s`, `-S` and `-c`, and can't be given with any of them.

`--overlay=path=file` reads `file` wherever the compiler would read `path`, and reports what it finds as `path`'s, so an
editor can check its unsaved changes: it writes each changed buffer to a file of its own and passes an overlay for
each, separated by commas or as several flags. Two spellings of a path match when they name the same file, with `.`
and `..` resolved and, on Windows, `\` for `/` and in any case. Packages are still found by listing their folders, so
an overlay can only stand in for a file that's on disk.

## Deterministic Output

The same inputs (source, `base` and `std`, options and settings, and the same compiler) give the
same output, byte for byte, wherever the sources are, and however the work was spread across
threads. That lets you check that two builds of a commit match, name a build
by the hash of its bytes, see only real changes when comparing two compilers' output, and cache or
bisect builds.

What the program says about its sources names them the same wherever they are: `#caller_location`'s and `#source_location`'s
`file_path` and debug info give `base`'s files as `<base>/...`, `std`'s as `<std>/...`, and every other
file relative to the folder of the package being built, with `/` throughout, like
`../shared/parse.hsc`. Error messages keep the path on disk. A PE/COFF program with debug info names its
PDB by the file's name alone, and the PDB names the sources the same way, though the PDB also records
the command that linked it, so it and the program's reference to it match only when written to the same
place; an ELF program's debug info is in the program, and matches wherever it's written.

Work happens on many threads, in whatever order its dependencies allow, so nothing the compiler
writes may depend on that order or on memory addresses. Where the compiler walks a collection to
produce output, or a list compile-time code sees (a package's declarations, a program's packages),
it orders it by something in the source: a name, a path, a position. The object file is named
after the root package's folder, not the output file. Compile-time code can still make a build
differ, by reading the clock or a file that changed; that's the code's choice, not the compiler's.

## Compile-Time Execution

Compile-time code, like `#run` and a constant whose value calls a function, is compiled and run through a JIT: the
compiler generates the code an evaluation reaches as MLIR, lowers it the same way as the program, and runs it on the
machine doing the compiling. Its result becomes a constant in the program, so it can only hold what a constant can:
numbers, booleans, enums, characters, strings, and structs and arrays of them. Pointers other than null can't leave
compile time, since what they point to doesn't exist in the program.

Compile-time code runs once every function it reaches is checked, and only once: checking that needs its value,
like an array's count or an `#if` condition, waits for it, and the program uses the same result. So code that
computes such a value can't call a function whose own checking needs it; that's reported as a cycle. Checking can
use integers, booleans and enum members from it; anything else it gives is only for the program's constants.

Compile-time code runs with `runtime.COMPILE_TIME_CONTEXT`. What it logs is printed by the compiler at the line that
logged it, with `%` filled in like a run-time logger's; warnings are the compiler's warnings, and errors fail the build.
Its allocator gives memory that lasts until the code finishes. A failed assertion, a trap, or a crash, like reading
memory it can't, fails the build at that line, or at the constant or `#run` being worked out, and the compiler goes on
to report anything else wrong.

Each function compile-time code reaches is compiled once for the whole program: a later `#run` or constant that calls
it again, like the compile-time context's logger, which every run has, calls what an earlier one compiled. A function's
values, like a constant it reads, are worked out the same each time, so that's the same code either way. A value
compile-time code works out for reflection, like a constant `compiler.find_constant` finds, is worked out once too.

Compile-time code is the program's own code, with the `#if` choices made for the target, compiled for the machine
doing the compiling. Code that only computes runs the same either way; code that uses the operating system only works
at compile time when the target's operating system is the one compiling it, as it is for a build package. Another
architecture's instructions, from `base/intrinsics`' package for it, are compiled as traps there: a constant holding a
function that uses them gets compiled, but calling it at compile time stops with the trap. So are `base`'s `#foreign`
functions when the target's operating system isn't the one compiling it, like libSystem's for a macOS program compiled
on Windows, which that machine may not have.

Compile-time code can look at the program through `base/compiler`: `compiler.package_info` for a package the file
imports, with its files, imports, functions, constants and types, `find_function` and `find_constant` in one, and
`report`, `report_error` and `report_warning` at any location ([Diagnostics](#diagnostics)).
`compiler.target_setting` reads a setting given on the command line as `--setting=name=value`.

A `PackageInfo`'s constants have their values only when the program's code names `PackageInfo.constants` somewhere,
like `for constant in package.constants`, since working out every constant of every package is most of the cost of
describing a program. Otherwise each `ConstantInfo` still has its name, type, location and documentation, but a value
whose `data` is null, as one that can't be worked out has; `find_constant` works out the one it finds either way,
along with every other package's constant of the same name in that program, in one run, since code that asks one
package for a constant by name, like a tier each package declares, tends to ask the rest.
Code that only reads a `PackageInfo` through reflection, like printing it as an `any`, doesn't name the field, so it
sees constants without values.

### Diagnostics

Every error and warning has a code, printed with a prefix saying whose it is: `hemera:E4015` for the compiler's own,
like MSVC's `C4996`, and `fonts:W0003` for one a package's compile-time code reported. A code stays the same when its
message is reworded, so it's what to search for, and what to name when allowing or denying a warning.

```
main.hsc(12,5): error hemera:E4015: Type mismatch. the returned value needs int, not a string
fonts_test.hsc(14,9): warning fonts:W0003: Arial has no glyph for U+16A0
```

Compile-time code reports one with a code of its own through `compiler.report`:

```
check_glyphs :: fn(font : Font, location := #caller_location) {
    for code_point in font.missing {
        compiler.report(.Warning, #package_name, "W0003", location, "% has no glyph for U+%", font.name, code_point)
    }
}
```

* The prefix is usually `#package_name`, the reporting package's name. It's a convention, not a guarantee: any name
  can be a prefix, so two packages with the same name, or one using another's prefix, share codes. `hemera` is the
  compiler's own, and no package can use it or be named it (E4044).
* The code is ASCII letters and digits, starting with `W` for a warning and `E` for an error, so it can be searched
  for and says what it is.
* A prefix that isn't a name, or a code that isn't one of those, is an error (`hemera:E4029`) in the diagnostic's place.

`compiler.report_error` and `compiler.report_warning` report with the compiler's codes for compile-time code's
diagnostics, `hemera:E4029` and `hemera:W4001`, for a message that doesn't need a code of its own.

A diagnostic names its file by its path on disk, compile-time code's too: a `#source_location` is given back its folder,
so `../shared/parse.hsc` is reported beneath the root package's folder, and `<std>/...` beneath std's. `base`'s files,
which aren't on disk, keep their `<base>/...` names.

### Diagnostics as JSON

`hemera --diagnostics=json` prints each diagnostic as a JSON object on a line of its own, for tools like an editor to
read, in place of its text (`--diagnostics=text`, the default):

```
{"severity":"error","code":"hemera:E4015","file":"D:/project/main.hsc","line":12,"column":5,"message":"Type mismatch. the returned value needs int, not a string"}
```

* `severity` is `error`, `warning` or `information`, the last for what compile-time code logs below the warning level.
* `code` is the prefix and code, as the text gives them. Information has none, and leaves it out.
* `file` is the path on disk, with `/` throughout, or `<base>/...` for `base`'s files.
* `line` counts from 1, and `column` counts bytes from the line's start, from 0, as the text's do. The line is 0, and
  the column with it, when the diagnostic is about no line in particular, like a file that can't be written.
* `message` is the text after the code.
* `target` is the build package's target whose check found it, like `"target":"kernel"`. A diagnostic of the
  build's own code, or of a program that isn't a build package, has none. A file several targets read can have the
  same diagnostic once for each.
* `inserted`, for one in code an `#insert` put in, is each `#insert` that put it there, the first first, as `file`,
  `line` and `column`, like `"inserted":[{"file":"D:/project/main.hsc","line":12,"column":4}]`. Its own `file`, `line`
  and `column` are where the code is written, and the message ends with the same sites as text.
* `fixes`, when the compiler can tell how to fix it, is each way, the likeliest first, as a `title` and its `edits` in
  the diagnostic's own file, each an offset and a length in bytes, in the text the compiler read, and the text that
  goes there: `"fixes":[{"title":"Change to count","edits":[[310,5,"count"]]}]`. Edits don't overlap, and are in the
  order they're in the file. There are fixes for:
  * a match that leaves cases out (E4026): an arm for each enum member or union variant it leaves out, `case .Name =>
    {}` or `case Name(_) => {}`, each on its own line before the match's `}`, or `case _ => {}`;
  * a doc comment's `@param` naming no parameter (E4041): naming the one parameter without a `@param` instead, when
    there's one, or removing the tag and the lines that go on with it;
  * an undeclared name before a `.` (E4008) that's the name of a package in `base`, `std` or `vendor`, or one another
    file of the package imports: importing it, the import put where the [style rules](formatting.md) sort it;
  * an undeclared name (E4008) or a struct's unknown member (E4017) spelled almost as one in scope: up to three names,
    within two edits and a third of the name's length, the nearest first.

  Code an `#insert` put in has none, as a fix would change the quote.

They come in the order the text would, a build package's targets in order, and the exit code is the same.

Standard output carries those lines and nothing else. Everything else that would go there goes to standard error
instead: the compiler's other output, and what compile-time code prints, whether through `base` or through a C library
it calls. So a reader can take every line of standard output as a diagnostic.

### The Name Index

`hemera --index=file` writes down what each name in the program refers to, for tools like an editor's go to
definition: every declaration, and every use of one. Names are resolved as they're checked, so it's usually given with
`--check`. It's written when the run ends, whether it worked or not, and covers whatever was checked by then. For a
build package, it's the build's own code and every target's, merged.

```
{"version":1,"files":["D:/project/main.hsc","D:/project/shapes.hsc"],
 "declarations":[
 {"file":1,"name":[52,5],"span":[52,96],"kind":"type","brief":"A point on the plane."},
 {"file":1,"name":[63,1],"span":[63,70],"kind":"field","type":"int"}],
 "uses":[
 [0,140,5,0],
 [0,212,1,1]]}
```

* `files` are the files it mentions, by their paths on disk with `/` throughout, or `<base>/...` for `base`'s.
* Each declaration has its file's number, its name's offset and length, and the first and last byte of its tokens,
  all in bytes from the file's start. Its `kind` is `function`, `type`, `constant`, `field`, `member` (an enum's),
  `variant` (a union's), `parameter` or `local`. It has its `type` as errors write it, except a type's, and its doc
  comment's `brief`, `details` and `tags`, each tag its kind, name and text, when it has one.
* A local or a parameter that can't be assigned to, like `c :: 3` or any parameter, unlike `x := 0`, has
  `"readonly":true`. A type has `is`, its shape: `struct`, `enum`, `union`, `alias`, `distinct` or `other`. A macro
  has `"macro":true`.
* A function has `parameters`, in order, each with its `name` and its `type` as errors write it, a variadic one's its
  elements' with `"variadic":true`. A default written in the function's own signature has `default`, its offset and
  length in the function's file. A generic's are as its signature writes them, a parameter's type empty when none is
  written.
* Every struct's fields, enum's members and union's variants are there, used or not, each with `in`, the number of
  the type's declaration.
* A value, a field, a member or a function has `of`, the number of the declaration of the type whose members a `.`
  after it names: its type's, through aliases and pointers, or a function's first result's. There's none when that
  isn't a struct, enum or union the program declares, or for a generic's own locals and fields, whose types its
  instances decide.
* `imports` lists each import in the program's own code: a file's number, the offset and length of the name the
  package is used by, and the folder of the package, `<base>/...` for `base`'s.
* Each use is a file's number, the offset and length of the name used, and the number of the declaration it names,
  counting from 0. A use of a generic's instance is a use of the generic.
* Uses are only in the program's own code: not in `base`, `std` or `vendor`, unless the package being built is in one
  of them. Every declaration a use names is there, wherever it is.
* What code an `#insert` puts in declares is there, at the first `#insert` that put it there in the program's own
  code: its `name` is that `#insert`'s offset and length, and its span too, and its `text` is its name, as several can
  be declared at one `#insert`. When its name is written in the quote, `written` is where: a file's number, an offset
  and a length. A name made at compile time, like `compiler.name`'s, has none.
* A use in a quote in the program's own code is where it's written in the quote, of what it names where it's inserted.
  A quote inserted at several places can name a different declaration at each: the first is kept.
* For a build package, `targets` names its targets, and `readers`, one entry for each of `files` in the same order,
  lists the numbers of the targets that read that file, so a tool can check only the targets a changed file is in
  (`--targets`).

### Allowing and Denying Warnings

A warning can be allowed, so it isn't shown, or denied, so it's an error that keeps its code and fails the build.
Lists of warnings name them by pattern: a `prefix:code` like `hemera:W2001`, `prefix:*` for every warning with that
prefix, or `*` for every warning.

* **A build:** `--allow` and `--deny` on the command line, each a list separated by commas, like
  `--allow=hemera:W2001,fonts:*` or `--deny=*` for a build with no warnings. A build package's targets have the same
  lists in `BuildOptions.allowed_warnings` and `denied_warnings`, which `command_line_options()` fills from the
  command line.
* **A package:** an `ALLOWED_WARNINGS` constant in any of its files, usually `package_info.hsc`, which allows those
  warnings wherever they're located in the package, whoever reports them: `ALLOWED_WARNINGS ::
  string.["hemera:W2001"]`. It's read as it's written, so it's an array of string literals (E4046 otherwise).

* **A declaration:** `#allow("hemera:W2001")` after its name, with one pattern or several, allows those warnings from its
  name to its end ([directives.md](directives.md#allow)).

```
// package_info.hsc of a package written in Serbian, which mixes Latin and Cyrillic on purpose

package srpski

ALLOWED_WARNINGS :: string.["hemera:W2001"]
```

A warning a package or a declaration allows is hidden even when the build denies it, as is a build's allowed one. Only the packages
being built show their warnings: those in base, std and vendor are hidden, unless the root package is one of theirs.
A denied warning is reported as an error with its own code, like `error hemera:W2001: ...`.

## Code Values

Compile-time code can make code, as syntax trees, never as text: a `compiler.Code` is a tree the compiler keeps, which
compile-time code holds by handle. A **quote** makes one from Hemera written in place, parsed but not checked, so the
names in it needn't exist where it's written:

```
sum :: #code(a + b) // one expression
body :: #code {
    // statements
    total += item
}
```

In a quote, `#insert` puts a value there when the quote is evaluated, worked out where the quote is:

| What's inserted | Becomes |
|---|---|
| A `compiler.Code` | Its tree, copied; statements inserted among statements go in as statements |
| A type | That type, as itself, so nothing is looked up by its name |
| A number, boolean, character, string or enum member | A literal of it |

```
sum :: #code(a + b)
n := 6 * 7
product :: #code(#insert sum * #insert n) // (a + b) * 42
sized :: #code(size_of(#insert u64)) // size_of(u64)
```

`#insert`'s operand binds like a prefix operator's, so `#insert sum * #insert n` multiplies two insertions; anything
bigger than a name, a call or a prefix operation goes in parentheses. An inserted tree gets the parentheses its operators
need where it lands. An `#insert` in a quote inside a quote belongs to the inner one.

`compiler.code_text(code)` gives the code as Hemera, laid out as `hemera-format` lays files out ([The
Formatter](formatting.md#the-formatter)), which parses back into the same tree.

Only compile-time code has code: like a pointer, a `compiler.Code` can't be a constant of the program, and a function
that quotes can only run at compile time.

### Inserting Code

Outside a quote, `#insert` puts code into the program, in a function's body: its operand is compile-time code giving a
`compiler.Code`, run once, like a `#run`, so it can call functions and use constants, but not the body's own variables.
The code is checked and generated as if it were written there:

```
definitions :: fn() -> compiler.Code {
    return #code {
        total := 0
        total += 40
    }
}

seven :: fn() -> compiler.Code {
    return #code(3 + 4)
}

main :: fn() -> int {
    #insert definitions() // total is declared from here on
    total += #insert seven() - 5 // (3 + 4) - 5
    return total // 42
}
```

* **Statements** go in among the statements around them, so what they declare is seen after them. **An expression**
  goes where the `#insert` is, as one value, whatever its operators. Statements where an expression goes are an error.
* **Names** in the code are looked up where it's put, so it can use and declare the names around it. That's what
  makes `#insert` the general tool; for code that keeps to itself, use a [macro](#macros).
* **Each insertion is a copy**, so the same code inserted twice declares two sets of variables.
* **Errors** in inserted code are reported where it was written, the quote, followed by where it was inserted.
* **To see what was inserted**, `--show-inserted=file:line` prints the code each `#insert` on that line put there, as
  Hemera. The file is matched by the end of its path.
* **In a generic function's body**, each instance has a tree of its own, so what's inserted is worked out with that
  instance's types and values, like `T` and `capacity` in `fn[T, capacity: usize]`. A constrained generic whose body
  inserts code is checked at its instances, rather than once before them (see [types.md](types.md#checked-bodies)).
  So does a generic type's instance, for `#insert` among its fields or variants, which can use its parameters, like
  `value : T` in `struct[T]`.

### Declarations, Members and Cases

`#insert` also goes at the top level of a file, where its code holds declarations, and among what's inside a struct,
union, enum, `match` or `switch`. What goes inside something else is quoted with a word after `#code` saying what it
holds, parsed as it is there:

| Quote | Holds | Inserted among |
|---|---|---|
| `#code { ... }` | Statements, or declarations | A body's statements, or the top level of a file |
| `#code fields { ... }` | Fields | A struct's fields |
| `#code variants { ... }` | Variants | A union's variants |
| `#code members { ... }` | Members | An enum's members |
| `#code patterns { ... }` | Patterns, each with what it runs | A `match`'s |
| `#code cases { ... }` | Cases | A `switch`'s |

```
position :: fn() -> compiler.Code {
    return #code fields {
        x : f32,
        y : f32,
    }
}

Point :: struct {
    #insert position(),
    z : f32,
}

#insert declarations() // what it declares is the package's, like anything written here
```

The words are only special right after `#code`, so `#code(Point.{})` and a struct's own `fields` mean what they always
do. A list of such quotes (`compiler.list`) puts each one's items there, so a generator can make them one at a time.

In a quote, they're spliced the same way: an `#insert` among a quoted `match`'s patterns, or a quoted struct's fields,
puts each of the code's items there, so a generator can build a `match` from patterns it made:

```
#code {
    classify :: fn(color : Color) -> int {
        return match color {
            #insert patterns()
            case .Blue => 3
        }
    }
}
```

### Making and Inspecting Code

In a quote, `#insert` also puts a declaration's name in place (`#insert name :: fn() {...}`), a member's name
(`#insert name : int` among fields, `#insert name = 3` or `#insert name,` among an enum's members, `value.#insert name`
and `.#insert name` to reach one), parameters in a parameter list (`fn(#insert parameters)`), arguments in a call
(`f(#insert arguments)`) and a type where one goes (`-> #insert T`, `ptr[mut #insert T]`). `base/compiler` makes the
code for those from values, for what a quote can't say, like a name from a table:

| Function | Makes |
|---|---|
| `compiler.name(parts...)` | A name, its parts joined, like `compiler.name("load_", "u64")`, which is only ever an identifier: anything else is an error there |
| `compiler.literal(value)` | A literal of a number, boolean, character, string or enum member |
| `compiler.type_code(T)` | A type, as itself |
| `compiler.list(items)` | A list, whose items go in its place, each one of what holds it: arguments, parameters, statements. Statements given are each an item |
| `compiler.parameters(F)`, `compiler.arguments(F)` | A function type's parameters as a parameter list, and their names as arguments |
| `compiler.described_type(info)` | The type a `ptr[TypeInfo]` describes, for what takes a `type` |

Each comes from where it's called, which is where an error in it is reported. Text never becomes code any other way:
there's no parsing a string, so what's generated is always Hemera the compiler has parsed or built.

```
Calls :: struct {
    add : fn(a : int, b : int) -> int,
    negate : fn(value : int) -> int,
}

// A function per call, passing its number and arguments on to dispatch
stubs :: fn() -> compiler.Code {
    info :: cast[ptr[compiler.TypeInfoStruct]](type_info_of(Calls))
    made : compiler.Code[..]
    for member, i in info.members {
        function :: compiler.described_type(member.member_type)
        array_add(&made, #code {
            #insert compiler.name(member.name) :: fn(#insert compiler.parameters(function)) -> int {
                return dispatch(#insert i, #insert compiler.arguments(function))
            }
        })
    }
    return compiler.list(made)
}

#insert stubs() // add and negate
```

Code that takes code can look at it: `compiler.code_kind(code)` says what it is (an expression, statements, a name, a
type, a literal, a list, or fields, variants, members, patterns or cases), `identifier_of` gives a name's text,
`items_of` the items of statements, a list and the rest, and `location_of` where it was written or made.

### The Top Level

At the top level, an `#insert` may declare any name, so a name the package doesn't declare otherwise waits for it, as it
waits for an `#if` that may declare it, and so does a name a file looks for in a package it imports whose `#insert` may
declare it. That includes a name one of the file's imports declares: the package's own declaration wins, so if the
inserted code declares it too, that's the one used. A builtin, a name from base (like `array_add`), or a package a file
imports under that name, is used without waiting, so the code an `#insert` runs can use them; if inserted code turns
out to declare it too, that's an error, since the package's own would have been meant. Code an `#insert` runs can't need a name only that `#insert` declares, nor a name it may declare that an import
also does, which is reported as a cycle.

### Macros

A **macro** is a function marked `#macro` that gives a `compiler.Code`, called with `!` after its name. The call is an
`#insert` of what the function gives, run at compile time, with each argument for a `compiler.Code` parameter quoted as
it's written, unchecked. Other arguments are values, worked out at compile time like any `#insert`'s:

```
swap #macro :: fn(a : compiler.Code, b : compiler.Code) -> compiler.Code {
    return #code {
        temporary := #insert a
        #insert a = #insert b
        #insert b = temporary
    }
}

add #macro :: fn(target : compiler.Code, amount : int) -> compiler.Code {
    return #code {
        #insert target += #insert amount
    }
}

main :: fn() -> int {
    temporary := 1
    total := 41
    swap!(temporary, total) // temporary is 41, total is 1: the macro's temporary is its own
    add!(total, 41)
    return total // 42
}
```

A macro is called as `name!(...)` or `package.name!(...)`, in a body, as statements or as an expression, and nothing
follows the call. It's still a function, which other compile-time code can call without `!` to get its code.

A macro's code is **hygienic**, unlike a plain `#insert`'s:

* **What it declares is its own.** A local its code declares is seen only by code the same expansion wrote, so it
  can't hide the caller's variables or be used by them, even one with the same name. Each expansion is apart from the
  others, and from those of macros its code calls.
* **Its names are the macro's.** A name its code uses that isn't one of those locals is looked up from the file the
  macro was written in, with that file's imports, so the caller needn't import what the macro uses, and can't change
  what it means by declaring the same name.
* **The code it's given stays the caller's**, wherever the macro puts it: its names are looked up as they would be
  where the call is written.

So names reach the caller only through arguments: code a macro is given can name the caller's variables, and code a
macro writes can't. A name made with `compiler.name` is code the macro wrote.

Code a macro gives may call macros, including itself, but expansion stops with an error 64 insertions deep. Like any
`#insert`, a macro call in a generic function's body is expanded for each instance.

## Build Packages

A program whose compile-time code registers targets with `compiler.add_target` is a build package: it produces
nothing itself, and once it's checked, the compiler builds each target it registered, in the same process, several
at once (see below). A target is a root package and its `BuildOptions`, usually started from
`compiler.command_line_options()` so settings and options given on the command line carry over. Its `root`,
`output_path` and `linker_script` are relative to the build package's folder. An output's folder is made if it isn't
there, unless the build only checks, so a build package can send its outputs out of its sources, to a `build` folder
of its own. Compile-time code that writes files, as a step or a target's own checks might, can ask
`compiler.checking()`, true under `hemera --check`, and write nothing then, as the compiler doesn't.

An output's name, `output_path` or `--output`, names every file made from it: `name.mlir`, `name.o`, and on Windows
`name.exe` or `name.dll` once it's linked. A name that already ends with that extension keeps just the one, so
`--output=tool.exe` makes `tool.exe`.

```
package build

import compiler from "base:compiler"

build :: fn() {
    kernel := compiler.command_line_options()
    kernel.name = "kernel"
    kernel.root = "../kernel"
    kernel.target_options.os = .None
    target :: compiler.add_target(kernel)
    compiler.add_check(check_program)
    step :: compiler.add_step(make_image, compiler.all_targets())
}

#run build()
```

A build package can find what to build instead of naming it. `compiler.subfolders(folder)` lists the folders in
one, and `compiler.load_package(folder)` gives a package's info whether the build imports it or not: a package
nothing imports is checked on its own, as the root of a program of its own, so its constants have that program's
types and are compared by name. What to build is then up to the build package's code, like every package in
`programs` whose `KIND` is `Program`:

```
for folder in compiler.subfolders("../programs") {
    package := compiler.load_package(folder) or_continue
    kind :: compiler.find_constant(&package, "KIND") or_continue
    if (reflection.enum_member_name(kind.value) or_else "") == "Program" {
        // add_target, with root = package.path
    }
}
```

Checking a package is the costly part. When all a build needs is whether a package declares a name, like whether a
test package has a `main` of its own, `compiler.declares(folder, name)` says, from its files parsed but not checked:
a top-level declaration, or one in an `#if`'s branch there, counts. What the files report is left to the package's
own build.

Each target is checked on its own, with its own `#if` choices and settings, then every check registered with
`compiler.add_check` runs on it, with its `BuildOptions` and its whole program as a `ProgramInfo`. A check that
returns false, or reports an error, stops that target. The rest are generated and linked, then each step registered
with `compiler.add_step` runs, after the targets it depends on, with their outputs. Checks and steps are the build
package's own functions, so they run with its types: a value from a target, like a constant in its `ProgramInfo`,
has the target's types, which are compared by name (see `ConstantInfo`). Its packages' constants have values only
when the build's code names `PackageInfo.constants` (see Compile-Time Execution); a check that wants a few uses
`find_constant`, which works out just those.

Targets are built several at once, each a program of its own: its files are read, parsed and checked for it, even
ones another target already used, since its `#if` choices, settings and package paths can make them mean something
else, and the work within a target is spread across threads like any program's. `--jobs=N` says how many are built
at once: 1 for one at a time, in the order they were registered, and by default half the machine's logical
processors. The checks take turns, since they run the build package's own code, though describing a target for them,
its packages' records and any constants the build names, is done beside other targets'. Either way, each target's outputs
are the same (see Deterministic Output), and what it reports, its errors and warnings and `--time-phases`'s lines, is
printed in one piece and in the order the targets were registered, once it and every target before it are done.
A target's errors stop only it: the others are still built, and the build fails. Steps run once every target is done.

`--targets=a,b` builds only the targets with those names, by `BuildOptions.name`, as an editor does to check just the
ones a saved file is in. The build's steps don't run then, as they'd want every target. A name the build has no
target for is an error (E4047).

### A Long-Lived Compiler

`hemera --serve` is a compiler that stays running and checks what it's asked to, for tools like an editor, which
would otherwise check a build package's own code again with every check. It reads a request, a JSON object, from each
line of standard input: `{"arguments": ["--check", "--targets=kernel", "src/build"]}`, with the arguments a `hemera`
run would take. It answers on standard output with that check's diagnostics, one JSON object a line, as
`--diagnostics=json` prints them, then `{"done":true,"exit":0,"restart":false}`: the exit code `hemera` would have
given, and whether it should be started again before the next request, which it asks once it's using more memory
than `--memory-limit=MB` allows. What else it, or compile-time code, prints goes to standard error.

The first check of a build package keeps the build: its program, the packages `compiler.load_package` loaded, and the
targets it registered. A later check reuses it, checking only the targets, while nothing it was worked out from has
changed:

* the arguments, but for `--targets`, `--overlay`, `--index` and `--diagnostics`, which can differ;
* the bytes of every file the build read, and the files in each of its packages' folders;
* what each folder `compiler.subfolders` listed lists now;
* each package `load_package` loaded, which is checked again if its files changed, and still counts as the same if
  it reports nothing and its constants are what they were, which is what the build could have read of it;
* what each `compiler.declares` answered, asked again of the files as they are now.

The build's own diagnostics are reported again with each check that reuses it. A loaded package whose files now have
errors keeps the build too: a fresh `hemera`'s build would stop at those errors, so each check reports them, checks
no targets, and gives `hemera`'s exit code for errors. Once it has no errors, and its constants are as they were, the
targets are checked again.
Any other check is answered
`{"done":false,"restart":true}` without running, for a compiler started afresh to answer, so every answer is what a
fresh `hemera` would give. A build whose compile-time code reads other files than these wouldn't see them change.

Each check's targets are freed once it's done, with what the build's checks were given about them: the
`BuildOptions`, the `ProgramInfo` and its packages, and the type values in them. A check can use those while it runs,
but mustn't keep them, in a global for instance, for a later call to read: by then they're gone. What the build made
before its first target, like what `build` registered, stays.

## Compile-Time Permissions

Compile-time code can't run other programs or write outside the output folder unless the command line grants it
with `--allow-run`. Code reads what it was granted with `compiler.build_permissions()`, and functions like
`os.run_process` check it themselves.

The grant only covers compile-time execution started by the build package: its own `#run` code, and the steps
and checks it registers. That includes any library code they call, like `std`'s `os.run_process`, which reads the
grant from where the run started rather than from the file it's in. `#run` code anywhere else, like in an imported
package, always runs without it, so importing a package never hands it the build's permissions.

## Freestanding Programs

Normally the output includes startup code that sets up the first carrier block (see
[calling_convention.md](calling_convention.md#carrier-register)) and context before calling the entry function.
Programs with nothing underneath them, like kernels, turn it off with `TargetOptions.startup_code = false`.
Their entry function is then entered from outside Hemera, so it's declared `#calling_convention(.c) #no_context`
([calling_convention.md](calling_convention.md#functions-entered-from-outside)), and keeps its own name for the linker
without needing `#export`. It has to set things up before calling any Hemera code that needs a context:

```
kernel_entry #calling_convention(.c) #no_context :: fn() #never_returns {
    /* ... */
}
```


1. Point a carrier block's `stack_limit` at the end of the stack, and load it with `intrinsics.set_carrier`.
2. Push a context made of constants, like `push_context boot from runtime.MINIMAL_CONTEXT`, until there's a heap,
   a logger and a clock (see [control_flow.md](control_flow.md#pushing-a-whole-context)).

Programs with small fixed-size stacks, like kernels, can also set `TargetOptions.max_frame_size`: any function whose
stack frame is larger is a compile error (E6001), so a large stack buffer is caught when building rather than when the
stack runs out. Frames are measured as the machine code is generated, after optimization, so what's inlined into a
function counts toward its frame. The error names the function, and with debug info is at its declaration.

Freestanding programs usually also set `TargetOptions.stack_check_failure` to `.Trap`, since they have no allocator
for `morestack`.

## Linking

The compiler links the output itself, with LLVM's `lld`: `lld-link` for PE/COFF, `ld.lld` for ELF and `ld64.lld` for
Mach-O, found in the
compiler's own folder first and then on the PATH. Hemera's build puts the ones its own LLVM builds there, beside
`hemera`, with Hemera's patches, so a compiler and its linkers come together, whatever the PATH has. A build package can
give a target another with `TargetOptions.linker`: a program's name, found the same way, or its path, relative to the
build package's folder. It's given the same arguments `lld` would be, so it has to take them,
as `link.exe` does `lld-link`'s. The object format follows the target's OS:

| OS | Format |
|---|---|
| `Linux`, `None`, `SlopOS` | ELF |
| `Windows`, `UEFI` | PE/COFF |
| `Mac` | Mach-O |

A RISC-V UEFI application is the exception: linked as an ELF, then made into a PE image (see
[UEFI Applications](#uefi-applications)).

`TargetOptions.linker_script` places sections, for outputs loaded at fixed addresses like kernels.

The libraries `#foreign` functions come from (`name.lib` for PE/COFF, `libname.so` or `libname.a` for ELF, and
`libname.tbd`, `libname.dylib` or `libname.a` for Mach-O) are found in
the folders given with `--library-path=<folder>`, as many as needed, before the ones the linker looks in itself. A
build package gives a target its own with `TargetOptions.library_paths`, relative to the build package's folder, and
those given on the command line come after them:

```
options := compiler.command_line_options()
runtime.array_add(&options.target_options.library_paths, "../third_party/vulkan/lib")
```

On Windows, lld-link finds the Windows SDK's libraries itself when the `LIB` environment variable isn't set, and only
looks where `LIB` says when it is, so a library path is the way to add a folder.

### macOS Programs

A program for `OS == .Mac` is a hosted program for macOS 14.4 or later, the first with `os_sync_wait_on_address`, which
threads wait with, on Apple silicon (`--arch=aarch64`) or an Intel Mac (`--arch=x86_64`), built with `--os=macosx`
(`--vendor=apple --os=macosx --arch=aarch64 --sysroot=<SDK>` from another system). Its system calls aren't a
stable interface there, so `base`'s runtime calls libSystem, the C library every program links, through `#foreign`
functions. A program built elsewhere is linked against the macOS SDK given with `--sysroot=<folder>`: the SDK itself, or
any folder holding a copy of its `usr/lib`, whose `.tbd` files list what libSystem has; a build package's targets for
`.Mac` are linked against the one the command line gives. dyld starts the program at its entry, which it calls as C's
`main`, and the program exits with `main`'s result. `ld64.lld` signs it ad hoc, which Apple silicon requires of every program it runs.

A library a `#library` names is linked from the SDK or a `--library-path`, by its `.tbd` or `.dylib`, and dyld loads it
from its install name. One that starts with `@rpath`, as most outside the system do, is looked for beside the program,
then in `../Frameworks` from it, where an application's bundle has its own, then in `/usr/local/lib`.

The runtime has memory, output, the command line, clocks, random numbers, threads (through pthreads, each on a stack
the runtime maps), callbacks from foreign code, and fault reports there, and `std/os` has files, directories, the
environment, processes, sleeping and the CPU count. Typed libraries are dylibs ([Typed Libraries](#typed-libraries)).

### UEFI Applications

A program for `OS == .UEFI` is an application the firmware runs on its boot services, like a bootloader: a PE32+
image with the EFI application subsystem, for x86-64, AArch64 or RISC-V, named as `output_path` says, like
`BOOTX64.EFI`. Its
entry is the image's, which the firmware calls with the image's handle and the system table, in UEFI's convention;
`base`'s runtime keeps both (`runtime.uefi_system_table()`), and then:

* the context's allocator is the boot services' pool, and the logger writes to the firmware's console, as UTF-16,
  standard error to its standard error where it has one;
* the program ends with `main`'s result through the boot services' `Exit`, `EFI_SUCCESS` for 0 and `EFI_ABORTED`
  for anything else;
* there are no threads, clock or random numbers yet.

`std/os/uefi` has the firmware's other tables and protocols as they're needed, like the runtime services, whose
`ResetSystem` `uefi.reset(.Shutdown)` calls. The firmware's functions are reached through the pointers in its tables,
typed with their convention (see [directives.md](directives.md#functions)). A frame bigger than a page calls
`__chkstk`, which the compiler provides as it does for Windows, on x86-64 and AArch64 alike; on AArch64 no function
has unwind information, which Windows' code would otherwise have.
`OutputType.FlatBinary` links the same way, then keeps only the loadable bytes.

lld-link has no RISC-V, so a RISC-V application is linked by `ld.lld` as a position-independent ELF, beside the
output with `.elf` added, and the compiler makes the image from it, as edk2's `GenFw` does, then deletes it:

* each loadable segment, on pages of its own from `0x1000` up, becomes a section at the same address: `.text` if it's
  executable, `.data` if it's writable, and `.rdata` otherwise, so the firmware can protect each as the segment was;
* the image's base is 0, its headers in the first page, and `intrinsics.image_base` is where they're loaded;
* the ELF's relative relocations, the only ones it may have, become `DIR64` base relocations in `.reloc`, with their
  addends written where they apply;
* nothing else is kept, debug info included, so stack traces can't be symbolized yet.

Its code uses the LP64D ABI. edk2 is built for LP64, but the two pass integers and pointers alike, and the firmware's
interfaces pass nothing else. A frame bigger than a page needs nothing more, since there's no `__chkstk` on RISC-V and the firmware's stack
is all there already.

### Starting on Linux

A hosted Linux program's entry is called as C's `main` is, with `argc`, `argv` and `envp`, which it keeps in the
runtime's process state for `runtime.process_arguments` and `std/os`'s environment. Without the C library, its `_start`
finds them on the stack the kernel set up (`argc`, then `argv`'s pointers and a null, then `envp`'s); with it, libc
passes them.

### Entry Parameters

On a system that starts each process with handles it's given by name, rather than with command-line arguments, the
entry can take them as its parameters, and its signature says what the program needs to run:

```
main :: fn(log : Log?, storage : Channel[Storage]) -> int {
    // ...
}
```

Before `main` runs, the generated entry asks the runtime for each parameter, by its name and the name of its type
(`runtime.os_entry_grant`), which finds the handle of that name and checks its kind. A handle parameter is a 4-byte
distinct alias or struct named for a kind of handle the runtime knows, or an optional of one. An optional is `None`
when the process wasn't given the handle; a process without one it needs ends before `main` with the runtime's code
for that.

Any other parameter is a value, of any type a schema describes (not a function, a type, an `any` or a `rawptr`, nor
anything holding one):

```
main :: fn(log: Log?, pattern: string, ignore_case: bool?, limit: u64) -> int {
```

Whoever starts the program writes the values in one page it gives as the grant `arguments`: each under its
parameter's name, with its type's schema hash, as `schema.write_value` writes a value (`std/os`'s `launch` does this
for a grants struct's fields that aren't handles, and `launch_named` for values written already, by a launcher that
knows the entry only from its manifest). The entry reads each (`runtime.os_entry_value`): a value whose
schema hash isn't its parameter type's isn't taken, and it's copied to the heap, its pointers made pointers again. An
optional is `None` when there's no value for it; a required one that's missing ends the process as a missing handle
does. Elsewhere the entry takes no parameters, and one that does is an error.

### Entry Results

On the same systems `main` can give back a value instead of an exit code: any type a schema describes, and most
usefully a `Result`, whose error a launcher can show for what it is rather than as a number:

```
main :: fn(source: ReadOnlyFile, into: Dir) -> Result[Copied, CopyError] {
```

The generated entry hands the value to the runtime (`runtime.os_entry_result`), which writes it in the memory its
launcher gave as the grant `result`, if it gave one: a header (`slop_os_abi.ResultHeader`: a magic number, whether
it's an `Error`, the value's size and its type's schema hash), then the value as `schema.write_value` writes one. The
process's exit code is 1 for a `Result`'s `Error` and 0 for anything else. A launcher reads it back once the program has
ended (`std/os`'s `entry_result`) and decodes it by the entry's schema, which its type is part of.

### Linux on AArch64

`--arch=aarch64` with `--os=linux` builds the same programs for 64-bit Arm: the runtime and `std/os` make the generic
system call table's calls (`clone`, `dup3`, `ppoll` and `renameat2` where x86-64 has `fork`, `dup2`, `poll` and
`renameat`), with `svc #0`, and threads, fibers, `morestack` and linking C all work as on x86-64. Without `--cpu`, code
is for ARMv8.2-A with the LSE atomics, which every 64-bit Arm server and desktop CPU of the last several years has.
The carrier register is `x28` (see [calling_convention.md](calling_convention.md#carrier-register)). An x86-64 Linux
machine can run the programs with `qemu-user`, given the AArch64 C library for those that link it.

A freestanding AArch64 program, like a kernel, builds the same way as on x86-64, usually with
`--cpu-features=-fp-armv8,-neon` so nothing uses floating point or SIMD registers, which trap until `CPACR_EL1` enables
them, and `+strict-align` for code that runs before the MMU is on, when memory is Device memory and unaligned accesses
fault. `apps/compiler/test/freestanding_tests.py` boots one in QEMU's `virt` machine.

### Linux on RISC-V

`--arch=riscv64` with `--os=linux` builds them for 64-bit RISC-V, with the generic system call table as on AArch64
(made with `ecall`), and threads, fibers and `morestack` working as on x86-64. Without `--cpu`, code is for the
RVA23U64 profile, which includes the vector extension and the bit-manipulation ones, and the ABI is LP64D, with
floating-point values in floating-point registers. The carrier register is `s11` (see
[calling_convention.md](calling_convention.md#carrier-register)), and a frame's record is RISC-V's own, below its
frame pointer (see [Prologue Stack Check](calling_convention.md#prologue-stack-check)). An x86-64 Linux machine can run
the programs with `qemu-user`.

A freestanding RISC-V program, like a kernel, usually takes `--cpu-features=-f,-d,-zve32x,-zvl32b`, so nothing uses
floating-point or vector registers, which trap until `sstatus` enables them. Leaving out `F` or `D` makes the ABI LP64,
with floating-point values in integer registers, as code without those registers needs; `-zve32x` and `-zvl32b` leave
out every vector extension and vector length RVA23 implies. Code linked above 2 GiB, like a kernel at `0x80200000`,
takes `--code-model=medium` (RISC-V's `medany`), which reaches what it addresses relative to itself.
`apps/compiler/test/freestanding_tests.py` boots one in QEMU's `virt` machine, started by OpenSBI in supervisor mode.

### Linking C on Linux

A hosted Linux program is normally static, with no C library: the runtime makes its own system calls
(`base/runtime/linux.hsc`), it starts at a `_start` of its own, and it ends with `exit_group`. One that declares
`#foreign` functions of its own (base's don't count) links the C library instead, dynamically, which
`intrinsics.uses_c_library()` tells the runtime:

* It starts through libc: its `_start` calls `__libc_start_main` with the program's entry as `main`, as `crt1.o`'s
  would, so libc sets itself up first, and `main`'s result goes to `exit`, which flushes C's streams.
* The runtime starts threads with `pthread_create`, on the stack it maps for them, so C sets up its own state on each
  thread that may call it, and joins them with `pthread_join`.
* Each thread's carrier block is in an ELF thread-local slot, where callbacks from foreign code find it, so `.c`
  functions with a context work, as on Windows.
* It's linked against the target's own libraries, from the folder `--sysroot` names: `libc.so` (a copy of `libc.so.6`
  does), the `lib<name>.so` of each other `#library`, and the dynamic linker (`ld-linux-x86-64.so.2`,
  `ld-linux-aarch64.so.1` on AArch64, or `ld-linux-riscv64-lp64d.so.1` on RISC-V). No C runtime objects are needed.

## Typed Libraries

A typed library is a package built on its own, which programs call into without compiling it in. Its `#export`
functions are its interface, and every call to one is checked when the program starts: by name, by the schema hash of
the function's type (`std`'s `schema`, [types.md](types.md#schemas)), and by the calling convention and `Context` it was
built for, which every call passes. A library whose export changed type can't be called by a program built against the
old one: the program stops before `main`, naming the export, rather than crashing in a call.

A build package makes one with `OutputType.DynamicLibrary`, and a target calls one by listing it in `libraries`: another
target of the build by its name, or a library built elsewhere by its package's folder and its file.

```
build :: fn() {
    maths := compiler.command_line_options()
    maths.name = "maths"
    maths.root = "../maths"
    maths.target_options.output_type = .DynamicLibrary
    _ = compiler.add_target(maths)

    app := compiler.command_line_options()
    app.name = "app"
    app.root = "../app"
    runtime.array_add(&app.libraries, compiler.LinkedLibrary.{target = "maths"})
    _ = compiler.add_target(app)
}
```

The program imports the library's package as it imports any other, for its types, constants and generic functions,
which it compiles itself as ever. Only calls to the package's `#export` functions that aren't generic go through the
library, each through a slot in the program's import table, and none is inlined, so a library built again with a fix
reaches every program that calls it. Anything else of the package the program uses is compiled into the program.

* A library is position-independent, with no entry and no startup code. It refers to nothing outside itself, so its
  only relocations are relative ones. Its interface record is the global `hemera_interface`: on ELF, the library's
  entry is its address; a DLL exports it by name, and a dylib has it as a symbol. A dylib is linked without chained
  fixups, so its pointers are in its file as they were linked.
* Before `main`, `runtime.bind_libraries` loads each library the import table names, beside the program unless the name
  has a folder in it, checks every import against the library's record, and fills its slot. On Windows, Windows' own
  loader loads the DLL, and on macOS dyld loads the dylib, through `dlopen`; on Linux, where Hemera's programs have no C
  library, `base`'s runtime maps the library itself.
  Nothing is bound later, and nothing by its name alone. A library that can't be loaded, or an import that doesn't
  match, stops the program with exit code 1 and says which.
* Each process has its own copy of a library's globals, and the library's own copy of whatever of `base` it uses.
  That copy shares the program's process state (`intrinsics.process_state()`), which binding hands the library through
  its record, so what `base` keeps for the process, like the arguments or, on SlopOS, its startup block and the
  addresses it's reserved, is one for both.

`hemera --check-interface=<old> <new>` says whether one build of a library can stand in for another, from the files
alone: it can if it's built for the same calling convention and `Context` and has every export of the old one, by
name, with the same type, and it may export more. A function type's schema covers every type it reaches, so a struct
in an export's signature that changed in any way is a different type, and the check refuses it.

## Generating Everything

`--generate-all` generates every function the program's packages declare, used or not, but those that only run at
compile time (constraints, macros, and functions taking or giving a `compiler.Code`), rather than only those
reachable from its entry, so what the compiler can't generate yet shows up before anything calls it. Generic
functions are only generated for the type arguments something gives them. The compiler's tests build a program that
imports all of `std` this way, with each generic in `base` and `std` instantiated, for Windows, Linux and a target with
no operating system, so each one's `#if` code is generated too.

## Checking Secrets

`--valgrind-secrets` has `compiler.secret` and `compiler.declassify` tell Valgrind's Memcheck which values are
secrets, so running the program under it reports any branch or memory address that depends on one (see
[memory.md](memory.md#checking-the-machine-code)). It's for x86-64, and changes nothing outside Valgrind.

## Generating in Parallel

A large program's machine code is generated on several threads. LLVM simplifies the whole module first, which is
where functions are inlined into each other, wherever they are; then it's split by function into up to 8 parts,
about one for every 2,500 instructions, and each part is optimized function by function and generated into an
object file of its own, all at once, and the linker takes them all. Which part a function goes in depends only on
the program, so it builds the same every time. A small program, or an object file asked for on its own with `-c`,
is one part.

The same program builds to the same bytes every time on every target: a Windows program is linked with `/Brepro`,
so neither it nor its PDB holds the time it was linked.

## Timing a Build

`--time-phases` prints how long each phase of compiling took, on standard error, for finding what makes a build slow:

```
phase check: 53 ms
phase check kernel.elf: 34 ms
phase describe the program for the build's checks: 77 ms
phase a build check: 0 ms
phase generate kernel.elf: 82 ms
phase lower kernel.elf: 33 ms
phase   simplify the whole of kernel.elf.o: 540 ms
phase   optimize and assemble kernel.elf.o in 7 parts: 183 ms
phase optimize and assemble kernel.elf: 724 ms
phase link kernel.elf: 29 ms
```

Checking is the packages read, resolved and checked; generating makes the program's MLIR, lowering its LLVM IR, and
optimizing and assembling is LLVM's passes and machine code: for a program generated in parts, the whole module
simplified first, then the parts at once (see [Generating in Parallel](#generating-in-parallel)). A build package's
targets each have their own phases, and the time its checks take, and what describing the program to them takes, is
shown too. The linker is run directly, found beside the compiler or on the PATH: `lld-link` for PE/COFF and `ld.lld`
for ELF.

A check has `reach` where a build has `generate` (see [Checking Without Building](#checking-without-building)). Since a
build package's targets are built several at once, each target also gets a line saying when, in milliseconds since its
targets began, it started, was checked, got through the build's checks, having waited so long for its turn at them,
and was done, which shows what a build waits on:

```
timeline kernel.elf: started 0 ms, checked 3120 ms, waited 12 ms for the build's lock, through the build's checks 3870 ms, done 6950 ms
```

What a target doesn't get to, like the build's checks after an error in it, is left out. A check through `hemera
--serve` also times seeing whether the build package is as it was, freeing the targets' programs, and recording what
the build read. Each check also says what its threads spent their time on, summed over them, as `phase   parse
kernel.elf, summed over threads: 410 ms`, for finding packages, parsing, deciding `#if`s, resolving and checking, and
running compile-time code; work that waited for other work counts each time it ran. What's done once every body is
checked, while the other threads wait, is timed on its own: checking names used before an `#if` imported them, what
structs hold, and pointers to the stack, and proving again the indexes not proven at first (see Bounds Checking in
[types.md](types.md#bounds-checking)), as lines like `phase   prove again the bounds not proven at first: 120 ms`. With
the build cache (below), a program has `find program in the build cache` for working out its key, and `take program
from the build cache` when it was taken from it, or `keep program in the build cache` when it was built and kept; a
target that wasn't checked at all has `take program's build from the build cache`.

## The Build Cache

Most of building a program is optimizing and linking it, so once a program is generated, the compiler looks for it in
the build cache: outputs kept from a build of the same program before. When it's there, its outputs are copied into
place, and it isn't lowered, optimized or linked again. As the same inputs make the same bytes (see Deterministic
Output), what's copied is what building it would write. The program is still checked, run through its build's checks
and generated, so everything its compile-time code does happens as it would; only a build package's target whose
files are all as they were skips those too (see Targets as They Were, below).

A program's key is a hash of:

* its generated MLIR, locations included, which holds everything compile-time code and `#file_data` put into it, but
  for its module's name, the output's whole path, which nothing built takes in;
* the options lowering, optimizing and linking read: the target's architecture, OS, CPU and its features, code and
  relocation models, optimization level, debug info, entry and startup code, and the like, the output file's name,
  the linker named and the library folders, and its linker script's bytes;
* each library a `#library` names, by the bytes of every file in the library folders the linker could take for it
  (`lib<name>.a` or `lib<name>.so` for ELF, `<name>.lib` for PE/COFF), so a library that changed links the program
  again;
* the linker that links it, as it's found: the one named, or `ld.lld` or `lld-link` on the PATH, by its path, size
  and modification time, since two lld versions may link the same objects differently, as one that doesn't know a
  property note drops it;
* the compiler, by its executable's bytes, `base` being part of it.

So a program built into another folder takes what was kept from one built elsewhere, as a test that builds into a new
folder each time does. A change that doesn't change the generated program, like a comment, needs nothing built; one
in a package that only some targets import builds only those.

What the linker finds on its own search path, rather than in a library folder, isn't in the key: a library there that
changes without the program changing isn't seen. Neither is where a PE/COFF program's PDB is written,
which the PDB records, so a PE/COFF program with debug info is only taken for the same output path. A program whose
lowering, optimizing or linking reported anything, a warning included, isn't kept, so building it again reports it
again; nor is one fuzzed (`--fuzz`), nor one stopped short of linking.

### Targets as They Were

A build package's target goes further: once it's built, what its build used is kept too, and a later build of it
whose every file is as it was doesn't check or build it at all. What it used is:

* every file of its program's packages but `base`'s, every `.hsc` file now in those packages' folders, and which
  entries each of those folders holds, so a file added to a package builds it again;
* each file its compile-time code, its own and the build's checks run on it, read, listed or looked for through std's
  file functions (`os.read_entire_file`, `os.open`, `os.list_directory`, `os.path_kind` and the like), which tell the
  compiler as they run (`compiler.note_file`), and each `#file_data`'s file;
* what it was built from besides: the build package's own files, each package `compiler.load_package` loaded and each
  folder `compiler.subfolders` listed, what each `compiler.declares` answered (not the files it parsed), the build's
  options and settings, the files in its library folders, by name, size and modification time, the target as the
  build registered it, and the compiler.

Its key is made from the last of those, and kept with it are the others, each with its bytes' hash, and what its
compile-time code wrote through std (`os.write_entire_file`, `os.delete_file`, `os.make_directory` and the like), as it
was once the target was built. When every file is as it was, what was written is written again, the program's outputs
are copied from the cache as above, and the target counts as built, for the steps after it. A file the target wrote
before reading isn't one it read.

A target's build isn't kept, so it's checked every time, when it reported anything, as a warning, so building it again
reports it again; when its compile-time code used files some way the compiler can't follow, through a directory opened
before (`os.open_directory`, `os.working_directory` and what's done in them) or by changing the current folder; and
when its outputs weren't kept. Nothing is skipped when an index is asked for (`--index`), since checking the target is
what makes it. Compile-time code that reads files without std, or reads the clock, isn't seen to change, as with
`hemera --serve`. Each target keeps one entry, for the last way it was built.

The cache is in the user's cache folder: `%LOCALAPPDATA%\Hemera\cache` on Windows, and `$XDG_CACHE_HOME/hemera`, or
`~/.cache/hemera`, elsewhere. `--cache=folder` puts it elsewhere, and `--no-cache` builds every program afresh,
neither taking from the cache nor keeping anything in it. Each program's outputs are kept in a folder of their own,
named by its key; once a build keeps something, the cache is trimmed, the entries used longest ago removed, while it
holds more than 4 GiB. An entry is written beside where it goes and renamed into place, so builds can share a cache.

## Debug Info

`--debug` (`BackendOptions.debug_info` in a build package) gives the program debug info, so debuggers and stack traces
can name its functions and lines:

* Each Hemera function has a subprogram, and each statement a location, which become DWARF for ELF programs and
  CodeView for PE/COFF ones, which lld-link puts in a PDB next to the program. Inlined calls are described too.
* The program has a table of its functions' starts and names (`intrinsics.function_names`), so a stack trace can name
  each frame while it runs, with `runtime.function_at`. `runtime.printing_assertion_handler` does.
* With CodeView, `switch`-like branches don't use jump tables, since LLVM describes a table it has optimized away
  with a label that's never defined.
* Each local and parameter is a variable of its function, with its location and its type: base, struct, union,
  enum, pointer and array types, so a debugger shows its value. Every local has a stack slot of its own, which the
  optimizer may still move into registers; where it has, the variable's location says so, range by range. A
  tagged union is described as a struct of its tag and every variant's values, overlapping; an optional that's just
  a pointer as that pointer; an enum as its backing integer, by its name. A pointer to a struct or a union points to
  its declaration alone, which debuggers find by name, so no description refers back to itself.

A program for the `SlopOS` target, with startup code, keeps none of it: it's linked twice, with its DWARF and without,
and its debug info goes in `<name>.debug` beside it, where its name's extension is replaced, for a debugger to be
given when it needs it. The debug file is little-endian:

* `"HDBG"`, the version (a `u16`, 1) and two bytes of 0, the size of what follows (a `u64`), and the program linked
  with its DWARF: an ELF whose code and data are the program's, byte for byte.
* Then the debug table, which names each local's type as a [schema](types.md#schemas), so a debugger can show
  unions, optionals and views as Hemera values rather than as DWARF's approximations of them: `"HDBT"`, the version
  (a `u16`, 1), the schemas (a `u32` count, then each as a `u32` size and its bytes, as `schema.write` writes them),
  and the functions (a `u32` count, then each its symbol, the `DW_AT_linkage_name` its DWARF has, and its locals: a
  `u32` count, then each one's name, line (a `u32`), argument number (a `u32`, from 1, or 0 for a local that isn't a
  parameter) and schema (a `u32`, its place among the schemas)), then the named types (a `u32` count, then each its
  name and its schema's place): the types a debugger lays the runtime's memory out by, those of `runtime.CarrierBlock`,
  `runtime.Fiber`, `fiber.FiberPool` and `fiber.PoolCarrier` the program has. A name or a symbol is its length, a
  `u32`, and its bytes.

Stack traces give their frames as offsets into the program's image (`runtime.image_offset`), which are the same every
run, wherever the system loaded it. `hemera --symbolize` turns them into functions, files and lines, from the
program's PDB or DWARF, innermost first, with each call that was inlined:

```
hemera --symbolize=app.exe 0x146a 0x15bd

0x146a
    runtime.assert at <base>/runtime/assertion.hsc:38, inlined
    app.check at src/main.hsc:10, inlined
    app.main at src/main.hsc:15:4
0x15bd
    hemera_entry
```

It reads PE/COFF and 64-bit ELF programs; a macOS program's offsets can't be symbolized this way yet.

An offset is a return address, so it's looked up one byte earlier, in the call. For ELF, offsets are from the lowest
load segment, where `__ehdr_start` is in an ordinary program; a kernel that gives its frames relative to where its
image was loaded, like one moved by KASLR, matches that.

Functions are never tail calls, with or without debug info, so a frame is never left out of a stack trace by a
caller whose frame was reused (see [calling_convention.md](calling_convention.md#walking-the-stack)).

## Control-Flow Integrity

`control_flow_integrity` in `TargetOptions` (`--control-flow-integrity`) builds an ELF program for the hardware's
control-flow integrity, which its operating system turns on where the CPU has it:

| | x86-64 | AArch64 | RISC-V |
|---|---|---|---|
| Landing pads, at a function's entry where it can be reached indirectly | `endbr64` (indirect branch tracking) | `bti c` (branch target identification) | `lpad 0` (Zicfilp), which takes any label |
| Landing pads after every call | `endbr64` | `bti j` | `lpad 0`, the call aligned so it's at a 4-byte boundary |
| Return addresses | Checked by a shadow stack, which the code needs nothing for | Signed with the stack pointer at entry (`paciasp`), checked before returning (`autiasp`), and checked by the Guarded Control Stack | Pushed onto the shadow stack at entry (`sspush ra`) and checked against it before returning (`sspopchk ra`), Zicfiss |
| The ELF's `.note.gnu.property` | `IBT` and `SHSTK` | `BTI`, `PAC` and `GCS` | `CFI_LP_UNLABELED` and `CFI_SS` |

Each instruction does nothing on a CPU without its feature, so one build runs anywhere: RISC-V's are encoded in its
may-be-operations (Zimop), which RVA23 has. For QEMU 11.1, whose `sspopchk` leaves the rest of its translation block
with the wrong pc when the check passes, the RISC-V CPU feature `+branch-to-sspopchk` (in `cpu_features`, from
Hemera's LLVM patch 0011) reaches each epilogue's `sspopchk` by a branch, a taken branch an epilogue that QEMU's later
fix makes unneeded. The landing pads after calls
are for resumed fibers, whose frames the resume loop re-enters with an indirect branch to the instruction after a
call, and on AArch64 every frame keeps its frame record at the top, so the loop can sign its own return address as
the frame's prologue signed the one it replaces (calling_convention.md, Resuming); both come from Hemera's LLVM
patches. The hand-written sequences (the fiber switches, morestack, the foreign shims, and on x86-64 the entry
functions' stubs and SYSCALL's entry, which interrupt delivery and SYSCALL reach under indirect branch tracking) have
their landing pads too, and on RISC-V, whose shadow stack checks only the returns that say so, the ones that return
push their return at entry and check it before returning, as morestack's small frame in each function does (LLVM
patch 0012). Stack traces strip return addresses' authentication codes, for a 48-bit address space.

The note is the linker's to merge, keeping a feature only where every object has it. An lld that doesn't know
RISC-V's, as lld 19 doesn't, leaves it out, and the program then runs without either, as its operating system reads
the note; the lld built from Hemera's own LLVM (its `lld` target), which is beside the compiler, keeps it.

Only ELF targets: on Windows, UEFI and macOS the option does nothing.

## Target Options on the Command Line

A build package sets `TargetOptions` for each target it adds (see [Build Packages](#build-packages)). Building a
package directly, the compiler takes the target and the options freestanding programs need as flags, before or after
the package's path (`hemera --help` lists them all; `--list=os`, or `architecture`, `subarchitecture`, `vendor`,
`environment` or `object-format`, or a flag's short name like `arch`, lists the names one takes, in any case; a name
it doesn't know stops the build):

| Flag | `TargetOptions` |
|---|---|
| `--arch=x86_64` | `architecture`: `x86_64`, `aarch64` or `riscv64` |
| `--os=linux` | `os`: `win32`, `linux`, `macosx` (see [macOS Programs](#macos-programs)), `uefi`, `slopos` or `none` |
| `--vendor=apple` | The target triple's vendor: `unknown`, `apple`, `pc`, `amd` or `intel` |
| `--cpu=x86-64-v3` | `cpu`, `generic` by default |
| `--obj=elf` | The object format: `coff`, `elf` or `macho`, which follows the OS by default |
| `-O0` to `-O3` | How much it's optimized: `-O2` by default, `-O0` as little as can be |
| `--os=none` | `os = .None`, which also makes the output ELF |
| `--no-startup-code` | `startup_code = false` |
| `--entry=name` | The entry function, `main` by default |
| `--no-red-zone` | `red_zone = false` |
| `--address-zero-is-memory` | `address_zero_is_memory = true`, for targets where address 0 is memory (docs/types.md, Pointers) |
| `--control-flow-integrity` | `control_flow_integrity = true` (Control-Flow Integrity, below) |
| `--stack-check=trap` | `stack_check_failure = .Trap`; `off`, the default, leaves the check out until hosted startup code sets up a carrier block |
| `--code-model=kernel` | `code_model`: `default`, `small`, `kernel`, `medium` or `large` |
| `--relocation-model=static` | `relocation_model`: `static`, or `pic`, the default |
| `--cpu-features=...` | `cpu_features` |
| `--linker-script=path` | `linker_script` |
| `--sysroot=path` | The target's own libraries, for a Linux program that links C (see [Linking C on Linux](#linking-c-on-linux)) or a macOS program; a build package's targets link from it too |

A kernel loaded by a bootloader, with SIMD left off since the bootloader may not enable it:

```
hemera --os=none --no-startup-code --entry=kernel_entry --no-red-zone --stack-check=trap \
    --cpu-features=-mmx,-sse,-sse2,-avx,-avx2,+soft-float --linker-script=kernel.ld --output=kernel.elf kernel
```

A function that starts without a context has no stack check, since there's no carrier block yet when it starts, so
the functions it calls aren't inlined into it, which keeps their checks.
