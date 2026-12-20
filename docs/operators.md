# Operators

Operators combine operands into expressions. For binary operations, the operand types must either be identical or implicitly convertible, unless the operand involves shifts or untyped constants.

## Address operators

For an operand `x` of type `T`, the address operation `&x` will generate a pointer `ptr[T]` to `x`.
When `x` is on the stack, the compiler checks that the pointer can't outlive it, see [memory.md](memory.md#pointers-to-the-stack).

For an operand `x` of type `ptr[T]`, the dereference operation `x^` will result in the variable of type `T` pointed to by `x`. If x is an invalid address, such as `null`, dereferencing the pointer will result in platform specific behavior, likely a segmentation fault.

```
x : int = 1
y : ptr[int] = new(int)
z : int = y^

w : rawptr = null
w^ // segfaults, probably
```

## Arithmetic operators

Unary:
```
+                      +x is equivalent to 0 + x
-  negation            -x is equivalent to 0 - x
~  bitwise complement  ~x is equivalent to m ~ x where m is "all bits set to 1" for unsigned x
                                                 and m = -1 for signed x
```

Binary:
```
+   addition                 integers, enums, floats, complex values, quaternions, vectors, arrays, matrices, constant strings
-   subtraction              integers, enums, floats, complex values, quaternions, vectors, arrays, matrices
*   multiplication           integers, floats, complex values, quaternions, vectors, arrays, matrices
/   division                 integers, floats, complex values, quaternions, vectors, arrays
%   modulus (truncated)      integers, arrays of integers
%%  remainder (floored)      integers, arrays of integers

&   bitwise AND              integers, enums
|   bitwise OR               integers, enums
~   bitwise XOR              integers, enums
<<  left shift               integer << integer >= 0
>>  right shift (arithmetic) integer >> integer >= 0
>>> right shift (logical)    signed integer >>> integer >= 0
```

