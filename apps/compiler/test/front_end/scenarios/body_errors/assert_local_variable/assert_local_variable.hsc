package assert_local_variable

// #assert sees a function's constants, but a variable's value isn't known while compiling
twice :: fn(i : usize) -> usize {
    v := i * 2
    #assert v == 2
    return v
}
