package stack_unrestricted_plain_alias

// A plain alias is the pointer type it names, so it can't say its values never point into the stack
Handle :: alias rawptr #unrestricted

main :: fn() {
    handle : Handle = null
}