On arrays, `+ - * / % %%` work element by element ([Arrays as Vectors](types.md#arrays-as-vectors)). On matrices, `+`
and `-` do, and `*` is the matrix product, or a matrix times an array or a number ([Matrices](types.md#matrices)).

Except for shift operations, if one operand is an untyped constant
and the other operand is not, the constant is implicitly converted to
the type of the other operand (if possible).

`~` of an untyped constant is worked out in the type it's used as, so `x & ~MASK`, with `x` a `u64` and `MASK :: 0xff`,
clears `x`'s low byte: there `~MASK` is `0xffff_ffff_ffff_ff00`, and in a `u8` it's `0`. It fits a type when what it
flips does, so `~0x1ff` is an error in a `u8`. Alone, like `NOT_MASK :: ~0xff`, it's the untyped `-256`, which a
signed type takes as it is and an unsigned one doesn't.

In a shift expression, the right operand must have an unsigned integer type
or be an untyped constant that will be implicitly converted to
an unsigned integer.

If the left operand of a non-constant shift expression is an
untyped constant, it is first implicitly converted to the type it would
assume if the shift expression were replaced by the left operand alone.

Normal right-shifts (`>>`) for signed integers will fill displaced bits with the current sign bit.
In order to have signed integers always fill the displaced bits with 0 when shifting right, the
`>>>` operator must be used.

A shift by the operand's bit width or more shifts every bit out: `<<`, `>>>` and `>>` of an unsigned integer give 0,
and `>>` of a signed integer gives 0 or -1, its sign in every bit, as a shift by one less than the width does. With a
`u64` `x`, `x << 64` is 0, and so is a `u8` shifted by 256; the amount isn't taken modulo the width, as the CPU's own
shift instructions take it. An amount that's a constant below the width costs nothing; any other is compared with
the width first. On arrays and vectors, each lane is shifted this way.

For two integers `x` and `y`, the integer quotient `q = x/y` (truncated towards zero) and modulus 
`m = x%y` satisfies the following relationship

```
x = q * y + m    and |q| < |y|
``` 

For two integers `x` and `y`, the integer quotient `q = x/y` and remainder `r = x %% y` satisfies the following relationship:

```
r = x - y * floor(x / y)
```

The exception is when `x` is the signed type's minimum, like -2147483648 for an `i32`: `x / -1` would be one past the
largest value, so it wraps to `x` itself, as `+`, `-` and `*` wrap (see [Integer overflow](#integer-overflow)), and
`x % -1` and `x %% -1` are 0.

The divisor for division, modulus, and remainder must not be zero if constant (an error). If it's zero at run time, the
program ends through `context.assertion_handler`, as a failed `assert` does, with the message `integer division by
zero` and where the division is; the hosted programs' handler writes the stack that led there too:

```
assertion failed: integer division by zero
    at main.hsc:24:22, in main
    ...
```

The check is a comparison and a branch. It's left out where the divisor is a constant other than 0 and -1, and where
the bounds checks (see [Bounds Checking](types.md#bounds-checking)) prove it's at least 1, from what they know of
integers, like after `if d > 0`, after `if d != 0` for an unsigned `d`, or in `for i in 1..<n`. The handling of -1 is
left out too when they also prove the divisor is at most what its type holds. For a type narrower than 64 bits, being
at least 1 isn't enough on its own, since a larger value converted to it could become 0. LLVM's optimizer leaves out
more checks where it can see the divisor isn't 0. A function with `#no_context` has no handler to call, so there it
traps. On arrays (see [Arrays as Vectors](types.md#arrays-as-vectors)), a 0 in any element ends the program; integer
division isn't on `vector` types yet (see [Vectors](types.md#vectors)).

## Assignment operators

```
=    assignment                a = b assigns a to the value of b
+=   addition                  a += b is a = a + b
-=   subtraction               a -= b is a = a - b
*=   multiplication            a *= b is a = a * b
/=   division                  a /= b is a = a / b
%=   modulus (truncated)       a %= b is a = a % b
%%=  remainder (floored)       a %%= b is a = a %% b

&=   bitwise AND               a &= b is a = a & b
|=   bitwise OR                a |= b is a = a | b
~=   bitwise XOR               a ~= b is a = a ~ b
<<=  left shift                a <<= b is a = a << b
>>=  right shift (arithmetic)  a >>= b is a = a >> b
>>>= right shift (logical)     a >>>= b is a = a >>> b

&&=  logical AND               a &&= b is a = a && b
||=  logical OR                a ||= b is a = a || b
```

Multiple values can be assigned in one expression, for example `a, b, c = 1` will set all of the values to 1, and `a, b = b, a` will swap the 2 values. A swizzle with no letter repeated, like `v.xy`, is the list of its elements here, so `v.xy = v.yx` swaps two of an array's elements (see [types.md](types.md#arrays-as-vectors)). 

These evaluate independently/concurrently, as explained in this example:

```
x : int = 2
y : int = 3

x, y += y, x
/*
 * both values are 5 here.
 * It does NOT do x += y and then y += x, which would give x = 5 and y = 8
 */
```

If there are multiple values being assigned, the number of values on the right must either be equal to the number on the left, or 1. For example,
`a = b, c` is NOT valid, but `a, b = c` and `a, b = c, d` are valid.

Functions that return multiple values count as that number of values.
Things like `a, b, c = get_two_values(), 3` are fine.

Assignment operators can be chained, and will be evaluated from right to left.

Here is an somewhat unhinged example:

```
x : int = 3
y : int = 2
z : int = 1

x, y = y, x = z, y
/*
 * Assigns y to z(which is 1), and x to y(which is 2)
 * Then swaps x and y, so here x = 1 and y = 2
 */

x, y <<= y, x += 3 * 1 - 1
/*
 * Adds 2 to both x and y, so x = 3 and y = 4
 * Then shifts x(3) left by y(4), and y(4) left by x(3)
 * So here x = 48 and y = 32.
 */

/*
 * I'm begging you to not write code like this
 * The compiler will satisfy your dark desires but I am not happy about it
 */
```

An assignment's right side is evaluated before its left, so a call on the left runs after every call on the right.
When both are given the address of the same variable, the right one changes it before the left one sees it, which is
warned of (W4003):

```
// begin starts a message in out, and append adds data after what out holds: here append runs first
begin(&out)^ = .Named(append(&out, name)) // W4003

// Call the left side's first, and assign through what it gives
message :: begin(&out)
message^ = .Named(append(&out, name))
```

As an expression, the result is considered to be the final value after
being assigned to the left-most side.

## Casting operators

```
cast[T](value)      converts a value to a compatible type T
bit_cast[T](value)  does a bit cast conversion from value to type T of the same size
auto_cast(value)    automatically converts the value to the necessary type, if possible
```

Note that `auto_cast` is intended for prototypes, and generally discouraged. But we aren't the casting police.

An address, a pointer or a function value, casts only to and from what can hold one: an integer, an enum, or another
address. A float, a `bool` or a `char` isn't one, so `cast[ptr[u8]](1.5)` or `cast[bool](pointer)` is an error (E4020);
whether a pointer is null is `pointer != null`, and a float's bits are `bit_cast`'s. An untyped constant cast to an
address is checked as its own type, so `cast[ptr[u8]](0x1000)` works and `cast[ptr[u8]]("text")` doesn't.

A float cast to an integer type drops its fraction, rounding toward zero, and saturates: a value past the type's range
is its least or its most, an infinity too, and a NaN is 0, so `cast[u8](300.0)` is 255, `cast[i32](-1e30)` is
-2147483648 and `cast[i32](nan)` is 0, at compile time as at run time. Code that has proved its values are in range,
like a hot loop that already clamps, can use `intrinsics.to_integer_unchecked[T](x)`, which skips those checks and
gives a value it can't rely on outside the range.

Since the value is already in parentheses, the result of a cast can be used directly, without wrapping the cast in
more parentheses like C needs:

```
members :: cast[ptr[TypeInfoStruct]](info).members
first_byte :: cast[ptr[u8]](data)^
cast[ptr[mut u32]](register)^ = 1
```

## Comparison operators

```
== equal
!= not equal
>  greater than
>= greater than or equal to
<  less than
<= less than or equal to
```

Fixed arrays, structs and tagged unions take `==` and `!=`, comparing every part ([types.md](types.md#equality)).
Complex numbers and quaternions only take `==` and `!=`, since they have no order
(see [types.md](types.md#complex-numbers-and-quaternions)).

## Function operators
```
|> pipe operator for function chaining
```

### Pipe operator
The pipe operator takes output from one function and provides it as input for another.

By default it will provide all output, in order, at the start of the next functions arguments.

```
get_string :: fn() -> string {
    /* ... */
}
uppercase :: fn(a : string) -> string {
    /* ... */
}
append :: fn(a : string, b : string) -> string {
    /* ... */
}

example :: fn() {
    get_string()
        |> uppercase() // Provided the output from get_string()
        |> append("Second argument")
}
```

Any additional arguments to functions must be provided explicitly if it has more arguments than will be supplied
by the previous function.

If any arguments are explicitly provided, they are considered to come after any inputs from the previous function.
Additionally, all arguments from the previous function must be used.

```
get_1_string :: fn() -> string {
    /* ... */
}
get_2_strings :: fn() -> (string, string) {
    /* ... */
}
append :: fn(a : string, b : string) -> string {
    /* ... */
}

example :: fn() {
    get_1_string() |> append() // Error: needs a second argument

    get_1_string() |> append("2nd arg") // Fine

    get_2_strings() |> append() // Fine

    get_2_strings() |> append("Last argument?") // Error: too many arguments (attempting to provide 3)
}
```

In order to specify a more complex pattern or use fewer results, the "_" placeholders can be used to indicate positions to fill.
These placeholders will be filled out using the results of the previous function, in order. Anything not used will be ignored.
If there are N placeholders, there must be at least N results from the previous function to use or it is an error.

```
foo :: fn() -> (int, bool, string) {
    /* ... */
}
bar :: fn(a : int, b : string, c : bool) {
    /* ... */
}

example :: fn() {
    foo() |> bar(_, "Example", _) // Provided only the first 2 outputs

    foo() |> bar(_, "Example", false) // Provided only the first output

    foo() |> bar($1, "Example", false) // Equivalent to the previous example
}
```

Should more granular control over the ordering or usage be required, outputs are referred by number with a $ prefix.
`$1` would be the first return value from the previous function, `$2` the second, and so on.

```
foo :: fn() -> (int, bool) {
    /* ... */
}
bar :: fn(a : int, b : bool) -> (int, bool, string) {
    /* ... */
}
baz :: fn(a : bool, b : string, c : int) -> string {
    /* ... */
}

example :: fn() {
    result : string = foo()
        |> bar() // Passed two arguments
        |> baz($2, "Example", $1) // Reorders output, ignores third result
}
```

## Logical operators

```
&&  logical AND
||  logical OR
!   logical NOT
```

## Optional operators

There are built in operators for optional types (`T?`), and for results (`Result[T, E]`), which `?`, `or_else`,
`or_return`, `or_break` and `or_continue` take as they take optionals, an `Error` as a `None`.

```
is_none      a is_none      evaluates to true if the optional does not have a value, or false if it does
is_some      a is_some      evaluates to true if the optional value a is some value, or false if it is not
is_error     a is_error     evaluates to true if the result a holds an error, or false if it holds a value
is_ok        a is_ok        evaluates to true if the result a holds a value, or false if it holds an error
or_break     a or_break     breaks if an optional is not present, otherwise evaluates to the value
or_continue  a or_continue  continues if an optional is not present, otherwise evaluates to the value
?            a?             evaluates to an optionals value if present, or returns an empty optional if not
or_else      a or_else b    evaluates to an optionals value if present, or the provided default if not
or_return    a or_return b  evaluates to an optionals value if present, or returns a default value if not
```

What `?` unwraps can be read on from directly: `f()?.x` is `(f()?).x`, the member `x` of `f()`'s value, or `f()`'s
error or nothing returned first; so are an element, `f()?[1]`, and a chain, `f()?.to.y`.

Some examples of usage:
```
example :: fn() -> i32 {
    foo : i32? = some_function()
    
    if foo is_some {
        println("Foo exists")
    }

    if foo is_none {
        println("This should have been an else")
    }
    
    // Will be the value of foo if the value is present, or 5 if not
    bar : i32 = foo or_else 5

    // Will result in the value of foo if there is one, or return 10 immediately if not
    baz :: foo or_return 10

    //...
}

example_2 :: fn() {
    option : i32? : some_function()
    
    // If a function does not have a return value, void is used (like a normal return would have).
    // The value is always required, so a bare or_return is an error.
    bar :: option or_return void
    //...

    loop {
        if some_function() or_continue == 3 {
            println("These can be used in expressions")
        }

        foo : ExampleType : another_function() or_break

        // ...
    }
}
```

`or_else` also takes a block: statements to run when there's nothing to unwrap. Since the expression's value is then
the unwrapped one, the block has to leave, by `return`, `break`, `continue` or a call that never returns. On a
`Result[void, E]`, where nothing is unwrapped, the block may go on instead.

```
window :: find_window(name) or_else {
    log_warn("no window named", name)
    return void
}
```

## Other operators

```
..   for use in defining resizable arrays, and creating array views
..=  inclusive range
..<  half-open range
```

## Result operators

There are built in operators for result types.

```
or_break     a or_break     breaks if the result is an error, otherwise evaluates to the value
or_continue  a or_continue  continues if the result is an error, otherwise evaluates to the value
?            a?             evaluates to the Ok value if present, or returns the error value if not
or_else      a or_else b    evaluates to the Ok value if present, or the provided default if it was an error
or_return    a or_return b  evaluates to the Ok value if present, or returns a default value if was an error
```

```
MyError :: enum {
    OutOfCheese,
    BreadBurnt,
    TooManyWasps,
}

f1 :: fn() -> Result[bool, MyError] {
    // ... return a bool or error
}

f2 :: fn() -> Result[string, MyError] {
    result : bool : f1()? // could return here
    if result {
        return .Ok("test")
    }
    return .Ok("value")
}
```

### Results with Nothing on Success

`Result[void, E]` is the result of something that either works or fails with an `E`, with nothing to give back when
it works. Its `Ok` holds no value, so it's written `.Ok`, like `.None`, and matched with `case Ok`. Each operator
keeps its meaning, with nothing as the value it evaluates to:

```
a?               returns the error from the function, otherwise nothing; used as a statement
a or_return b    returns b if a is an error, otherwise nothing
a or_break       breaks if a is an error
a or_continue    continues if a is an error
a or_else b      does b if a is an error: a call that returns nothing, or one that never returns
```

```
map_page :: fn(table : ptr[mut PageTable], page : Page) -> Result[void, MapError] {
    reserve_tables(table)?
    install(table, page)?
    return .Ok
}

unmap(page) or_else log_warn("the page wasn't mapped")
```

# Operator Details

## Operator precedence

```
Precedence   Operator
    12       cast  auto_cast  bit_cast  |>  .  []
    11       +  -  ~  !  ?  (unary versions)
    10       ()
     9       *  /  %  %%  &  <<  >>  >>>
     8       +  -  |  ~
     7       ==  !=  <  >  <=  >=
     6       is_none  is_some  is_ok  is_error
     5       &&
     4       ||
     3       ..=  ..<
     2       if  or_break  or_continue  or_else  or_return
     1       = += &&= &= |= ~= /= <<= %= *= ||= %%= >>= >>>= -=
```

`is_none`, `is_some`, `is_ok` and `is_error` bind tighter than `&&` and `||`, so `a is_error || b is_none` tests `a`
and `b` each on its own. Their operand is anything a comparison's can be, like `lookup(key) is_none` or
`entry.result is_ok`; a test of a comparison, or of another test, needs parentheses.

Unary operators have the highest precedence.

Binary operators of the same precedence are evaluated left to right.
For example, `a / b * c` is evaluated as `(a / b) * c`.

An expression in parentheses can be followed by `.`, `[]` and `^` like a name can: `(a + b).count`,
`(cast[ptr[Header]](address))^.size`.

## Line breaks

Line breaks mean nothing, and there are no semicolons. An expression keeps going for as long as the next token can
continue it, so these are each one expression, not two statements:

```
total = a + b - offset // total = a + b - offset

value :: lookup() & mask // value :: lookup() & mask

reset()(callback)() // reset()(callback)(): calls what reset returns, then what that returns
```

A statement that only computes a value and throws it away would be pointless, so the combined reading is almost always
what was meant. A new statement can't start with a token that would continue the previous expression, like `-`, `(`,
`[`, `.` or `&`. Keywords like `case`, `return` and `if` always start something new.

## Integer overflow

For unsigned integers, the operators `+`, `-`, `*`, and `<<` are computed modulo 2^n, where n is the 
bit width of the unsigned integer's type. This means that the high bit are discarded upon overflow, 
and integer values will wrap around.

For signed integers, the operators `+`, `-`, `*`, `/`, and `<<` are computed as determined by the
two's complement binary representation of the integer value. Overflow will not cause a runtime panic.
For example, `x < x + 1` cannot be assumed to always be true.

Whether `+`, `-` or `*` would overflow is told by `intrinsics.add_overflows(a, b)`, `subtract_overflows` and
`multiply_overflows`, signed or not as the operands' type is, from LLVM's `*.with.overflow`: one instruction and a flag,
with the operation beside it sharing the work. `std:math`'s `checked_add`, `checked_subtract` and `checked_multiply`
give the result as an optional, null when it would overflow:

```
total := checked_add(a, b) or_return .Error(.TooBig)
```

## Floating-point operators

For floating-point, complex, quaternion, or other floating-point embedded types:

* `+x` is the same as `x`
* `-x` is the negation of `x`

Division by zero on floating point operates as defined in IEEE-754: it gives an infinity or a NaN, never ends the
program.

Implementations may use fused operations that combine multiple floating-point operations into a single one,
even if that produces a different result from the value obtained from individually executing and 
rounding results from instructions.
