package or_else_block_continues

find :: fn(n : i32) -> ptr[i32]? {
    return null
}

f :: fn() -> i32 {
    // The block runs when there's nothing to unwrap, so it has to leave
    x :: find(1) or_else {
        n := 1
        n += 1
    }
    return x^
}
