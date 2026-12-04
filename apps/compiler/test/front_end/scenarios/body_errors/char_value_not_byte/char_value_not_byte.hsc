package char_value_not_byte

// Only a character constant converts to a u8; a char value needs a cast (docs/types.md, Characters)
main :: fn(letter: char) -> u8 {
    byte : u8 = letter
    return byte
}
