package variadic_after_narrow

LIBC :: #library("c")

// C promotes a variadic char to an int, which printf reads, so a u8 there would be read wrong
printf_byte #foreign(LIBC) #link_name("printf") #variadic_after(1) : fn(format : cstring, value : u8) -> i32 : ---
