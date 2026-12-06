package variadic_after_not_foreign

// #variadic_after describes how C passes a #foreign function's arguments, so a Hemera function can't have it
helper #variadic_after(1) :: fn(a : i32, b : i32) -> i32 {
    return a + b
}
