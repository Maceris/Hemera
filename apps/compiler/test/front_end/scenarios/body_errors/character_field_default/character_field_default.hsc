package character_field_default

// A character is the default of a char or u8 field, not an i32's (docs/types.md, Characters)
Mark :: struct {
    number : i32 = 'a',
}

main :: fn() -> i32 {
    mark : Mark
    return mark.number
}
