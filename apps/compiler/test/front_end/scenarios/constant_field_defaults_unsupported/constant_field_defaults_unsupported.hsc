package constant_field_defaults_unsupported

/*
 * Each field whose default isn't a constant of its type is reported, not only the first (docs/types.md, Default
 * Values): a call, compile-time code, a float for an int, an array literal that doesn't fit, a view that could change
 * its array, and a string for an optional integer.
 */

half :: fn() -> f32 {
    return 0.5
}

Bad :: struct {
    called : f32 = half() * 2,
    ran : f32 = #run half(),
    fine : f32 = 1.0 / 3.0,
    whole : int = 0.5,
    short : f32[2] = f32.[1, 2, 3],
    writable : mut u8[] = u8.[7, 8],
    optional : i32? = "nine",
}

main :: fn() -> f32 {
    bad := Bad.{}
    return bad.fine
}
