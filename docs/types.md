# Types

Hemera has quite a few built-in primitive types.

```
// Boolean types
b8 b16 b32 b64 bool

// Integers
i8 i16 i32 i64 i128 int // Signed
u8 u16 u32 u64 u128 uint uintptr usize // Unsigned

// Floating point numbers
f16 f32 f64

// Complex numbers
c32 c64 c128

// Quaternions
q64 q128 q256

// Endian specific integers
i16be i32be i64be i128be u16be u32be u64be u128be // big endian
i16le i32le i64le i128le u16le u32le u64le u128le // little endian

// Endian specific floating point numbers
f16be f32be f64be // big endian
f16le f32le f64le // little endian

// Strings
string cstring

// Pointers
ptr rawptr
relptr8 relptr16 relptr32 relptr64

// Type related
any type
```

More details:

| Type     | Description                                                                                                                                  |
|----------|----------------------------------------------------------------------------------------------------------------------------------------------|
| any      | References a data type, includes a pointer and its type                                                                                      |
| b8       | 8-bit boolean                                                                                                                                |
| b16      | 16-bit boolean                                                                                                                               |
| b32      | 32-bit boolean                                                                                                                               |
| b64      | 64-bit boolean                                                                                                                               |
| bool     | Boolean value (true or false), equivalent to b8                                                                                              |
| c32      | 32-bit complex number, composed of 2 f16 values                                                                                              |
| c64      | 64-bit complex number, composed of 2 f32 values                                                                                              |
| c128     | 128-bit complex number, composed of 2 f64 values                                                                                             |
| char     | One byte of utf-8 text (a code unit)                                                                                                         |
| cstring  | C-style null-terminated string                                                                                                               |
| f16      | 16-bit (half-precision) IEEE-754 floating point number                                                                                       |
| f16be    | 16-bit (half-precision) IEEE-754 floating point number, big endian                                                                           |
| f16le    | 16-bit (half-precision) IEEE-754 floating point number, little endian                                                                        |
| f32      | 32-bit (single-precision) IEEE-754 floating point number                                                                                     |
| f32be    | 32-bit (single-precision) IEEE-754 floating point number, big endian                                                                         |
| f32le    | 32-bit (single-precision) IEEE-754 floating point number, little endian                                                                      |
| f64      | 64-bit (double-precision) IEEE-754 floating point number                                                                                     |
| f64be    | 64-bit (double-precision) IEEE-754 floating point number, big endian                                                                         |
| f64le    | 64-bit (double-precision) IEEE-754 floating point number, little endian                                                                      |
| i8       | 8-bit signed integer                                                                                                                         |
| i16      | 16-bit signed integer                                                                                                                        |
| i16be    | 16-bit signed integer, big endian                                                                                                            |
| i16le    | 16-bit signed integer, little endian                                                                                                         |
| i32      | 32-bit signed integer                                                                                                                        |
| i32be    | 32-bit signed integer, big endian                                                                                                            |
| i32le    | 32-bit signed integer, little endian                                                                                                         |
| i64      | 64-bit signed integer                                                                                                                        |
| i64be    | 64-bit signed integer, big endian                                                                                                            |
| i64le    | 64-bit signed integer, little endian                                                                                                         |
| i128     | 128-bit signed integer                                                                                                                       |
| i128be   | 128-bit signed integer, big endian                                                                                                           |
| i128le   | 128-bit signed integer, little endian                                                                                                        |
| int      | Signed integer that is the standard size of a register on the system, guaranteed that size_of(int) >= size_of(uintptr). Same size as uint.   |
| ptr      | A typed pointer                                                                                                                              |
| q64      | 64-bit quaternion, composed of 4 f16 values                                                                                                  |
| q128     | 128-bit quaternion, composed of 4 f32 values                                                                                                 |
| q256     | 256-bit quaternion, composed of 4 f64 values                                                                                                 |
| rawptr   | Pointer to an arbitrary type, equivalent to C's const void *; `mut rawptr` is C's void *                                                      |
| relptr8  | 8-bit pointer which points relative to its own address                                                                                       |
| relptr16 | 16-bit pointer which points relative to its own address                                                                                      |
| relptr32 | 32-bit pointer which points relative to its own address                                                                                      |
| relptr64 | 64-bit pointer which points relative to its own address                                                                                      |
| string   | String that includes a length, not null-terminated, in utf-8                                                                                 |
| type     | Information about a type                                                                                                                     |
| u8       | 8-bit unsigned integer                                                                                                                       |
| u16      | 16-bit unsigned integer                                                                                                                      |
| u16be    | 16-bit unsigned integer, big endian                                                                                                          |
| u16le    | 16-bit unsigned integer, little endian                                                                                                       |
| u32      | 32-bit unsigned integer                                                                                                                      |
| u32be    | 32-bit unsigned integer, big endian                                                                                                          |
| u32le    | 32-bit unsigned integer, little endian                                                                                                       |
| u64      | 64-bit unsigned integer                                                                                                                      |
| u64be    | 64-bit unsigned integer, big endian                                                                                                          |
| u64le    | 64-bit unsigned integer, little endian                                                                                                       |
| u128     | 128-bit unsigned integer                                                                                                                     |
| u128be   | 128-bit unsigned integer, big endian                                                                                                         |
| u128le   | 128-bit unsigned integer, little endian                                                                                                      |
| uint     | Unsigned integer that is the standard size of a register on the system, guaranteed that size_of(uint) >= size_of(uintptr). Same size as int. |
| uintptr  | Unsigned integer that is large enough to hold the bit pattern of any pointer, the same size as a standard pointer on that system.            |
| usize    | Unsigned integer that is the same size as uintptr, used for sizes and counts.                                                                |

## Any

