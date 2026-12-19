/*
 * A struct field's default is any constant (docs/types.md, Default Values): beyond integers, booleans and enum members, a
 * float or string literal, or a function or a constant named, of any type, here or in another package. Run with
 * hemera --test.
 */
package field_defaults

import runtime from "base:runtime"
import testing from "std:testing"

twice :: fn(x: int) -> int {
    return x * 2
}

NAME :: "abc"
SCALE : f32 : 0.25
Point :: struct {
    x : int,
    y : int,
}
ORIGIN :: Point.{x = 3, y = 4}

Config :: struct {
    scale : f64 = 1.5,
    offset : f32 = -2.5,
    name : string = "config",
    named : string = NAME,
    small : f32 = SCALE,
    on : bool = true,
    count : int = 7,
    op : fn(x: int) -> int = twice,
    at : Point = ORIGIN,
}

defaults_fields_to_floats_and_strings #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    config :: Config.{}
    testing.expect_eq(t, config.scale, 1.5, "an f64 field defaults to its float literal")
    testing.expect_eq(t, config.offset, -2.5, "an f32 field defaults to a negated float literal")
    testing.expect_eq(t, config.name, "config", "a string field defaults to its string literal")
    testing.expect_eq(t, config.named, "abc", "a string field defaults to the string constant it names")
    testing.expect_eq(t, config.small, 0.25, "an f32 field defaults to the f32 constant it names")
    testing.expect(t, config.on, "a bool field defaults to true")
    testing.expect_eq(t, config.count, 7, "an int field defaults to its integer")
    return .Ok
}

defaults_fields_to_functions_and_structs #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    config :: Config.{}
    testing.expect_eq(t, config.op(4), 8, "a function field defaults to twice, which it names")
    testing.expect_eq(t, config.at.x, 3, "a struct field defaults to the constant ORIGIN, x and all")
    testing.expect_eq(t, config.at.y, 4, "a struct field defaults to the constant ORIGIN, y and all")
    return .Ok
}

keeps_given_fields_and_defaults_the_rest #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    given :: Config.{name = "given", count = 1}
    testing.expect_eq(t, given.name, "given", "a string given keeps what it's given")
    testing.expect_eq(t, given.count, 1, "an int given keeps what it's given")
    testing.expect_eq(t, given.named, "abc", "a string not given has its default")
    testing.expect_eq(t, given.scale, 1.5, "a float not given has its default")
    return .Ok
}

defaults_a_variables_starting_value #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    zeroed : Config
    testing.expect_eq(t, zeroed.named, "abc", "a variable declared without a value starts with the string default")
    testing.expect_eq(t, zeroed.op(5), 10, "a variable declared without a value starts with the function default")
    return .Ok
}


// Beyond literals and names: arithmetic on constant floats, and array and struct literals of constants (docs/types.md, Default Values)
FLT_MAX : f32 : 3.40282346638528859812e38
PADDING :: 8.0
Vec2 :: alias f32[2]

Style :: struct {
    fringe_scale : f32 = 1,
    mouse_double_click_time : f32 = 0.30,
    delta_time : f32 = 1.0 / 60.0,
    negated : f64 = -(PADDING * 2),
    window_padding : Vec2 = f32.[8.0, 8.0],
    whole_padding : Vec2 = f32.[8, 6],
    smallest : Vec2 = f32.[-FLT_MAX, -FLT_MAX],
    counts : int[3] = int.[1, 2, 3],
    at : Point = Point.{5, 6},
}

defaults_fields_to_constant_expressions #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    style := Style.{}
    testing.expect_eq(t, style.fringe_scale, 1.0, "an f32 field defaults to its integer literal")
    testing.expect_eq(t, style.mouse_double_click_time, 0.30, "an f32 field defaults to its float literal")
    testing.expect_eq(t, style.delta_time, 1.0 / 60.0, "an f32 field defaults to a quotient of floats")
    testing.expect_eq(t, style.negated, -16.0, "an f64 field defaults to arithmetic on a named float")
    return .Ok
}

defaults_fields_to_array_and_struct_literals #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    style := Style.{}
    testing.expect_eq(t, style.window_padding[0], 8.0, "an alias of f32[2] defaults to its array literal's first")
    testing.expect_eq(t, style.window_padding[1], 8.0, "an alias of f32[2] defaults to its array literal's second")
    testing.expect_eq(t, style.whole_padding[0], 8.0, "integer elements become f32s")
    testing.expect_eq(t, style.whole_padding[1], 6.0, "each element in place")
    testing.expect_eq(t, style.smallest[0], -FLT_MAX, "a negated named f32 constant in an array literal")
    testing.expect_eq(t, style.smallest[1], -FLT_MAX, "and its second element")
    testing.expect_eq(t, style.counts[2], 3, "an int[3] defaults to its array literal")
    testing.expect_eq(t, style.at.x, 5, "a struct field defaults to a struct literal of constants")
    testing.expect_eq(t, style.at.y, 6, "and all its members")
    return .Ok
}

defaults_constant_expressions_everywhere #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    zeroed : Style
    testing.expect_eq(t, zeroed.delta_time, 1.0 / 60.0, "a variable declared without a value starts with the quotient")
    testing.expect_eq(t, zeroed.window_padding[1], 8.0, "and with the array literal")
    made :: runtime.new(Style)
    defer runtime.free(made)
    testing.expect_eq(t, made.smallest[0], -FLT_MAX, "new's value starts with the array literal")
    given :: Style.{delta_time = 0.5}
    testing.expect_eq(t, given.delta_time, 0.5, "a float given keeps what it's given")
    testing.expect_eq(t, given.window_padding[0], 8.0, "an array not given has its default in a constant's literal")
    return .Ok
}
