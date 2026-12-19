package constant_field_defaults

/*
 * Field defaults beyond integer forms (docs/types.md, Default Values): float literals, arithmetic on constant floats,
 * and array literals of constants, for a fixed array field and one whose type is an alias of a fixed array.
 */

FLT_MAX : f32 : 3.40282346638528859812e38
PADDING :: 8.0
Vec2 :: alias f32[2]

Inner :: struct {
    a : f32,
    b : f32,
}

IO :: struct {
    fringe_scale : f32 = 1,
    mouse_double_click_time : f32 = 0.30,
    delta_time : f32 = 1.0 / 60.0,
    negated : f64 = -(PADDING * 2),
    window_padding : Vec2 = f32.[8.0, 8.0],
    whole_padding : Vec2 = f32.[8, 8],
    smallest : Vec2 = f32.[-FLT_MAX, -FLT_MAX],
    counts : int[3] = int.[1, 2, 3],
    inner : Inner = Inner.{1.5, PADDING / 4},
}

main :: fn() -> f32 {
    io := IO.{}
    return io.delta_time + io.window_padding[0] + io.smallest[1] + io.inner.b
}