The `any` type is a combination of a type and raw pointer, in the fields `data: rawptr` and `type: type`.
`type_info_of(value.type)` describes what `data` points to.
Any other type can be implicitly cast to an `any`, including stack variables and parameters.
Converting a value to an `any` copies it into the current stack frame, and `data` points at the copy,
so an `any` can't outlive the frame that made it, which the compiler checks,
see [memory.md](memory.md#pointers-to-the-stack).

## Type Values and Type Information

A type can be used as a value of type `type`: `t : type = int`, `type_of(x)`, or an `any`'s `type`.
Two type values are equal when they're the same type, so `value.type == int` checks what an `any` holds.
A plain alias is the type it names; a distinct alias is a type of its own.

`type_of(x)` is `x`'s type as the compiler knows it, without evaluating `x`: for an `any`, that's `any`, not what it
holds. Since it's known at compile time, it's a type the way the type's name is, so it can be given to a compile-time
parameter, as in `size_of(type_of(x))` or `launch(type_of(program.main), ...)`, and a function named in it isn't made
part of the program for it.

```
describe :: fn(value : any) -> string {
    if value.type == string {
        return "text"
    }
    info :: type_info_of(value.type)
    if info.variant == .ENUM {
        return "an enum"
    }
    return "something else"
}
```

At run time, a type value is the address of a read-only description of the type, which
`type_info_of` returns as a `ptr[compiler.TypeInfo]` (`base/compiler/types.hsc`). Its `variant` says
which struct describes the type in full, to cast it to: `TypeInfoEnum` has an enum's member names and
values, `TypeInfoStruct` its members with their types and offsets, `TypeInfoUnion` its variants, and so
on. A type gets a description when a program uses it as a value or puts a value of it in an `any`,
along with every type that description refers to.

`size_of` takes a type value too, and gives the size its description holds: `size_of(value.type)` is how many bytes an
`any`'s `data` points to, and in a `#constraint`, whose `T` is a type value, `size_of(T)` is the size of the type it's
checking. `align_of` and `offset_of` take only a type written as one, since only a struct's description holds its
alignment.

`int`, `uint`, `usize` and `uintptr` are described like the fixed-size integers they're laid out as;
comparing type values tells them apart.

### Schemas

`std`'s `schema` package writes a type's description as bytes that are the same in every build, every program and on
every host (`schema.write`), and names the type by their BLAKE3-256 hash (`schema.hash`). It's how a value's type can be
named outside the program, by something that reads the value later or elsewhere. The same code runs in `#run` and at
run time, so a hash worked out when compiling matches one worked out while running.

```
POINT_SCHEMA :: #run schema.hash(type_info_of(Point))

matches :: fn(value : any) -> bool {
    return schema.hash(type_info_of(value.type)) == POINT_SCHEMA
}
```

A schema covers a value's layout and its names: each type's kind and size, the names of structs, unions, enums and
distinct aliases, their members, variants and enum values in order, with their offsets, and the types they hold. It
doesn't cover where a type was declared or its documentation. So two types laid out alike under the same names have
the same schema, and changing a name, a member's order or a member's type changes it. A plain alias has the schema of
the type it names; a distinct alias has its own. `int` has the same schema as `i64`, as it's laid out the same way.

The bytes start with `HSCH` and the format's version, then the number of types, then each type, the one described
first. Each type refers to the others by their place among them, counted in the order they're first reached, so a type
that refers to itself is described once.

`schema.write_value` writes a value for something that reads it elsewhere with its schema: its bytes in its own
layout, then what it points to after it, each pointer replaced by the distance from the value's start to what it
pointed to, or 0 for null. A string's bytes, an array view's or a dynamic array's elements, and what a pointer points
to are followed; a `rawptr`, a function, a type value, an `any`, and a `#union` struct holding pointers are written as
0, so nothing written says where anything was in the writer's memory.

`schema.read_value[T]` reads such a value back, as another program's is read: the bytes are copied, each distance made
a pointer into the copy again, and anything a writer couldn't have written refused, so the value can't point outside
the copy. What the writer writes as 0 is read as 0, whatever the bytes say.

`schema.render` reads values written so back as text, by their schemas, the way a format string writes them where
they were: it takes a format string and each argument's schema and value, and gives what `log_info` would have
written. A pointer comes back as `<pointer>`, its address gone.

`schema.parse` reads a schema's bytes back into its types, for code that meets a type only as it runs: each type's
kind, size and name, its members, parameters, enum members, union variants or array dimensions, and the places among
the types it refers to; `schema.try_parse` does the same, giving back OutOfMemory rather than ending the program
without the memory. `schema.hash_rooted` gives the hash of any one of them as `schema.hash` would, so a value can be
written for a reader that checks it.

## Arrays

There are a few types of arrays.

### Static Arrays

Static arrays have a fixed size. They are accessed using `[]` subscript syntax.

```
a : int[5] // Array of 5 ints
b : f64[2] // Array of 2 f64s
c : i8[10][5] // 2D array of i8s
```

A count is any compile-time constant, like `int[CAPACITY * 2]` or `int[#run fib(5)]`, and an array type with several
dimensions is a type wherever a value can be one too: `size_of(i8[10][5])` is 50.

Arrays know their size, and you can access it with `array.count`.

An array literal is the element type, followed by `.[]` holding the elements. Its type is a static array of that many
elements, so it can be used anywhere a static array can, including as an array view.

```
d :: int.[1, 2, 3] // int[3]
e : f64[2] : f64.[0.5, 1.5]
f : int[] : int.[4, 5, 6] // A view over an array on the stack
```

When the elements are arrays themselves, the element type names their dimensions as a type does, so a table of rows is
an array literal of array literals. A count in brackets is a dimension, a number, a named constant or a `#run`, unless
the type before it is a generic, whose arguments the brackets give.

```
ROW_LENGTH :: 3
rows :: u8[ROW_LENGTH].[u8.[1, 2, 3], u8.[4, 5, 6]] // u8[2][3]: two rows of three
cube :: int[2][2].[int[2].[int.[1, 2], int.[3, 4]]] // int[1][2][2]
```

So the brackets never give the literal's own count: that's how many elements it holds. To check a table has as many
as something else, assert it, as `#assert colors.count == COLOR_COUNT`, or give the declaration its type, as
`colors : Color[COLOR_COUNT] : Color.[...]`.

Elements that may be null are written with their optional type, as `ptr[Window]?.[find("A"), find("B")]`. Where a
static array's type is known, `.{}` is one of it with every element zero, as it is for a struct: `flags = .{}` clears
`flags : bool[16]`.

### Arrays as Vectors

A fixed array of numbers is the vector of graphics and geometry: any length, laid out as its elements with their own
alignment, so it matches C's structs, vertex formats and Vulkan's. Arithmetic works on it element by element, and its
first four elements have letters. `vector[T, n]` (see [Vectors](#vectors)) stays the type whose lanes are the CPU's
vector registers.

```
position : f32[3] = f32.[1, 2, 3]
velocity := f32.[0.5, 0, -1]
next := position + velocity * 0.016 // element by element; a number goes with every element
colour : f32[4] = f32.[1, 0.5, 0, 1]
rgb := colour.rgb // an f32[3]
flipped := position.zyx
position.y = 10 // one element, as position[1]
colour.rg = 0.25, 0.75 // several, as a multiple assignment
```

* **Operators:** `+ - * /` work element by element on two arrays of the same type, or an array and a number of its
  element type, on either side, which goes with every element; `%` and `%%` too, on integers. Unary `-` negates each
  element. `+=` and the rest do the same in place. The elements are numbers of the target's byte order: integers,
  floats, complex numbers or quaternions. Integer division by an element of 0 ends the program, as a single division does (see
  [Arithmetic operators](operators.md#arithmetic-operators)).
* **Comparison** stays whole: `==` and `!=` compare every element (see [Equality](#equality)), and `<` and the others
  don't apply; lane-by-lane comparisons are what `vector` is for.
* **Distinct aliases keep their own arithmetic:** with `Point3 :: distinct alias f32[3]`, `Point3 + Point3` is a
  `Point3`, and mixing it with an `f32[3]` or another alias needs a cast, so a library can say what its kinds of array
  mean.
* **Swizzles:** an array of 1 to 4 elements has `x y z w` and `r g b a` for them, in order, the two sets not mixed and
  only as many as it has: an `f32[3]` has no `w`. One letter is that element, which can be assigned and pointed to as
  `a[i]` can. Several make a new array of those elements, in that order, and can repeat: `v.xxy` is an `f32[3]`.
* **Assigning through a swizzle** with no letter repeated, on a variable array, assigns its elements as a multiple
  assignment does (see [operators.md](operators.md#assignment-operators)): `v.xy = ...` is `v.x, v.y = ...`. The right
  side is an array of the swizzle's type, which goes element by element; as many values as letters, or a call giving
  that many; or one value for every element. Everything on the right is worked out before anything is stored, so
  `v.xy = v.yx` swaps them. `+=` and the others work the same way. A swizzle of several letters isn't a place, so `&`
  doesn't take it, and one with a repeated letter is a value only.
* A quaternion's `xyz` is an array of three, so `q.xyz * 2` is arithmetic like any other.

### Dynamic Arrays

Dynamic arrays are resizable, allocating more memory as needed. It behaves
similarly to the C++ `std::vector`, but using the current context's allocator.

```
a : int[..] // Dynamic array of ints
b : string[..] // Dynamic array of strings
```

Dynamic arrays know their size, and also have a capacity that can be accessed with `array.capacity`.

An array starts empty, with no memory and no allocator. The first time it needs memory it takes the context's
allocator, and keeps it, so every block it uses comes from and goes back to that one, even if it's changed later
where the context's allocator is another. It grows by doubling, from 4 elements. Running out of memory calls
`context.assertion_handler`, like `new`.

The functions for them are in `runtime` (`base/runtime/array.hsc`). Those that change an array take a pointer to it,
and those that only read one take a view:

```
names : string[..]
defer runtime.array_free(&names)
runtime.array_add(&names, "first")
runtime.array_add(&names, "second")
last :: runtime.pop(&names) // "second"
```

| Function | What it does |
|---|---|
| `array_add(&array, value)` | Adds `value` at the end, growing the array if it's full |
| `array_copy(source, &target)` | Adds each of a view's elements at the end, in order |
| `array_reserve(&array, capacity)` | Makes room for at least `capacity` elements |
| `array_remove(&array, position)` | Removes an element, moving the later ones down, so the order is kept |
| `array_remove_fast(&array, position)` | Removes an element by moving the last one into its place |
| `pop(&array)`, `peek(view)` | Removes and gives back, or just gives back, the last element |
| `array_find(view, value)` | Where `value` first is, comparing with `==`, or none |
| `array_reset(&array)` | Empties it, keeping its memory |
| `array_free(&array)` | Gives its memory back, leaving it empty |

Removing past the end, or popping or peeking at an empty array, calls `context.assertion_handler`. What's added is
kept beyond the call, so `value` is `#escaping`, and `array_copy`'s elements are checked the same way (see
[memory.md](memory.md#escaping-parameters)).

### Array Views

Array views represent a view into data stored in an array, or a subsection of one.

```
a : int[]
```

Both static and dynamic arrays will be auto-cast to array views if
provided to a function with an array view parameter. A view refers to the array's own elements, not a copy of
them.

A view only reads its elements. One that can change them is written `mut T[]`, and changing an element through it
changes the array:

```
clear :: fn(values : mut int[]) {
    for &value in values {
        value^ = 0
    }
}

numbers : int[4]
clear(numbers) // numbers can be changed here, so it can be a mut int[]
```

A `mut T[]` can be given where a `T[]` is wanted, never the other way. An array becomes a `mut T[]` only where it
can be changed itself (see [Mutability](#mutability)), so a parameter's copy of an array, or a constant, can't.
Part of a view, like `values[1..<3]`, can change its elements if the view can.

Arrays on the stack (including fields of structs on the stack) can be passed to functions as,
or cast to, array views. Such a view can't outlive the array, which the compiler checks,
see [memory.md](memory.md#pointers-to-the-stack).

A view of memory that didn't come from a Hemera array, like a table a bootloader or a device wrote, comes from the
builtin `view_of(data: ptr[T], count: usize) -> T[]`: `count` elements of `T` starting at `data`, so
`count × size_of(T)` bytes. `string_of(data: ptr[u8], count: usize) -> string` does the same for text. Neither is
checked, like a cast to a pointer: the caller makes sure the elements are there for as long as the view is used. From a
`ptr[mut T]`, it's a `mut T[]`.

`string_bytes(text: string) -> u8[]` goes the other way: a string's bytes, as a view of the same memory, for code that
works with bytes, without reading the string's `data` as a `rawptr`. The view lasts as long as the string's memory
does, which the compiler checks the same way.

```
regions :: view_of(cast[ptr[MemoryRegion]](address), count)
```

The range operators can be used to grab a view from indexes in an array.

```
a : int[10]
b : int[] : a // Works fine, view over the whole array
c : int[] : a[2..<5] // View over the indices 2, 3, and 4 (as it excludes 5)
d : int[] : a[2..=4] // View over the indices 2, 3, and 4 (as it includes 4)

e : int[] : a[5..] // View over the index 5, and everything after
e2 : int[] : a[5..<a.count] // Equivalent to e

f : int[] : a[..<5] // View over everything up to index 5, exclusive
f2 : int[] : a[0..<5] // Equivalent to f

g : int[] : a[..=5] // View over everything up to index 5, inclusive
g2 : int[] : a[0..=5] // Equivalent to g
```

### Bounds Checking

When directly indexing into arrays and strings, the index must be proven to be within the bounds, at compile
time. There's no check at run time, so an index the compiler can't prove is an error (E4031).

```
foo :: fn(resizable: i8[..], view: i8[], fixed: i8[5], unknown: usize) {
    known : usize = 4
    over :: 5
    result : i8

    // invalid
    // result = resizable[known] // Didn't check the bounds
    // result = resizable[unknown] // Unknown bounds, and didn't check
    // result = fixed[over] // Provably outside the bounds

    // fine
    if known < resizable.count { // don't know the count
        result = resizable[known] // Checked the bounds
    }
    result = fixed[known] // Provably in bounds
    if unknown >= fixed.count {
        return
    }
    result = fixed[unknown] // Can't reach here if it would go out of bounds

    // All automatically fine, loops know the bounds
    for i in resizable {
        print(i)
    }
    for i, index in view {
        print(view[index])
    }
    for i in fixed {
        print(i)
    }
}
```

When providing bounds for slices, they must not extend outside the bounds of the array, or it is a compile-time error:
the start must be at least 0 and at most the end, and the end at most the count.

```
foo :: fn(resizable : i8[..], fixed : i8[10]) {
    result : i8[]
    a :: 2
    b :: 5

    /*
     * invalid
     * result = resizable[2..<5] // Don't know the size
     */

    // fine
    result = resizable[0..<resizable.count] // But same as result = resizable
    result = fixed[2..<5] // Known to be in bounds
    result = fixed[a..=b] // Known to be in bounds

    if a <= b && b <= resizable.count {
        result = resizable[a..<b] // We checked that it's fine
    }
}
```

#### What's Proven

Each function is checked on its own. What the compiler knows at each point is how integers compare: locals, the
counts of local arrays, views and strings, fields reached from locals (`text.count`, `parser.input.count`), including
through an element at a constant or a local's index (`names[2].count`, `items[i].count`), and constants: a literal, or
a constant worked out from literals, casts, arithmetic, a type's size, `#run` and other constants, another package's too
(`PC : usize : cast[usize](abi.REGISTER_PC)`). What's known
about an element's fields is forgotten when its index changes, as well as when the array or memory does. It learns from:

* definitions and assignments: after `j := i + 1`, `j` is one more than `i`, and `i += 1` moves what's known about `i`
* stores to an integer field: `ring.count -= 1` moves what's known about `ring.count`, and `ring.count = 3` (a constant
  or a local) sets it, while what's known about other paths through pointers is forgotten, since they may be the same memory
* conditions, through `&&`, `||` and `!`, in the branch they lead to, and after an `if` whose other branch doesn't
  continue (`return`, `break`, a `#never_returns` call)
* `for` loops over a range or over elements, whose index is in bounds, and the condition of a `while`
* `runtime.assert(condition)`, which ends the program when the condition is false, so after it the condition holds
* types: an unsigned value is at least 0, a `u32` at most 2^32 - 1, an enum value at most its largest member's,
  `x & 15` at most 15 and `x % n` less than `n`. `%` is truncated, so of a signed value that may be negative it may be
  negative too; `x %% 16`, floored, is from 0 to 15 whatever `x` is
* arithmetic on what's bounded: a bounded value times a constant, either way around, like `4 * i` and
  `(round % 10) * 16`, and that plus a constant or another bounded value, like `4 * i + 3` and `16 * b + 4 * j + k`,
  as long as it isn't negative (a loop's name from 0 isn't, even when it's signed)
* a difference compared with a constant, like `data.count - at >= 16`, which says `at + 16 <= data.count`, once `at` is
  known to be at most `data.count` (and, if signed, at least 0), so the difference can't wrap
* a sum of two values compared as it is, like `if at + i < into.count { into[at + i] = 1 }`: what's known of the sum,
  wrapped or not, holds for an index that's the same sum, until either value changes
* the count of a fixed array through a pointer, like `p.count` with `p` a `ptr[u8[8]]`, which is the constant 8
* an `if` expression's integer value, what each branch gives, so `n :: if want < text.count { want } else { text.count }`
  is at most `text.count`, and `text[0..<n]` is in bounds
* base's `min`, `max` and `clamp` of integers, as the `if` each stands for, so `buffer[min(n, buffer.count - 1)]` is in
  bounds and `min(x, LIMIT)` keeps a field `#at_most(LIMIT)`; a package's own function of one of those names isn't
  known to do what base's does
* a store into one field of what a local reaches, like `named.name[i] = byte`, keeps what's known of its other fields,
  like `named.count`, when their bytes are apart (not a `#union`'s), at whatever index it's proven within, unless the
  other field is read on through a pointer, like `node.next.used`, which may lead back to what's stored; and a store
  into a local's own field or fixed array, through no pointer, with its address never taken, keeps what's known of
  memory elsewhere
* a difference that can't wrap, `a - b` with `b` known to be at least 0 and at most `a`, which is from 0 to `a`, like
  what's left of a queue once its first `b` are taken
* an integer read through a pointer, like `most^`, which is a path of its own, as a field is
* what a function's integer result is at every return, once every body's checked: at most a constant, and at most the
  count of an array it's given or the value of an integer it's given, as its parameters were on entry, so
  `field.count = copy_into(&field.bytes, text)` is known to be at most the buffer's count when `copy_into`'s every
  return is
* what a function's view, dynamic array or string result's count is at every return, once every body's checked: at
  least and at most a constant, or exactly the value of an integer it's given or the count of an array it's given, as
  its parameters were on entry. So after `head := first(items, 3)`, where every return of `first` is `items[0..<n]`,
  `head[2]` is in bounds, and a slice `items[at..<at + 4]` has the count 4
* base's array functions, by what each does to a dynamic array's count: after `array_add` or `array_insert` it's one
  more than before, after `array_remove` or `array_remove_fast` one less, after `array_reset` or `array_free` 0, after
  `array_resize(&a, n)` `n`, and after `array_reserve` what it was. So `at :: list.count; array_add(&list, x)` leaves
  `list[at]` in bounds. A package's own function of one of those names isn't known to do this, beyond what its body
  leaves (below)
* what a function leaves in memory it's given, once every body's checked: each count, and each integer field, that it
  writes through a pointer parameter, in place from what that points to, as it is at every return: at least and at
  most a constant, from one constant to another more than an integer parameter's value on entry, or than its own value
  on entry. A call then knows that of what it gave: with `grow_to :: fn[T](array : ptr[mut T[..]], count : usize)`
  ending in `array_resize(array, count)`, `grow_to(&buffers.normals, n)` leaves `buffers.normals.count` equal to `n`,
  and a function that only calls `array_add` on a list it's given leaves the list's count one more than it was. A
  function that calls itself, or another that calls it back, leaves nothing known, and so does one with a `defer` or
  that returns through `?` or `or_return`
* a guard: a function giving a bool, an optional or a result that succeeds, `true`, Some or Ok, only on a path where a
  bool parameter was true on entry, like `testing.expect` and `testing.require`. Where a call to one has succeeded, in
  the branch of `if expect(t, i < n, "")` or after `require(t, i < n, "")?`, what was given for that parameter holds
  as a condition would. A bool local or parameter is a condition of its own, true in one branch and false in the other
* bitwise operators on values from 0 to a bound: `a & b` is at most the smaller bound, or the one bound when only one
  is known, and `a | b` and `a ~ b` are at most every bit up to the larger bound's highest, so `h ~ (h >> 4)` of a byte
  is at most 255. `>>` and `>>>` of a value at least 0 shift its bound alike
* a float converted to an integer, which saturates at the type's ends and makes NaN 0, towards 0: from base's
  `clamp(x, low, high)` or `min(x, high)` with literal bounds, it's at most `high`, and from `clamp` with a `low`
  above -1, or into an unsigned type, at least 0, so `table[cast[usize](clamp(x, 0.0, 255.0))]` is in bounds for a
  table of 256
* `min` is at most each value it's given, and `max` at least each, even beside a value that isn't known, like
  `min(frames * size, there)`
* what a fact said of other values through one that's forgotten: `left <= queue.count` and `queue.count <= 64`, with
  `queue.count` forgotten across a call, still leave `left <= 64`

A loop keeps what holds every time around it: a counter that only goes down keeps its upper bound, and one that's
kept below a count keeps that, a fixed array's constant count too: a bound that keeps loosening is tried at the
constants the function compares against, so `if n < shown.count { shown[n] = byte; n += 1 }` keeps `n` at most
`shown.count`. A range's end is worked out once, so a loop over `0..<list.count` keeps its index below the count it
began with, and knows the count's still that until the body changes it.

Integers wrap, so `x + 1` is only known to be one more than `x` when `x` is already known to be below something, like
a count. `if offset + 4 <= bytes.count` proves nothing about `offset`, since a huge `offset` wraps around;
`if offset < bytes.count && offset + 4 <= bytes.count` does.

#### What Isn't

* What other functions do, beyond what their results are and what they leave in memory they're given (above), and
  what they may write (What a Call Keeps, below). What a call leaves elsewhere, like in a global or through a pointer
  held in what it's given, a relation between two counts it leaves beyond their constants and parameters, or a
  relation between a result and anything but what it's given, is unknown to the caller: check it, or state it with
  `runtime.assert`, which documents the contract and checks it at run time.
* Memory reached through a pointer, after anything that may write it: a store through a pointer of a type that may be
  the same memory, or a call that may write it (What a Call Keeps, below).
* Relations between more than two values that aren't bounded by constants, like `i + j < n`, beyond a sum compared and
  indexed as it is, or products of two variables. Compute the index into a
  local and compare that, or loop with an index that counts the way the code needs.
* Invariants of a data structure, like a struct's array having one entry per frame, beyond a field's bound (below).
  Compare against the array's own count, rather than a field that's meant to equal it.

When an index or a slice isn't proven after a call forgot what was known of it, its count, or one of its ends, the
error names that call, the last on the way there that did, on any path:

```
reserve(list, 4)
list.vertices[list.written] = vertex // E4031 ...; what was known of the index and the count was forgotten by
                                     // the call to reserve on line 18, which may write them
```

A call forgets what it may write (What a Call Keeps, below), keeping only what it leaves (What's Proven, above), so
the fix is to check again after it, or to have what the call leaves prove it.

#### What a Call Keeps

A store or a call forgets only what it may write, by type. A store writes what its last step names: a field of a
struct type, a dynamic array's, view's or string's `count`, `data`, `capacity` or `allocator`, an element of a type,
or, through a pointer or into a global, a whole value of the pointer's type, wherever one is. A call writes what the
stores in its body write, and what the functions it calls do, worked out once every body is checked; so a function
proven only with it is proven then, as pointers into the stack are, after compile-time code has run.

What it may write is forgotten wherever it's read from: `items[i].used`, through a pointer, is forgotten by a store to
any `Item`'s `used`, or to a whole `Item`, and kept across one to a `Pane`'s `hidden`. The count of `g.windows` is
kept across `g.windows[at] = window`, which writes an element, and across a call that writes only fields of another
type. A local's own value, with its address never taken, isn't memory any of them reach.

What a call writes through a pointer it's given is written where the caller's pointer points. A store in its body
through a pointer parameter, in place from what that points to, like `array.count` or `buffers.normals`, and a call
that's given such a pointer or `&` of such a place, write there; so `grow_to(&buffers.lengths, n)` writes only
`buffers.lengths` of what `buffers` reaches, and what's known of `buffers.normals.count` is kept, as it would be across
a store to `buffers.lengths`. Anything else read through another pointer, which may be the same memory, is forgotten
by type as before, as is what the call writes when it's given any other pointer. A local defined as a pointer
parameter, through casts or a call to a function whose body only returns one it's given, like runtime's
`resizable(array)`, is that pointer, as long as neither has its address taken.

This trusts types, as the rest of the language does:

* Values of types of the same size and kind may be the same memory: every integer, float, enum and pointer of 8 bytes
  is one kind, so a store through a `ptr[mut usize]` forgets what's known of any 8-byte value through a pointer, a
  count included.
* Every view's, dynamic array's and string's header is one kind, with runtime's `ResizableArray`, `ArrayView` and
  `StringView`, so `runtime.resizable(&list).count = 0` forgets what's known of every such count.
* A `#union`'s members are the same bytes: a store into one writes all of them.
* A pointer cast from a `rawptr` to an unrelated type, and memory written as bytes, like `mem_copy` into a `u8` buffer
  that holds a struct, write what their own type says. An intrinsic given a `mut rawptr` writes what the argument's type
  was before the cast, or for a view's, dynamic array's or string's `data`, its elements. One given `&` of a member,
  like `interlocked_exchange_add_u64(&counter.calls, 1)`, writes what a store to that member would.

A call through a function value writes what any function that may be that value writes: each function named as a value
of its type anywhere in the program, rather than called where it's named, like `widen` in `handle(&pane, widen)` or
`heap_function` in `Allocator.{heap_function, null}`, in a function, a constant or a field's default. So a call through
a `Handler` that only `widen` is ever given as forgets only what `widen` may write. It writes anything when a value of
its type may come from outside what's checked:

* a cast makes one, or a struct, array or union with one in it, from a `rawptr` or another type, unless what's cast has
  one of that type in the same place, as `bit_cast[Visit](found)` of a `Visit?` does;
* a function without a checked body, a foreign one or one of the compiler's, gives one, or is given a pointer through
  which it may store one, like a struct of callbacks it fills in; an intrinsic only gives what its result holds in
  place, like a `bit_cast`'s. A generic's instance for a constrained generic's own type parameters, like
  `free_array[K]` in a body checked before any instance (Checked Bodies), isn't one: it never runs, and the instances
  that do have bodies of their own;
* or no function is named as one, so the value can't be known.

A call to a foreign function writes anything it may reach, and so forgets everything through pointers, unless it's
marked `#writes_nothing` ([directives.md](directives.md#writes_nothing)): it's then trusted to write no memory the
program holds values in. A function with a body marked so is trusted the same way, over what its body is worked out to
write. A call to an intrinsic that switches fibers or orders memory between threads writes anything too.

Base's allocators store their blocks' headers as structs of their own, like `runtime.AlignedBlockHeader`, rather than
through a `ptr[mut usize]`, which may be any 8-byte value, a count among them. On Windows and macOS they call the
system's heap or page functions, which are marked `#writes_nothing`; on Linux they map and unmap pages with system calls
in functions of their own that are marked so. A call through `Allocator.function`, as base's `array_add` and the like
make, writes only the allocators' own headers and the bytes of the blocks they give, and a dynamic array's header and
elements: what's known of an `int[8]` and its `usize` index in a struct is kept across `array_add(&shelf.panes, pane)`,
while an array of 8-byte elements, like pointers, writes 8-byte values, which may be the index. Where the heap calls the
firmware through its table, as on UEFI, the allocator may write anything, and so may such a call. An allocator of a
program's own that writes anything, by storing through a `ptr[mut usize]` or calling a foreign function that isn't
marked, makes every call through `Allocator.function` write anything, once it's named as one. Base's array functions
still say what they leave the count (What's Proven, above).

A function whose body has an error is taken to write nothing, and an index that may only need what it gives isn't
reported until the error's gone: so a mistake in one function is reported there, and not at each index near a call.

#### Bounded Fields

A struct's integer field can say what it's at most, with `#at_most` after its name: a fixed array field's count, or a
constant. Every store to it, and every struct literal that gives it, is proven to keep it (E4048 when it isn't), and
then wherever it's read it's known, through pointers and after calls, as the count beside an array usually is:

```
Name :: struct {
    bytes : u8[32],
    count #at_most(bytes.count) : usize,
}

text :: fn(name : ptr[Name]) -> u8[] {
    return name.bytes[0..<name.count] // in bounds: count is at most 32
}

add :: fn(name : ptr[mut Name], byte : u8) {
    if name.count < name.bytes.count {
        name.bytes[name.count] = byte
        name.count += 1 // proven at most 32
    }
}
```

* What bounds it can't change: a fixed array's count, or a constant at least 0. A view's or a dynamic array's count can
  shrink, so it can't bound a field (E4014), nor can a field have a default past its bound.
* Its address can't be taken (E4048), since what's stored through the pointer couldn't be proven.
* A value of the struct made from raw bytes, like a message cast from what a channel gave, or `---`, is trusted to keep
  it, as an enum's value is trusted to be one of its members. A protocol's validator checks it, as it checks enums
  (`compiler.StructMember`'s `has_at_most` and `at_most` say it).

## Floats

`f16`, `f32` and `f64` are IEEE 754's binary16, binary32 and binary64. Their arithmetic rounds to nearest, ties to
even, on every target, and `+ - * /` and `intrinsics.square_root` are correctly rounded, so a program gives the same
bits wherever it runs. Division by zero gives an infinity or NaN, as IEEE 754 says, never a panic.

`base/intrinsics` has the operations a CPU does in one instruction, each on a float or a vector of floats, lane by
lane, its type worked out from the first argument. They're exact, giving the one result IEEE 754 defines; where the
target lacks the instruction, like an x86-64 CPU without SSE4.1 or FMA, the compiler does the same with others, never
calling a C library.

| Function | What it does |
|---|---|
| `square_root(x)` | The square root, correctly rounded; NaN below zero. `f16` too |
| `floor(x)`, `ceil(x)`, `trunc(x)` | The whole number below, above, or toward zero; zero keeps its sign, so `ceil(-0.5)` is `-0` |
| `round_even(x)` | The nearest whole number, halfway to even: `0.5` gives `0`, `2.5` gives `2` |
| `fused_multiply_add(x, y, z)` | `x × y + z`, rounded once |
| `minimum(x, y)`, `maximum(x, y)` | IEEE 754-2019's: a NaN wins, and `-0` is less than `+0` |
| `copy_sign(magnitude, sign)` | `magnitude` with `sign`'s sign bit |

The rest of float math is `std/math`'s, written in Hemera so it gives the same bits everywhere: `exp`, `log`, `power`,
the trigonometric and hyperbolic functions and their inverses, `erf`, `gamma` and the like, each within 1 ulp unless
it says otherwise, for `f32`, `f64`, and vectors of either, lane by lane, so `math.sin(v)` works on a
`vector[f32, 8]`; `next_up`, `ulp`, `fraction_and_exponent` and the other bit-level ones; and `parse[F](text)`, which
reads a float from decimal text correctly rounded. `std/math/fast` has the same functions by the same names, for code
that wants speed over the last bits, like a renderer's shading: the commonest within 3.5 ulp, each saying its bound,
and the rest std/math's; it too gives the same bits everywhere.

## Vectors

A vector holds several values of one type, its lanes, and operators work on every lane at once, which the CPU does with
its vector instructions where it has them. `vector[T, n]` has `n` lanes of `T`, an integer or float of up to 64 bits of
the target's own endianness, or `bool`; `n` is a power of two, and the whole is at most 64 bytes. A vector is aligned
to its size, up to 64 bytes.

```
Words :: vector[u32, 4]

a := Words.{1, 2, 3, 4} // every lane, in order
zero := Words.{}
b := a + Words.{10, 20, 30, 40} // .{11, 22, 33, 44}
c := a * 2 - 1 // a literal goes in every lane
scale : u32 = 3
s := a * scale // and so does a value of the lanes' type
d := a << 4 // shifted by one amount, or by a vector of them
e := b >> Words.{0, 1, 2, 3}
first := a[0] // a lane
a[2] = 100
```

* The arithmetic, bitwise and shift operators work lane by lane on two vectors of the same type, or one and a literal
  or a value of its lanes' type, which goes in every lane; a value of another type doesn't, even one that would
  convert. Integer division and remainder aren't on vectors yet; floats divide.
* Comparisons compare lane by lane, giving a vector of bools: `a < b` is a `vector[bool, 4]`. `&`, `|`, `~` and the
  unary `~` work on those, and `intrinsics.any_true` and `all_true` ask about them; `&&` and `||` don't.
* A lane is chosen by a constant, `a[2]`, so it's never out of range, and never decided at run time.
* A vector's lanes are laid out in memory like an array's elements, so `bit_cast` between a vector and an array of the
  same size gives the same lanes.
* Running on a target without vector instructions, like a kernel built without SIMD state, a vector's code works
  one lane at a time.
* `cast` converts a vector to another of as many lanes, each lane as `cast` converts a number: `cast[vector[i32, 8]](v)`
  truncates eight floats, and `cast[vector[f64, 4]](w)` widens four.
* A generic binds a vector's lane type and count from an argument, as `fn[n: usize](v: vector[f32, n])` does.

`v128`, `v256` and `v512` are bits of a vector register's size, without lanes of their own. They take `&`, `|` and
`~`, and `bit_cast` to and from any vector or array of their size: they're what instructions like AES's work on,
see `base/intrinsics/x86_64`.

```
bits := bit_cast[v128](vector[u8, 16].{/* ... */})
masked := bits & mask
bytes := bit_cast[vector[u8, 16]](masked)
```

`base/intrinsics` has what the operators don't do, each working out its types from what it's given:

| Function | What it does |
|---|---|
| `splat[V](lane)` | `lane` in every lane of `V` |
| `select(mask, chosen, otherwise)` | Each lane from `chosen` where `mask`'s is true, otherwise from `otherwise`, without a branch |
| `rotate_lanes(vector, count)` | The lanes moved down by a constant `count`, the first ones coming round to the end |
| `reduce_add`, `reduce_and`, `reduce_or`, `reduce_xor` | A vector of integers' lanes combined into one |
| `any_true`, `all_true` | Whether any, or every, lane of a vector of bools is true |
| `rotate_left(value, amount)`, `rotate_right` | An integer's bits rotated, or each lane's |
| `byte_swap(value)` | An integer's bytes in the other order, or each lane's |
| `leading_zeros(value)`, `trailing_zeros`, `count_ones` | How many zero bits above the highest one, below the lowest one, or how many ones, in an integer or each lane; the width for 0 |
| `floor`, `ceil`, `trunc`, `round_even`, `square_root`, ... | The float functions ([Floats](#floats)), lane by lane |

## Matrices

`matrix[T, rows, columns]` holds rows × columns elements of an integer or float type `T`, of the target's own byte
order, with 1 to 4 rows and 1 to 4 columns. Its elements are stored column by column, as GLSL, SPIR-V and Vulkan store
them, so a `matrix[f32, 4, 4]` is uploaded as it is; a literal is still written row by row, as on paper. It's laid out
as its elements, with their alignment.

```
Transform :: matrix[f32, 4, 4]
m := Transform.{
    1, 0, 0, tx,
    0, 1, 0, ty, // row by row
    0, 0, 1, tz,
    0, 0, 0, 1
}
moved := m * f32.[x, y, z, 1] // a matrix times a column: an f32[4]
both := projection * view * m // the matrix product
m[0, 3] = 5 // row, column
zero := Transform.{} // every element 0
```

* **Elements** are `m[row, column]`, each index proven in bounds as an array's is ([Bounds Checking](#bounds-checking)).
  There's no `m[i]`.
* **Operators:** `+` and `-` element by element, with a matrix of the same type; unary `-`. `*` is the matrix product,
  a rows × k matrix times a k × columns one giving rows × columns, of the same type when both are; a matrix times an
  array of as many elements as it has columns, a column vector, giving an array of as many as it has rows; an array of
  as many as it has rows times a matrix, a row vector; or a number times every element, on either side. `+=`, `-=`
  and `*=` work in place when the result is the matrix's own type. `==` and `!=` compare every element.
* **Builtins:** `transpose(m)` is the columns × rows matrix of `m`'s rows as its columns, and `identity(M)` the `M` with
  ones where the row is the column and zeros elsewhere.
* **Casts:** `cast[T[rows * columns]](m)` is the array of its elements, column by column, and the same cast back makes
  a matrix of an array: the same bits either way.
* Determinants, inverses and the transforms are `std/linear_algebra`'s, being numerics rather than structure. std140's
  padding, which puts a `mat3`'s columns 16 bytes apart, isn't the matrix's layout.

## Enums

Enums represent a set of distinct values.

```
Suit :: enum {
    Clubs,
    Hearts,
    Spades,
    Diamonds,
}
```

Enum values can be accessed in an abbreviated way if the type can be inferred, using a syntax like `.EnumValue`. For example, `suit : Suit = .Clubs`.
Where an optional of an enum or union is expected, the shorthand names the enum's or union's own members too:
`trump : Suit? = .Hearts`. A generic function's argument can be a shorthand when another argument or the result decides
its type.

Enums are backed by a `uint` by default, but `#backed_by(x)` can be used used to specify the backing type, where `x` must be one of the unsigned integer types (u8, u16, u32, u64, u128). For example:

```
Suit :: enum #backed_by(u8) {
    Clubs,
    Hearts,
    Spades,
    Diamonds,
}
```

Members count up from 0, unless given a value. A member without a value is one more than the member before it:

```
LogLevel :: enum {
    TRACE = 0,
    DEBUG = 10,
    INFO = 20,
    VERBOSE_INFO, // 21
}
```

`cast` gets the backing integer of an enum value, converted to the integer type asked for like any integer cast:

```
level : u8 = cast[u8](LogLevel.DEBUG) // 10
```

The backing type is part of the enum's type info (`TypeInfoEnum.backing_type`), along with each member's name and value.

## Generics

Structs, unions and functions can take generic parameters, listed in square brackets. They're filled in at compile time,
and each distinct set of arguments makes a separate instance, like C++ templates or Jai's polymorphic procedures
(where `fn[T](x: T)` would be written `(x: $T)`).

```
Pair :: struct[A, B] {
    first : A,
    second : B,
}

Maybe :: union[T] {
    Nothing,
    Just(T),
}

swap :: fn[A, B](pair : Pair[A, B]) -> Pair[B, A] {
    return Pair[B, A].{pair.second, pair.first}
}
```

A generic type is always used with its arguments, like `Pair[int, string]` or `Maybe[int]`, including in a struct
literal: `Pair[int, string].{1, "one"}`.

### Binding a Function's Generic Parameters

Each call binds every generic parameter of the function, in one of three ways:

| How | Example | |
|---|---|---|
| Inferred from a parameter's type | `free(pointer)` | `free :: fn[T](pointer: ptr[T], ...)`: `T` is whatever `pointer` points to |
| By the parameter with the same name | `size_of(Foo)` | `size_of :: fn[T](T: type) -> usize`: the parameter `T` is the generic `T` |
| Explicitly, in brackets after the name | `empty[string]()` | For generics nothing else binds, like `empty :: fn[T]() -> T[..]` |

* A function given for a parameter of a function type binds from its parameters and result: with
  `sort_by_key :: fn[T, K](items: mut T[], key: (fn(item: T) -> K))`, `sort_by_key(people, age_of)` binds `K` to
  `age_of`'s result.
* A generic that can't be bound any of these ways is an error.
* Giving a generic explicitly when it's already bound another way, like `size_of[Foo](Foo)`, is allowed but gives a
  warning (W4000), since it says the same thing twice. An untyped constant doesn't count as binding it, so
  `write[u8](base, LOCK, 0)` gives no warning: the `0` would fit any integer.

### Compile-Time Parameters

A parameter with the same name as a generic parameter is a compile-time parameter, whatever its type. That's how
`size_of(Foo)` takes a type, and it works the same for values:

```
buffer :: fn[count](count : usize) -> u8[count] {
    result : u8[count]
    return result
}

bytes :: buffer(16) // u8[16]
```

* The argument must be known at compile time: a literal, a named constant, an enum member, a function, or the result
  of `#run`.
* Only integers, enums, booleans and functions can be compile-time values, besides types.
* Inside the function, the parameter is a constant, so it can size an array, or be used in `#if` and `#assert`.
* A function with a body gets an instance for each distinct value, as it does for each distinct type.
* A declaration without a body (`---`), like an intrinsic, receives the value at compile time. For example,
  `x86_64.entry_points(handler)` generates code that jumps to `handler`.
* The call looks like any other. Nothing at the call site shows that an argument is compile-time.
* A compile-time value parameter can have a default, which must be known at compile time too. A call that leaves the
  parameter out binds it to the default, worked out where the function is declared, so the default can name that
  package's constants, and the generic parameters the call has bound: with
  `chunk :: fn[count](count: usize = CHUNK) -> u8[count]`, `chunk()` is a `u8[CHUNK]`, and with
  `bytes_of :: fn[T, count](value: T, count: usize = size_of(T)) -> u8[count]`, `bytes_of(word)` is a `u8[4]` for a
  `u32`. The default can also call a function with the compile-time values the call has bound, run at compile time
  for each instance. That is how base's generic atomics are sequentially consistent unless given an ordering,
  `atomic_load(&count)`, and how a compare-exchange's `failure_order : LoadOrder = failure_order_of(order)` follows
  the `order` it's given.

### Values in Generic Lists

A generic list can also take values, written `name: type`, for values that aren't a function's parameters,
like a container's capacity:

```
Ring :: struct[T, capacity : usize] {
    items : T[capacity],
    head : usize,
    tail : usize,
}

ring : Ring[u8, 4096]

push :: fn[T, capacity : usize](ring : ptr[mut Ring[T, capacity]], item : T) {
    /* ... */
}
```

They follow the same rules as compile-time parameters, and are bound explicitly, or inferred from a parameter's type,
as `push` binds `capacity` from `ring`. An array's count binds one too, as `dot :: fn[T, n: usize](a: T[n], b: T[n])`
binds `T` and `n` from `f32.[1, 2, 3]`, and so do a matrix's rows and columns, from `matrix[T, rows, columns]`. Inside the type or function, a value is a constant of its declared type: it can
size an array, be used in `#if` and `#assert`, and be used like any other constant. A value given explicitly is written
like a type argument, as in `filled[4](byte)`. Two instances with equal values are the same type, so
`Ring[u8, 2 + 2]` is `Ring[u8, 4]`.

An array's size in a type, and a value in a generic list, can be a constant expression:

```
Bits :: struct[size : usize] {
    words : u64[(size + 63) / 64],
}

flags : Bits[130] // three words
ring : Ring[u8, PAGE_SIZE / 2]
```

A generic type whose only argument is an integer, like `Bits[64]`, means `Bits` with the argument 64 when `Bits` is
generic, and an array of 64 `Bits` otherwise.

A value can be a function, for what a generic needs done to its types. With no overloading, functions are named for
what they take, so the generic is given the one to use rather than finding one by name, like std/maps' `HashMap`:

```
HashMap :: struct[K: compiler.Equatable, V, hash: fn(key: K) -> u64] { ... }

ages : maps.HashMap[string, int, maps.hash_string]
squares : maps.HashMap[int, int, maps.hash_integer[int]]
```

* The function given has to take and give exactly what the parameter says, with the other parameters filled in:
  `HashMap[string, int, hash_wrong]`, for a `hash_wrong` returning `u32`, is an error (E4014), where it's written.
* A generic function is given as one of its instances, named with its arguments, like `hash_integer[int]`.
* In the generic, it's called like any function: `hash(key)`.

### Constraints

A generic says what it needs from its parameters with constraints, in its generic list, a `where` clause after its
signature or generic list, or both:

```
array_find :: fn[T: compiler.Equatable](array: T[], value: T) -> usize?

largest :: fn[T: compiler.Ordered && (compiler.Integer || compiler.Float)](a: T, b: T) -> T

RingBuffer :: struct[T, capacity: usize] where compiler.AtLeastOne(capacity) { ... }
```

A constraint is a function marked `#constraint` (see [directives.md](directives.md#constraint)), taking types as `type`
parameters and values as values, made of **requirements** from `base/compiler`. Each requirement either holds or adds
why it doesn't, and checking goes on, so one error gives everything that's missing:

```
// Something with a count: a struct with a count field, or a view or array
HasCount #constraint :: fn(T : type) {
    compiler.require_field(T, "count", usize)
    compiler.note("give % a count: usize", T)
}
```

| Requirement | Holds when |
|---|---|
| `require_equality(T)` | `==` works on `T`: numbers, characters, booleans, enums, pointers, strings, functions and types |
| `require_ordering(T)` | `<` works on `T`: numbers and characters |
| `require_integer(T)`, `require_signed(T)`, `require_unsigned(T)`, `require_float(T)`, `require_numeric(T)` | `T` is that kind of number |
| `require_field(T, name, type)` | `T` is a struct with that field, or a view or array, whose `count` is a `usize` |
| `require_view(T, element)` | `T` is an array, view or dynamic array of `element`: `for`, indexing and `count` work on it |
| `require_mutable(T)` | `T` was given with `mut` (see [Mutability in Type Arguments](#mutability-in-type-arguments)) |
| `require(condition, message, values...)` | `condition` is true; otherwise `message`, with `%` filled in, says why |
| `note(message, values...)` | Adds to why the last requirement isn't met, like what to do about it |

`base/compiler` has the constraints most generics need: `Equatable`, `Ordered`, `Integer`, `Signed`, `Unsigned`, `Float`, `Numeric`,
`ViewOf(C, E)`, `Mutable`, and for value parameters, `AtLeastOne` and `PowerOfTwo`.

* **In a generic list,** `T: C` constrains the type parameter `T`, and means `C(T)`. Whether `name: X` is a constrained
  type or a value of type `X` (see [Values in Generic Lists](#values-in-generic-lists)) depends on what `X` is: a
  `#constraint` function, or a type.
* **In a `where` clause,** constraints are called with any of the generic's parameters, types or values, and with types
  or constants written in place: `where Convertible(From, To) && compiler.AtLeastOne(capacity * 2)`. `where` is only a
  word there, so it can still name things elsewhere.
* **Combining** is like short-circuiting booleans: `A && B` stops at the first that isn't satisfied, so `B` can rely on
  `A`, and `A || B` at the first that is. Parentheses group them.
* **Checked where an instance is made,** by running each constraint at compile time with the instance's arguments: at a
  call, or where a generic type is used. Each constraint is run once for the same arguments. The generic list's
  constraints are checked first, then the `where` clause.
* **What isn't satisfied** is an error (E4032) where the instance is made, giving each failed part and why, with the
  reasons for every alternative of an `||`. The instance's body isn't checked, so no error comes from inside it:

```
main.hsc:12:9: error hemera:E4032: Constraint not satisfied. largest[char] can't be made
    T = char isn't compiler.Ordered && (compiler.Integer || compiler.Float)
        Integer: char is a character, not an integer
        Float: char is a character, not a float
```

* A generic without constraints is a template, as it always has been: its body is checked for each instance, with
  whatever its arguments support. A constrained generic function's body is also checked once on its own, against what
  its constraints promise (see [Checked Bodies](#checked-bodies)).

`require_any` takes constraints, and holds when any one of them does. It's for a constraint made of alternatives, where
each alternative is itself a constraint, and when none holds, the reasons are each alternative's:

```
// A number formatting can write: an integer, a float, or a character
Formattable #constraint :: fn(T : type) {
    compiler.require_any(compiler.Integer(T), compiler.Float(T), Character(T))
}
```

`compiler.satisfies(...)` asks whether constraints hold, as a compile-time `bool`, without an error when they don't. It
takes the same `&&`, `||` and parentheses, and works in `#assert`, `#if`, and in a generic's body, where each instance
decides for its own arguments:

```
#assert compiler.satisfies(compiler.Equatable(Key) && compiler.Ordered(Key))

describe :: fn[T](value : T) -> string {
    #if compiler.satisfies(compiler.Integer(T)) {
        return "an integer"
    }
    #else {
        return "something else"
    }
}
```

### Checked Bodies

A constrained generic function's body is checked once, before any instance and whether or not anything calls it, with
an **archetype** for each type parameter: a stand-in that has only what the constraints promise. So the body can only
use what every argument its constraints allow will have, and using anything else is an error there (E4033), with what
would promise it:

```
total :: fn[T: compiler.Equatable](a: T, b: T) -> T {
    return a + b
}

main.hsc:2:14: error hemera:E4033: Not promised by constraints. arithmetic on T, which total's constraints don't promise;
    constrain T with compiler.Numeric
```

What a constraint promises comes from the requirements it's made of, worked out from how it's written, not by running
it:

| Requirement | Promises the body |
|---|---|
| `require_equality(T)` | `==` and `!=` on `T` |
| `require_ordering(T)` | `<`, `<=`, `>`, `>=`, and `==` |
| `require_numeric(T)` | Arithmetic (`+`, `-`, `*`, `/`), comparisons, number literals, and casts to and from numbers |
| `require_integer(T)`, `require_signed(T)`, `require_unsigned(T)` | A number's, and `%`, bitwise operators and shifts |
| `require_float(T)` | A number's, and float literals |
| `require_field(T, name, type)` | `.name`, of `type` |
| `require_view(T, element)` | `for`, indexing and `count`, with elements of `element` |
| `require_mutable(T)` | Changing what a `ptr[T]` points to |

* **Combining** promises like it checks: `A && B` promises what either does, and `A || B` only what both do, since
  either may be the one that holds. `require_any` is the same as `||`, so `require_any(Integer(T), Float(T))`
  promises arithmetic, but not `%`.
* **Every type** can be declared, assigned, passed, returned and pointed to, so those need nothing promised.
* **`require(condition, ...)`** promises nothing: it's about values, and only an instance knows them.
* **A value parameter** has no known value: it's a value of its type, fine in arithmetic and comparisons. A type it
  sizes, like `T[capacity]`, needs its value, so a generic that has one is only checked at its instances.
* **An `#if`** that decides on a type or value parameter is left to the instances, which check the branch they take.
* **Calling a constrained generic** with an archetype needs the caller's constraints to promise what the callee's
  ask for: the same constraint call, like `where compiler.PowerOfTwo(factor)` on both, or requirements the caller's
  constraints promise. Calling an unconstrained generic, a template, is trusted: its body is checked at the real
  instances, as always.

```
largest :: fn[T: compiler.Ordered && (compiler.Integer || compiler.Float)](a: T, b: T) -> T { ... }

pick :: fn[T: compiler.Ordered](a: T, b: T) -> T {
    return largest(a, b)
}

main.hsc:4:20: error hemera:E4033: Not promised by constraints. largest[T] needs what pick's constraints don't promise
    T needs Integer(T)
    T needs Float(T)
```

A body checked this way is still checked at each real instance, which is what's generated; it shouldn't find anything
new, but things like bounds proofs that use a value parameter's value are only made there. A body the early check
found errors in isn't checked again at its instances, so each error is reported once.

### Derived Parameters

A generic parameter can be worked out from the ones before it with `name = expression`, like a default argument. The
expression is compile-time: a type, like `ptr[A]`, a builtin like `size_of(T)`, or a call to a function returning a
`type` or a value. It can use the generic's other parameters, and constraints can use it:

```
// The type of an array or view's elements
element_of :: fn(C: type) -> type { ... }

// The total is the elements' type, unless it's given
sum :: fn[C, E = element_of(C), Total = E](values: C) -> Total
    where compiler.ViewOf(C, E) && compiler.Numeric(E) && compiler.Numeric(Total) { ... }

bits_of :: fn[T, bits = size_of(T) * 8](value: T) -> usize

Linked :: struct[A, B = ptr[A]] { ... }
```

* **Nothing binds it from arguments.** `sum(view)` binds `C` from `view`, then works out `E` and `Total`.
* **Giving it overrides it,** like a default argument: `sum[u8[], u8, u64](view)` totals bytes in a `u64`, so it
  doesn't wrap. The parameters before it are given too, since generic arguments are positional, and that isn't reported as
  giving them twice. `Linked[int]` works out `B` as `ptr[int]`; `Linked[int, usize]` uses `usize`.
* **A parameter worked out from itself,** directly or through others, is an error (E4007).

In the generic's body, a derived type is a type, and a derived value is a constant without a type of its own, like a
literal. When the body is checked before any instance, a derived type is an archetype like any other, with what the
constraints promise about it, so `sum`'s `E` is something `C` is a view of, and a number.

For how `#escaping` applies to generic parameters, see [memory.md](memory.md#escaping-parameters).

## Implicit Casting

Some types will implicitly (automatically) cast to each other, without having to manually add in casts.
Generally speaking, widening conversion are fine and narrowing ones are not.

Will implicitly cast:

* i8, i16, i32, i64 will cast up to signed integers of a larger size, or int
* u8, u16, u32, u64 will cast up to unsigned integers of a larger size, or uint
* The endian-specific versions of integers will cast to their native type (`u32be` to `u32`), or a larger native
  integer of the same signed-ness, swapping their bytes if they must
* Floating point types will cast to larger versions
* The endian-specific versions of floating point types will cast to their native type, or a larger native one
* b8, b16, b32, b64 will cast up to booleans of a larger size
* uintptr and usize will cast to uint
* Structs will implicitly cast to any structs included inside with the `using` keyword
* A character literal or constant, like `'a'`, will cast to `u8` (see [Characters](#characters)); a `char` value won't

Will not implicitly cast:

* i128 won't implicitly cast to int, other than on a hypothetical 128-bit platform
* u128 won't implicitly cast to uint, other than on a hypothetical 128-bit platform
* uintptr will not implicitly cast to or from usize
* A native integer or float won't implicitly cast to an endian-specific one, so a store that swaps bytes shows as a
  `cast` (see [Endian-Specific Types](#endian-specific-types)); a literal is fine
* Endian-specific types won't implicitly cast to each other
* Complex numbers will not implicitly cast between sizes
* Quaternions will not implicitly cast between sizes

## Memory Layout

Strings, array views and dynamic arrays are small structs pointing at their contents, which code working through
`rawptr` and type info can read as `runtime.StringView`, `ArrayView` and `ResizableArray`:

| Type | Layout |
|---|---|
| `string` | `count: usize` (bytes), `data: rawptr` |
| `T[]` | `count: usize`, `data: rawptr` |
| `T[..]` | `count: usize`, `data: rawptr`, `capacity: usize`, `allocator: Allocator` |
| `any` | `data: rawptr`, `type: type` |

Functions that change a dynamic array take a pointer to it, so the change reaches the caller's array:
`array_add(&names, name)`. Functions that only read one take an array view, which dynamic arrays convert to.

Growing takes memory: `array_add`, `array_reserve` and `array_copy` end the program through `context.assertion_handler`
when there's none, and `array_try_add`, `array_try_reserve` and `array_try_copy` give the allocator's error instead,
leaving the array as it was, for code that handles running out, as `map_try_put` does for maps.

Static arrays are their elements, one after another, with nothing else.

Sizes, on the 64-bit targets Hemera supports:

* `bool`, `b8` and `char` are 1 byte; `b16`, `b32` and `b64` are 2, 4 and 8.
* `int`, `uint`, `uintptr`, `usize`, pointers, `rawptr`, `cstring`, `type` and function values are 8 bytes.
  Relative pointers are their size: `relptr8` is 1 byte, up to `relptr64` at 8.
* Every primitive is aligned to its size, `i128` and `u128` included (16).

Structs lay out their fields in order, each at the next offset its alignment allows. A struct is aligned to its most
aligned field, and its size is rounded up to that, so that arrays of it keep every field aligned.

* `#packed` leaves no padding between fields, and aligns the struct to 1.
* `#align(n)` raises the struct's alignment to `n` bytes when that's more than it would be. It never lowers it; for
  that, combine it with `#packed`, which then gives exactly `n`.
* `#union` puts every field at offset 0, and the struct is as big as its biggest field.
* Fields included with `using`, and anonymous structs (`_ : struct {...}`), are laid out as one field.

```
Mixed :: struct {
    a : u8, // offset 0
    b : u32, // offset 4
    c : u16, // offset 8
    d : u64, // offset 16
} // size 24, alignment 8
```

Unions (including optional values and results) start with a tag saying which variant a value is: the smallest
unsigned integer that counts the variants, so `u8` for up to 256 of them. Each variant's values follow the tag like a
struct's fields, all variants overlapping, and the union is as big as its biggest variant, rounded up to its alignment.

```
Shape :: union {
    Circle(f32), // tag at 0, the f32 at 4
    Rectangle(u8, u64), // tag at 0, the u8 at 1, the u64 at 8
    Empty, // just the tag
} // size 16, alignment 8; int? is 16 too
```

Enums are the size of their backing type, `uint` unless `#backed_by` gives another.

## Complex Numbers and Quaternions

A complex number is two floats, its real and imaginary parts: `c32` of `f16`s, `c64` of `f32`s, `c128` of `f64`s. A
quaternion is four, a real part and three imaginary ones: `q64`, `q128` and `q256`, of `f16`s, `f32`s and `f64`s. They
are laid out with a complex number's real part first, then its imaginary part, and a quaternion's three
imaginary parts first, then its real part, so a `q128` is a graphics library's `(x, y, z, w)`.

An imaginary number is a number with `i`, `j` or `k` after it: `2i`, `1.5j`, `1e3k`. Arithmetic on numbers and imaginary
numbers is a complex number, or with a `j` or `k`, a quaternion. Like any literal it takes the type it's used as, and
where nothing decides that, a complex number is a `c128` and a quaternion a `q256`. A real number given as one is its
real part.

```
z : c64 = 1 + 2i
q : q128 = 1 + 2i + 3j + 4k
w := 0.5 - 1i // a c128
```

There are builtins for the parts and the magnitude floats of the parts' type:

* `real(x)`, the real part, and `imag(x)`, the `i` imaginary part
* `jmag(q)` and `kmag(q)`, a quaternion's `j` and `k` imaginary parts
* `conj(x)`, the conjugate, with its imaginary parts negated (of the same type)
* `abs(x)`, the magnitude, the square root of the sum of its parts' squares; of an integer or a float, its absolute
  value

A quaternion's parts are also its fields, which can be set: `x`, `y` and `z`, its imaginary parts, and `w`, its real
part. `xyz` is the vector part, the three imaginary parts as an array of three floats. A complex number has no fields;
one is made from parts by arithmetic, like `re + im * 1i`: a float with an imaginary number is the complex number, or
quaternion, of that float, so with `f64`s that's a `c128`.

Their operators:

* `+` and `-` work part by part, and `-z` negates every part.
* `*` is the complex product, or for quaternions the Hamilton product, so `i * j == k` but `j * i == -k`. `/` multiplies
  by the divisor's conjugate and divides by its norm, the sum of its parts' squares.
* `==` and `!=` compare every part. They have no order, so `<` and the like are errors.
* A real number of the parts' type, or one that converts to it implicitly, takes part in arithmetic as a complex number
  or a quaternion with only a real part: `z * 2.0` and `scale + z`, with `scale` an `f32` and `z` a `c64`.
* `cast` turns one into another size, part by part, and a real number into one.

## Endian-Specific Types

`u16be` to `u128be`, `i16be` to `i128be`, `f16be` to `f64be`, and their `le` versions, are stored in that byte order
in memory, always: a `bit_cast`, a `#packed` struct's field, or a view over a device's buffer sees the bytes that
way. They're for layouts something else decides, like a network header (big-endian), virtio (little-endian), or a
disk format, and mean the same on every target. A `u32le` is its own type even on a little-endian target, laid out
like a `u32` there.

```
Header :: struct #packed {
    kind : u8,
    length : u32be,
}

next_length :: fn(header : ptr[mut Header]) {
    length : u32 = header.length // read as a u32, swapped
    header.length = cast[u32be](length + 1) // stored with a cast, so the swap shows
}
```

* They have no arithmetic of their own: in an operator, each is its native type (`u32` for `u32be`), so
  `header.length + 1` is a `u32`, and `+=` on one is an error. Comparing two, with `==` or `<`, compares their values.
* One converts implicitly to its native type and to wider native ones, swapping if it must, and a native value
  becomes one only with a `cast`. A literal needs no cast: `length : u32be = 300` stores 300 in big-endian order.
* Given as an `any`, one is its native value, so formatting it shows the number.

Every target Hemera has is little-endian, so it's the `be` types that are swapped, with one instruction.

## Notes On Types

For boolean values, `true` is stored as `1`, and `false` is stored as `0`.

All types are initialized to zero, unless the symbol `---` is used, which indicates that a value should remain uninitialized. For example, `x : ComplicatedType[100] = ---`.
Nothing is written to such a local where it's declared, so a large one costs nothing: until it's given a value it holds
whatever its memory held before, which the program must not read.

## Equality

`==` and `!=` compare values of the same type:

* Numbers, booleans, characters, enums, pointers and type values by their values; strings by their bytes.
* Fixed arrays element by element: `guid == other`, where both are `u8[16]`.
* Structs member by member. Padding between members isn't compared, so two structs built differently are equal
  when their members are.
* Tagged unions by their variant, then that variant's values: `.Circle(1.5) == .Circle(1.5)`, and any two values of a
  variant that holds nothing are equal.
* Optionals as [Optional Types](#optional-types) says: against `null`, against a value of what they hold, or each
  other.

Views and dynamic arrays can't be compared with `==` (whether two views are equal could mean the same memory or the
same elements), and neither can `any`, `#union` structs, whose members share memory, or a struct, fixed array or union
that holds one of them. Comparing them is an error when the program is checked.

## Number Formats

Integers can be written as 

* Decimal format, using the digits (0, 1, 2, 3, 4, 5, 6, 7, 8, 9)
* Hex format, with the prefix `0x` followed by  one or more hex digits (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, a, A, b, B, c, C, d, D, e, E, f, F)
* Octal format, with the prefix `0o` followed by one or more octal digits (0, 1, 2, 3, 4, 5, 6, 7)
* Binary format, with the prefix `0b` followed by one or more binary digits (0, 1)

Any format can use underscores (`_`) freely between digits, they are ignored.

An integer literal has to fit the type it becomes, whether that's written, like `small : u8 = 300`, or its usual
type `int`, like `big := 0xffff_ffff_ffff_ffff`. Both are errors, as is `-1` given to an unsigned integer, or a
literal larger than a `u64` can hold.

Operators on literals and on constants without a type, like `LARGE :: 300`, are worked out exactly when the
program is compiled, so `255 + 1` as a `u8` is an error too, while `512 / 4` is a `u8`'s 128: only the result has
to fit. A result larger than a `u64` can hold is an error, and so is dividing by a known zero. Bitwise
operators on negative literals depend on the type's size, so those aren't worked out or checked.

## Optional Types

Any type can be represented as an optional by appending a `?` to the type name.
This is Hemera's nullable type: a `ptr[T]`, `cstring` or function value always refers to something, and only a
`rawptr` or an optional can be `null` (where `null` is an optional's `None`).

For example `i32?` is a type that either contains an `i32`, or does not.
This works for any built-in or user-defined type.

This is a built-in union type similar to this structure, where `Optional[Foo]` is equivalent to `Foo?`:

```
Optional :: union[T] {
    None,
    Some(T),
}
```

`None` comes first, so its tag is 0, and an optional that starts zeroed, as every value does (see [Structs](#structs)),
is `None`: a field left out of a struct's literal, an element of an array that's zeroed, or `found : int?` declared
without a value.

There are a few [operators built in](operators.md#optional-operators) to make life easier when dealing with optional values.

An optional compared with `==` or `!=` to a value of the type it holds is equal when it holds that value: `found == 3`
is false when `found` is `None`, and `error != OsError.NotFound` is true when there's no error at all. Two optionals
are equal when both are `None`, or both hold values that are equal.

An optional of a pointer that's never null, `ptr[T]?`, `cstring?` or an optional function, is just the pointer, with
`None` as a null pointer. It has no tag and the same size and layout as the pointer, so it matches a nullable pointer
in C and in other foreign layouts. `rawptr?` keeps its tag, since a `rawptr` can be `null` itself.

```
Node :: struct {
    next : ptr[Node]?, // 8 bytes, null at the end of the list
    value : int,
}
```

## Pointers

Pointer types (besides `rawptr`) refer to the type they point to in square brackets. For example, `ptr[int]` is a pointer to an int.

```
ptr[ptr[int]] pointer to a pointer to an int
ptr[int[3]]   pointer to an array of 3 ints
ptr[int][3]   array of 3 pointers to ints
relptr8[int]  8-bit relative pointer to an int
```

There is no pointer arithmetic on regular pointers or relative pointers, though raw pointers (being closer to
integers) do allow it.

A `ptr[T]` is never null, so nothing in a program is ever at address 0 through one. On targets where address 0 is
memory, like an embedded vector table, code reaches it through a `rawptr` and the volatile intrinsics (see
[memory.md](memory.md#atomics-and-volatile-accesses)), and the target sets `TargetOptions.address_zero_is_memory`, so
those accesses aren't assumed never to happen (`--address-zero-is-memory` on the command line).

### Relative Pointers

A relative pointer, `relptr8[T]` to `relptr64[T]`, holds where something is as an offset from its own address, in 1 to
8 bytes. It means the same wherever the memory holding it is mapped or copied to, so it's for memory that's shared
between processes, or written to disk: an IPC ring, a file's structures. An 8-bit one reaches 128 bytes below its own
address and 127 above.

```
Node :: struct {
    value : int,
    next : relptr32[Node],
    // None is offset 0, since a relative pointer to itself is never useful
    previous : relptr32[Node]?,
}

link :: fn(node : ptr[mut Node], after : ptr[Node]) {
    node.next = after // the offset from node.next's address to after's
    node.previous = null
}

following :: fn(node : ptr[Node]) -> ptr[Node] {
    return node.next // node.next's address, plus its offset
}
```

* **Setting one**: assigning a `ptr[T]` to a relative pointer stores the difference between the address it points to
  and the relative pointer's own address. If that doesn't fit in its bits, or is 0, a pointer to the relative pointer
  itself, the program stops through `context.assertion_handler` (or traps, without a context).
* **Reading one**: a relative pointer is read where it's stored, a field, an element or what a pointer points to, as
  the `ptr[T]` it holds, or for `relptrN[T]?`, a `ptr[T]?`. `&node.next` is a pointer to the relative pointer itself.
* **Never null**, like `ptr[T]`. Its optional, `relptrN[T]?`, is the same size, with offset 0 for `None`.
* **Never a value of its own**: a relative pointer means something only where it's stored, so a variable,
  parameter, result, literal or cast can't be one, or have one in it, and a struct with one in it isn't assigned
  whole: its fields are set where it is. Memory holding them can still be copied as bytes, and the copy's relative
  pointers lead around the copy.
* **Never into the stack**: setting one to a local's address is an error, as storing it through a pointer is (see
  [Pointers to the Stack](memory.md#pointers-to-the-stack)).

### Mutability

Nothing can be changed unless it's given `mut`, or declared where it can be:

* **Locals** declared with `:` or `:=` can be changed; constants (`::`) and parameters, which are copies, can't.
* **Pointers:** `ptr[T]` can only read what it points to, and `ptr[mut T]` can also change it. `rawptr` only reads too,
  and `mut rawptr` can change what it points to; a `ptr[mut T]` can be given as either, and a `ptr[T]` only as a
  `rawptr`.
* **Views:** `T[]` only reads its elements, and `mut T[]` can change them (see [Array Views](#array-views)).
* **Static and dynamic arrays** hold their elements, which can be changed where the array can be: in a local, or
  through a `ptr[mut T]`. A function that changes a dynamic array's elements takes a `mut T[]` view of them, or a
  `ptr[mut T[..]]` to change the array itself.

In `ptr[mut T]` the `mut` is the pointer's, so `ptr[mut u8[]]` can change the view it points to, but the view's
elements only read. A type in parentheses keeps its own `mut`: `ptr[mut (mut u8[])]` can change the view and its
elements, and `ptr[(mut u8[])]` only its elements, not which elements it views.

```
advance :: fn(view : ptr[mut (mut u8[])]) {
    current := view^
    if current.count > 0 {
        current[0] = 0
        view^ = current[1..<current.count]
    }
}
```

`mut` goes on what's reached through a type. On a type whose value is held as itself, like a parameter's `n: mut int`
or a field's `items : mut int[4]`, it would change nothing, so it's an error.

A struct is mutable or immutable as a whole: every field, and everything stored inline in it (nested structs, static
arrays), shares that. What a pointer field points to is different, its own type decides whether it can be changed:

```
Queue :: struct {
    first : ptr[mut Task]?, // whoever can read the queue can change its tasks
    owner : ptr[Scheduler], // but never the scheduler, even through a mutable queue
}
```

So a pointer field is `ptr[mut T]` when the code using the struct changes what it points to, and `ptr[T]` when it
only reads it. A view field is the same: `bytes : mut u8[]` can be written through by whoever can read the struct. An immutable struct can't point its fields elsewhere, but can still hand out a `ptr[mut T]`.

`new` returns a `ptr[mut T]`, since a new value has to be filled in. If it can't allocate one, it calls
`context.assertion_handler`; `new_aligned` and `new_array` return the `AllocatorError` instead, for code that handles it. A function that changes something it's given
takes a pointer to it, including dynamic arrays (`array_add(&names, name)`), since a value parameter is a copy.
Iterating through a pointer to an array dereferences it explicitly: `for name in names^`.

### Mutability in Type Arguments

A generic's type argument can be given with `mut`, so the generic can change what it points to:

```
Box :: struct[T] {
    value : ptr[T],
}

changeable : Box[mut Config] // value is a ptr[mut Config]
read_only : Box[Config] // value is a ptr[Config]
```

* **Inside the generic,** the parameter is the type wherever it's held by value, and the `mut` applies wherever it's
  pointed to: `ptr[T]` is `ptr[mut Config]`. Given on to another generic, like `Inner[T]`, the `mut` goes with it.
* **They're different instances:** `Box[Config]` and `Box[mut Config]` are two types, with their own functions.
* **Becoming read-only.** An instance given `mut` is accepted where the same one without it is wanted, when the
  parameters that differ are only ever pointed to in the struct's fields, so the two are laid out the same:
  `read_only = changeable` works for `Box`, but not for a struct holding a `T` in place.
* **Constraints** can ask for it: `T: compiler.Mutable` is satisfied by `mut Config`, and in a body checked before any
  instance (see [Checked Bodies](#checked-bodies)), writing through a `ptr[T]` needs it.
* `mut` is written where a type is, like `Box[mut Config]` or `f[mut Config](box)`, including a constraint's argument
  in an expression: `#assert compiler.satisfies(compiler.Mutable(mut Config))`.

## Result Types

Results are built in, defined like this:

```
Result :: union[T, E] {
    Ok(T),
    Error(E),
}
```

A variant can be named with the type's arguments, like `Result[int, string].Error("missing")`, where nothing
says which `Result` is meant.

There are a few [operators built in](operators.md#result-operators) to make life easier when dealing with result values.

## Strings

There are 2 formats for strings. Strings can be enclosed in quotes like `"This is a string"`, or may be multiline strings.

A quoted string's text is UTF-8, with these escapes:

| Escape     | Means                                                                                          |
|------------|------------------------------------------------------------------------------------------------|
| `\n`       | A newline, U+000A                                                                              |
| `\t`       | A tab, U+0009                                                                                  |
| `\r`       | A carriage return, U+000D                                                                      |
| `\0`       | A zero byte                                                                                    |
| `\u{...}`  | The code point named by 1 to 6 hex digits, as its UTF-8: `"\u{E9}"` is `"é"`, two bytes        |
| `\` and any other character | That character, like `\"`, `\\` and `\'`; any but those three is warned of (W2003), as `"\x00"` is the text `x00`, seldom what was meant |

A `\u{...}` must name a Unicode scalar value, at most U+10FFFF and not a surrogate (U+D800 to U+DFFF), or it's an error
(E2010). It's how a string holds a character that can't be written in source as it is, like a bidirectional control
([File Contents](formatting.md#file-contents)).

For multiline strings, each line starts with a double-backslash (`\\`)

```
example : string :
    \\ this is a multiline string
    \\ each line of the string maintains indentation after
    \\ the backslashes, but ignores any indentation before them
    \\ so these won't mess up function indentation
```

The string is each line's text after its `\\`, exactly as written, with the lines joined by newlines and no newline
after the last. Escapes aren't worked out in them, so `\\a\n` is the three characters `a`, `\` and `n`.

A string literal, or a constant one, has a string's members and bytes: `"abc".count` is 3 and `"abc"[1]` is `'b'`.

### Characters

A character literal, like `'a'`, is one byte: one ASCII character, or a backslash and one, with a string's escapes
(`'\n'`, `'\0'`, `'\''`). Anything longer, like `'ab'`, `'é'` (two bytes) or `'\u{E9}'`, is an error (E2012); a string
holds it.

A character literal, or a constant of one, is a `char` where nothing else decides, and converts to a `u8` where one is
wanted, so a byte compares with one and takes one without a cast:

```
SLASH :: '/'

count_slashes :: fn(bytes : u8[]) -> int {
    count := 0
    for byte in bytes {
        if byte == SLASH || byte == '\\' {
            count += 1
        }
    }
    return count
}

Header :: struct {
    mark : u8 = 'H', // a u8 field's default
}

letter := 'q' // a char
```

It converts to no other integer type, and a `char` value still needs a cast to be a `u8` (`cast[u8](c)`).

## Structs

Structs are user defined groups of data. Structs cannot have any "private" fields, everything is public. Members are accessed using the `.` operator.

Structs do not have any methods or member functions, though they can store functions as a member since they are first-class entities.

All values are initialized to zero, except where default values are provided for a field. A default is a compile-time
constant (see [Default Values](#default-values) for what it can be). A struct that holds another starts that one with
its own defaults too.

```
Rectangle :: struct {
    x      : int,
    y      : int,
    width  : uint = 10,
    height : uint = 10,
}
```

Structs can be created on the stack as a literal, or on the heap using `new`. The literal is the struct's type, followed by `.{}`.

```
r : Rectangle
r = Rectangle.{} // Zero/default values
r = Rectangle.{1, 2, 10, 10} // All values must be provided, in order, if any are provided
/*
 * Subsets of fields can be used, others are left with their default values
 * Order is not important here
 */
r = Rectangle.{y = 2, x = 1}

r2 : ptr[Rectangle] = new(Rectangle) // width and height are 10, as in Rectangle.{}
r2^ = r
```

Every value that isn't given one starts the same way, with its fields' defaults: a variable declared without a value,
what `new` and `new_array` make, and each element of a static array of such structs, or of one a struct holds.
`has_defaults(T)` says whether a type has any, in it or in a struct or static array it holds, which is how `new`
knows to store them, with `intrinsics.store_defaults(pointer)`, in place, so a relative pointer in the struct stays
where it's stored; the memory from an allocator is zeroed, which is the rest.

Structs can also be included in other structs, including all the fields and allowing implicit casting.

```
MyVec2 :: struct {
    x : f32,
    y : f32,
}

MyVec3 :: struct {
    using MyVec2, // Includes x, and y
    z : f32,
}

vec_length :: fn(v : MyVec2) -> f32 {
    return sqrt(v.x * v.x + v.y * v.y)
}

foo :: fn() {
    // The included struct is one field of the literal
    vec3 : MyVec3 = MyVec3.{MyVec2.{1, 2}, 3}
    // Works fine, since it contains the vec2 fields explicitly
    vec_length(vec3)
}
```

`using` can also name a field, `using name : type`, for a struct held in place or a pointer to one. Its members can
be used as the struct's own, and the field is still there by its name:

```
Handle :: struct[T] {
    using value : ptr[mut T],
    uses : int,
}

handle.width = 30 // handle.value.width
size :: handle.value // the pointer itself

View :: struct {
    using config : ptr[Config],
}

view.width = 30 // error: Config is reached through a ptr without mut
```

* **Through a pointer,** what's reached can be changed only if the pointer is `ptr[mut T]`, as when it's written out.
* **The struct's own members come first:** a member of the same name in the struct, or included by value, hides one
  reached through a pointer.
* **Only member access** goes through it: a `Handle[Config]` isn't a `ptr[Config]`, so passing one on is written
  `handle.value`.
* A pointer to something without members, like `ptr[int]`, is allowed, and adds nothing, so a generic like `Handle`
  works for any `T`.

Anonymous structs can be defined in another struct by defining them with the `_` name/operator:

```
Foo :: struct {
    // x, y, and z are fields of Foo now
    _ : struct {
        x, y, z : f32,
    },
    w : f32,
}

// The above is equivalent to this

Bar :: struct {
    x, y, z : f32,
}

Foo :: struct {
    using Bar,
    w : f32,
}
```

This is most useful if you want to manipulate things like padding and alignment for just a few fields, or for C-style unions.

To use structs as C-style unions, the `#union` directive can be used.

```
Vector3 :: struct #union {
    _ : struct {
        x, y, z : f32,
    },
    _ : struct {
        r, g, b : f32,
    },
    _ : struct {
        s, t, p : f32,
    },
}

// Vector3 is now the size of one struct containing 3 f32's, but there are 3 different names for each float.

v1 := Vector3.{}
v1.x = 5 // r and s are now also 5, they share the same offset
v1.y = 2 // g and t are now also 2
```

A literal sets the members it names, in order, over zeros, so a later one overwrites what it overlaps:
`Overlay.{word = 0x01020304}`. The other members' defaults are left out once any member is given, since they'd
overwrite it. A constant's literal works the same way, as long as what it gives is numbers, booleans, enums, or
structs and fixed arrays of them, whose bytes are known before the program is linked.

The `using` directive works as well if structs are already defined.

```
Floats :: struct #packed {
    f1, f2 : f32,
}

MoreComplex :: struct #union {
    a : i32,
    _ : struct #packed {
        b1, b2 : i16,
    },
    c : Floats,
    using Floats,
    d : u64,
}
```

Below is a breakdown of the locations that each variable would refer to in MoreComplex.

```
|            bits              |
| 0-15 | 16-31 | 32-47 | 48-63 |
|------|-------|-------|-------|
|      a       |======N/A======|
|------|-------|-------|-------|
|  b1  |  b2   |======N/A======|
|------|-------|-------|-------|
|              c               |
|------|-------|-------|-------|
|     f1       |      f2       |
|------|-------|-------|-------|
|              d               |
|------|-------|-------|-------|
```

### Default Values

A field's default, `= value`, is a compile-time constant of the field's type, worked out where the struct is declared,
with the names that place sees. It can be:

* A literal: an integer, a float, a character for a `char` or `u8` field, a string, or `true` or `false`.
* An enum member, like `.Left`.
* A named constant, of any type the field takes, a struct's literal included. A function named is the field's
  function, so `op : fn(x: int) -> int = twice` calls `twice` until it's set to something else.
* Arithmetic on constants, integers or floats, like `1.0 / 60.0` or `-FLT_MAX`, worked out in the field's type.
* An array literal of constants for a fixed array field, or a field whose type is an alias of one, like `f32.[8, 8]`.
* A struct's literal of constants for a struct field, like `Vec.{1, 2}`.
* For an optional field, any of these for the type it holds, so `limit : i32? = 9` starts holding 9; or `null`, which
  it starts as anyway.
* An array literal of constants, or a named constant array, for a view field, like `levels : u8[] = u8.[7, 8]`. The
  array is in constant memory, which every struct with the default views, so it lasts as long as the program. A
  `mut T[]` field can't default to one, since nothing can change it (E4010).
* For an `any` field, any of these: the value is in constant memory, as a view's array is.

It can't call a function or run code with `#run`, even one a constant could: give the field a constant that does,
like `TABLE :: #run make_table()`, and name it. Each field whose default isn't one of these is reported (E4010), or
E4014 where its type doesn't fit, as `x : int = 0.5` doesn't.

```
FLT_MAX : f32 : 3.40282346638528859812e38
Vec2 :: alias f32[2]

Style :: struct {
    alpha        : f32 = 1,              // an integer literal, as an f32
    delta_time   : f32 = 1.0 / 60.0,
    padding      : Vec2 = f32.[8, 8],
    smallest     : Vec2 = f32.[-FLT_MAX, -FLT_MAX],
    hover_delay  : f32 = 0.30,
}
```

## Types Declared in Functions

A struct, union, enum or alias can be declared inside a function, like one at the top level. It's seen from where
it's declared to the end of its block, by the types and functions declared after it there too, and it hides a type of
the same name from the package while it's seen. Two functions' types with one name are two types.

```
measure :: fn() -> int {
    Point :: struct {
        x : int,
        y : int,
    }
    Line :: struct {
        from : Point,
        to : Point,
    } // made of the one above

    length :: fn(line : Line) -> int {
        // a function declared after them sees them
        return line.to.x - line.from.x
    }
    return length(Line.{from = Point.{x = 1, y = 0}, to = Point.{x = 4, y = 0}})
}
```

In a generic function, each instance has its own, so they can use its generic parameters, like `T[count]` in
`fn[T, count: usize]`. A type declared inside a function can be generic itself, like `Pair :: struct[U] { ... }`, and
used with its arguments, `Pair[int]`, after it; in a generic function, it can use both its own parameters and the
function's.

## Type Aliases

Any type can be given an alias using the `alias` keyword.
Adding the `distinct` keyword tells the compiler to treat this as an entirely different type.

```
feet :: distinct alias f32
meters :: distinct alias f32

meters_to_feet :: fn(m : meters) -> feet {
    /*
     * this wouldn't compile, cannot convert implicitly
     * example : feet : m
     */

    // But this works fine, compiler knows the backing types
    return auto_cast(m * 3.28084)
}
```

`alias` is required after `distinct`. If the type is not distinct, `alias` is optional, and shows that the value is
meant to be a type without spelling out `: type`. These are all the same:

```
my_int :: i32
my_int :: alias i32
my_int : type : i32
```

### Alias Equality
The compiler understands the underlying type of an alias. For type checking, like whether a value can be assigned
or passed without a cast, an alias is the same type as what it aliases, but distinct aliases are considered different.

Let's say we have a few aliases for integer:
```
index :: alias int
ind :: alias index
counter :: distinct alias index

number :: distinct alias int
num :: alias number
age :: distinct alias number
```

As a diagram, they might look like this:
```
            int
           /   \
          /  (distinct)
         /       \
    index         number
    /  \           /  \
   / (distinct)   / (distinct)
  /      \       /      \
ind   counter  num     age

```

This table indicates whether each pair of types would be
considered the "same" type.

|         | int | index |ind | counter | number | num | age |
|---------|-----|-------|----|---------|--------|-----|-----|
| int     | ==  | ==    | == |         |        |     |     |
| index   | ==  | ==    | == |         |        |     |     |
| ind     | ==  | ==    | == |         |        |     |     |
| counter |     |       |    | ==      |        |     |     |
| number  |     |       |    |         | ==     | ==  |     |
| num     |     |       |    |         | ==     | ==  |     |
| age     |     |       |    |         |        |     | ==  |

### Comparing Type Values

Type values (of type `type`) can be compared at compile time, in `#assert` and `#if` too, and at run time. `==` and
`!=` compare them as the table above does: an alias that isn't distinct is the type it names, so `ind == int` is true,
and a distinct one is a type of its own, so `counter == int` is false. `types_are_aliases(a, b)` says the same, for code
that wants to say it's following aliases; it takes type values worked out at run time too, and at compile time,
types written out, like `types_are_aliases(Index[4], int[4])`.

### Generic Aliases

An alias can have generic parameters of its own, in a list after `alias`, to name the instances of a generic type with
some of its arguments fixed:

```
Pair :: struct[A, B] {
    first : A,
    second : B,
}

Named :: alias[V] Pair[string, V]
Twin :: distinct alias[T] Pair[T, T]

SmallRing :: alias[T, capacity : usize] RingBuffer[T, capacity] where Small(capacity)
```

* `Named[int]` is `Pair[string, int]`, and the same type as it, by the rules above. `Twin[int]` is distinct from
  `Pair[int, int]`.
* An alias takes its own generic arguments, not those of what it names: `Named[int, int]` is an error (E4014).
* An alias can have constraints and a `where` clause, like any generic, checked first. What it names checks its own
  constraints too, so `SmallRing[u8, 0]` isn't made because of `RingBuffer`'s `AtLeastOne`, and `SmallRing[u8, 128]`
  because of `Small`.

## Unions

Unions are tagged/discriminated unions. They are be one of a set of values, and know which variant they are. 
These are intended to store values, unlike enums.

For untagged or C-style unions, structs with the `#union` directive can be used instead.

Here are some examples of normal unions:

```
Option :: union[T] {
    None,
    Some(T),
}

Result :: union[T, E] {
    Ok(T),
    Error(E),
}

TechnicallyFine :: union {
    IGuess,
    ThisWorks,
}
```

