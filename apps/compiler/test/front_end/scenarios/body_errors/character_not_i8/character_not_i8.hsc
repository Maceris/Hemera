package character_not_i8

// A character converts to a char or a u8, not another integer (docs/types.md, Characters)
main :: fn() -> i8 {
    letter : i8 = 'a'
    return letter
}
