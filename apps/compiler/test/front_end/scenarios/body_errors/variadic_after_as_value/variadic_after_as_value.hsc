package variadic_after_as_value

LIBC :: #library("c")

printf_int #foreign(LIBC) #link_name("printf") #variadic_after(1) : fn(format : cstring, value : i32) -> i32 : ---

// A function value's type has no place for how C passes the variadic arguments, so it can only be called
main :: fn() -> i32 {
    printer :: printf_int
    return printer("%d", 1)
}
