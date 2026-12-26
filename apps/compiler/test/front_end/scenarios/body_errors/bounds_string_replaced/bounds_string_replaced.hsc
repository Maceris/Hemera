package bounds_string_replaced

// A variable's string is another once it's assigned, no longer as long as the literal it started as
main :: fn(name: string) -> char {
    text := ".library"
    first :: text[7]
    text = name
    return if first == 'y' { text[7] } else { first }
}
