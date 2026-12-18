package writes_nothing_not_foreign

Counter :: struct {
    count : usize,
}

// What a function with a body writes is worked out from it, so only a #foreign function can be trusted with #writes_nothing
bump #writes_nothing :: fn(counter : ptr[mut Counter]) {
    counter.count += 1
}
