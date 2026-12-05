package link_name_alone

// #link_name only renames the symbol of a #foreign or an #export
helper #link_name("other") :: fn() -> u32 {
    return 0
}
