package stack_unrestricted_handle

// An #unrestricted handle never points into the stack, so a pointer to a local can't be made one
Handle :: distinct alias rawptr #unrestricted

main :: fn() {
    x := 5
    handle := cast[Handle](&x)
}
