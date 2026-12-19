package stack_scoped_loaded

/*
 * What's loaded through a pointer to a #scoped struct, given back, is what the struct holds: here a view of bytes on
 * this function's stack, which can't be returned.
 */
Parser :: struct #scoped {
    input : u8[],
}

rest :: fn(parser: ptr[Parser]) -> u8[] {
    return parser.input
}

rest_of_stack :: fn() -> u8[] {
    bytes : u8[16]
    parser := Parser.{input = bytes[0..<bytes.count]}
    return rest(&parser)
}
