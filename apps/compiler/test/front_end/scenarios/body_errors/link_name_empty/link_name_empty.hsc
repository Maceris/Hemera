package link_name_empty

// An #export's #link_name names a symbol, which can't be empty
helper #export #link_name("") :: fn() -> u32 {
    return 0
}
