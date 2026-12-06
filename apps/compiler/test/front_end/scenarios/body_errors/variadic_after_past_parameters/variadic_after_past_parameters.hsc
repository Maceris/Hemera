package variadic_after_past_parameters

LIBC :: #library("c")

// Three fixed parameters, of two
printf_one #foreign(LIBC) #link_name("printf") #variadic_after(3) : fn(format : cstring, value : i32) -> i32 : ---
