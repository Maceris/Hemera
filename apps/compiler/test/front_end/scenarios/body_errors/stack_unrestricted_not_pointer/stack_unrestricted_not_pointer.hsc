package stack_unrestricted_not_pointer

// Only a distinct alias of a pointer is #unrestricted: a view's, a string's or a struct's isn't
Bytes :: distinct alias u8[] #unrestricted

main :: fn() {
    bytes : Bytes
}
