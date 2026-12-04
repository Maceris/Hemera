/*
 * docs/types.md, Characters: a character literal, or a constant of one, is a char where nothing else decides and a u8
 * where one is wanted, without a cast. Each check that fails gives its own exit code, and 42 is all of them passing.
 */
package character_bytes

SLASH :: '/'

Header :: struct {
    mark : u8 = 'H',
    slash : u8 = SLASH,
    letter : char = 'c',
}

wants_byte :: fn(b : u8) -> u8 {
    return b
}

same :: fn[T](x : T) -> T {
    return x
}

main :: fn() -> int {
    // A byte compares with a character and a constant of one
    slashes := 0
    for byte in string_bytes("a/b/c") {
        if byte == '/' && byte == SLASH {
            slashes += 1
        }
    }
    if slashes != 2 { return 1 }
    // Taken as a u8 by an assignment, an argument, an optional and a field's default
    b : u8 = 'z'
    if b != 122 { return 2 }
    if wants_byte('a') != 97 || wants_byte('\0') != 0 || wants_byte('\\') != 92 { return 3 }
    maybe : u8? = 'y'
    if (maybe or_else 0) != 121 { return 4 }
    header : Header
    if header.mark != 72 || header.slash != 47 || header.letter != 'c' { return 5 }
    // A char where nothing else decides, a generic's too
    letter := 'q'
    held : ptr[char] = &letter
    deduced := same('x')
    also : ptr[char] = &deduced
    if held^ != 'q' || also^ != 'x' { return 6 }
    // A match on a byte, its cases characters
    picked := 0
    match b {
        case 'a' => picked = 1
        case 'z' => picked = 2
        case _ => picked = 3
    }
    if picked != 2 { return 7 }
    // A cast to a wider integer goes through char, as before
    if cast[u32]('A') != 65 { return 8 }
    return 42
}
