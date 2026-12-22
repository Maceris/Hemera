/*
 * #foreign functions taking and giving structs by value, from structs.c beside this, built by a C compiler into the
 * library hemera_test_structs, which the program is linked with: each struct is passed as C's own convention passes
 * it. main gives 42 when C gets and gives every value, or the number of the first check that fails.
 */

package foreign_struct_by_value

STRUCTS :: #library("hemera_test_structs")

Point :: struct {
    x : i32,
    y : i32,
}

Bytes3 :: struct {
    a : u8,
    b : u8,
    c : u8,
}

Vec2 :: struct {
    x : f32,
    y : f32,
}

Vec3 :: struct {
    x : f32,
    y : f32,
    z : f32,
}

Double2 :: struct {
    x : f64,
    y : f64,
}

Double4 :: struct {
    x : f64,
    y : f64,
    z : f64,
    w : f64,
}

Mixed :: struct {
    a : i64,
    b : f64,
}

Int3 :: struct {
    a : i32,
    b : i32,
    c : i32,
}

Long3 :: struct {
    a : i64,
    b : i64,
    c : i64,
}

Arrayed :: struct {
    f : f32[2],
    i : i32,
}

Nested :: struct {
    p : Point,
    w : f32,
}

Text :: struct {
    text : cstring,
    count : i64,
}

Flags :: struct {
    on : bool,
    level : u8,
    delta : i16,
}

Small :: struct {
    f : f32,
    c : i8,
}

Either :: struct #union {
    f : f32,
    i : i32,
}

hs_point #foreign(STRUCTS)   : fn(p : Point) -> i64   : ---
hs_bytes3 #foreign(STRUCTS)  : fn(b : Bytes3) -> i64  : ---
hs_vec2 #foreign(STRUCTS)    : fn(v : Vec2) -> f64    : ---
hs_vec3 #foreign(STRUCTS)    : fn(v : Vec3) -> f64    : ---
hs_double2 #foreign(STRUCTS) : fn(v : Double2) -> f64 : ---
hs_double4 #foreign(STRUCTS) : fn(v : Double4) -> f64 : ---
hs_mixed #foreign(STRUCTS)   : fn(m : Mixed) -> f64   : ---
hs_int3 #foreign(STRUCTS)    : fn(v : Int3) -> i64    : ---
hs_long3 #foreign(STRUCTS)   : fn(v : Long3) -> i64   : ---
hs_arrayed #foreign(STRUCTS) : fn(v : Arrayed) -> f64 : ---
hs_nested #foreign(STRUCTS)  : fn(n : Nested) -> f64  : ---
hs_text #foreign(STRUCTS)    : fn(t : Text) -> i64    : ---
hs_flags #foreign(STRUCTS)   : fn(f : Flags) -> i64   : ---

hs_make_point #foreign(STRUCTS)   : fn(x : i32, y : i32) -> Point                   : ---
hs_make_bytes3 #foreign(STRUCTS)  : fn(a : u8) -> Bytes3                            : ---
hs_make_vec2 #foreign(STRUCTS)    : fn(x : f32) -> Vec2                             : ---
hs_make_vec3 #foreign(STRUCTS)    : fn(x : f32) -> Vec3                             : ---
hs_make_double2 #foreign(STRUCTS) : fn(x : f64) -> Double2                          : ---
hs_make_double4 #foreign(STRUCTS) : fn(x : f64) -> Double4                          : ---
hs_make_mixed #foreign(STRUCTS)   : fn(a : i64, b : f64) -> Mixed                   : ---
hs_make_int3 #foreign(STRUCTS)    : fn(a : i32) -> Int3                             : ---
hs_make_long3 #foreign(STRUCTS)   : fn(a : i64) -> Long3                            : ---
hs_make_arrayed #foreign(STRUCTS) : fn(x : f32, i : i32) -> Arrayed                 : ---
hs_make_nested #foreign(STRUCTS)  : fn(x : i32, w : f32) -> Nested                  : ---
hs_make_flags #foreign(STRUCTS)   : fn(on : bool, level : u8, delta : i16) -> Flags : ---

hs_small #foreign(STRUCTS)       : fn(s : Small) -> f64         : ---
hs_either #foreign(STRUCTS)      : fn(e : Either) -> f64        : ---
hs_make_small #foreign(STRUCTS)  : fn(f : f32, c : i8) -> Small : ---
hs_make_either #foreign(STRUCTS) : fn(f : f32) -> Either        : ---
hs_small_spill #foreign(STRUCTS) : fn(
    a : Double2,
    b : Double2,
    c : Double2,
    d : Double2,
    s : Small,
    e : Either,
    f : f32
) -> f64 : ---

hs_add_long3 #foreign(STRUCTS) : fn(a : Long3, b : Long3, k : i64) -> Long3 : ---
hs_add_vec3 #foreign(STRUCTS) : fn(a : Vec3, b : Vec3) -> Vec3 : ---

// The other way: C calls these, half with a context and half without, with the structs it passes
hs_call_point #foreign(STRUCTS) : fn(f : (fn(p : Point) -> Point #calling_convention(.c))) -> i64 : ---
give_point #calling_convention(.c) :: fn(p : Point) -> Point {
    return Point.{x = p.y, y = p.x + 1}
}

hs_call_bytes3 #foreign(STRUCTS) : fn(f : (fn(b : Bytes3) -> Bytes3 #calling_convention(.c) #no_context)) -> i64 : ---
give_bytes3 #calling_convention(.c) #no_context :: fn(b : Bytes3) -> Bytes3 {
    return Bytes3.{a = b.c, b = b.b, c = b.a}
}

hs_call_vec2 #foreign(STRUCTS) : fn(f : (fn(v : Vec2) -> Vec2 #calling_convention(.c))) -> f64 : ---
give_vec2 #calling_convention(.c) :: fn(v : Vec2) -> Vec2 {
    return Vec2.{x = v.y, y = v.x}
}

hs_call_vec3 #foreign(STRUCTS) : fn(
    f : (fn(a : Vec3, b : Vec3) -> Vec3 #calling_convention(.c) #no_context)
) -> f64 : ---
give_vec3 #calling_convention(.c) #no_context :: fn(a : Vec3, b : Vec3) -> Vec3 {
    return Vec3.{x = a.x + b.x, y = a.y + b.y, z = a.z + b.z}
}

hs_call_double2 #foreign(STRUCTS) : fn(f : (fn(v : Double2) -> Double2 #calling_convention(.c))) -> f64 : ---
give_double2 #calling_convention(.c) :: fn(v : Double2) -> Double2 {
    return Double2.{x = v.y, y = v.x}
}

hs_call_double4 #foreign(STRUCTS) : fn(
    f : (fn(v : Double4, k : f64) -> Double4 #calling_convention(.c) #no_context)
) -> f64 : ---
give_double4 #calling_convention(.c) #no_context :: fn(v : Double4, k : f64) -> Double4 {
    return Double4.{x = v.w, y = v.z, z = v.y, w = v.x * k}
}

hs_call_mixed #foreign(STRUCTS) : fn(f : (fn(m : Mixed) -> Mixed #calling_convention(.c))) -> f64 : ---
give_mixed #calling_convention(.c) :: fn(m : Mixed) -> Mixed {
    return Mixed.{a = m.a + 1, b = m.b * 2.0}
}

hs_call_int3 #foreign(STRUCTS) : fn(f : (fn(v : Int3) -> Int3 #calling_convention(.c) #no_context)) -> i64 : ---
give_int3 #calling_convention(.c) #no_context :: fn(v : Int3) -> Int3 {
    return Int3.{a = v.c, b = v.b, c = v.a}
}

hs_call_long3 #foreign(STRUCTS) : fn(
    f : (fn(a : Long3, b : Long3, k : i64) -> Long3 #calling_convention(.c))
) -> i64 : ---
give_long3 #calling_convention(.c) :: fn(a : Long3, b : Long3, k : i64) -> Long3 {
    return Long3.{a = a.a + b.a + k, b = a.b + b.b + k, c = a.c + b.c + k}
}

hs_call_flags #foreign(STRUCTS) : fn(f : (fn(v : Flags) -> Flags #calling_convention(.c) #no_context)) -> i64 : ---
give_flags #calling_convention(.c) #no_context :: fn(v : Flags) -> Flags {
    return Flags.{on = !v.on, level = v.level * 2, delta = v.delta - 1}
}

hs_call_small #foreign(STRUCTS) : fn(f : (fn(s : Small, e : Either) -> Small #calling_convention(.c))) -> f64 : ---
give_small #calling_convention(.c) :: fn(s : Small, e : Either) -> Small {
    return Small.{f = s.f * e.f, c = s.c - 1}
}

take_integers #calling_convention(.c) :: fn(
    a : i64,
    b : i64,
    c : i64,
    d : i64,
    e : i64,
    f : i64,
    g : i64,
    s : Int3,
    h : i64,
    m : Mixed,
    p : Point
) -> i64 {
    spilled := s.a == 1 && s.b == 2 && s.c == 3 && h == 8 && m.a == 3 && m.b == 0.5 && p.x == 2 && p.y == 1
    return if spilled { a + b * 10 + c * 100 + d * 1000 + e * 10000 + f * 100000 + g * 1000000 } else { 0 }
}

take_floats #calling_convention(.c) :: fn(a : Double4, b : Double4, c : Double2, d : f64, e : Vec2, f : f32) -> f64 {
    first := a.x * 1000.0 + a.y * 100.0 + a.z * 10.0 + a.w
    second := b.x * 1000.0 + b.y * 100.0 + b.z * 10.0 + b.w
    return first + second * 10000.0 + c.x + c.y * 0.5 + d * 0.5 + e.x * 100000000.0 + e.y * 1000000000.0 + cast[f64](f)
}

take_integers_bare #calling_convention(.c) #no_context :: fn(
    a : i64,
    b : i64,
    c : i64,
    d : i64,
    e : i64,
    f : i64,
    g : i64,
    s : Int3,
    h : i64,
    m : Mixed,
    p : Point
) -> i64 {
    spilled := s.a == 1 && s.b == 2 && s.c == 3 && h == 8 && m.a == 3 && m.b == 0.5 && p.x == 2 && p.y == 1
    return if spilled { a + b * 10 + c * 100 + d * 1000 + e * 10000 + f * 100000 + g * 1000000 } else { 0 }
}

take_floats_bare #calling_convention(.c) #no_context :: fn(
    a : Double4,
    b : Double4,
    c : Double2,
    d : f64,
    e : Vec2,
    f : f32
) -> f64 {
    first := a.x * 1000.0 + a.y * 100.0 + a.z * 10.0 + a.w
    second := b.x * 1000.0 + b.y * 100.0 + b.z * 10.0 + b.w
    return first + second * 10000.0 + c.x + c.y * 0.5 + d * 0.5 + e.x * 100000000.0 + e.y * 1000000000.0 + cast[f64](f)
}

hs_call_integers_spill #foreign(STRUCTS) : fn(
    f : (fn(
        a : i64,
        b : i64,
        c : i64,
        d : i64,
        e : i64,
        f : i64,
        g : i64,
        s : Int3,
        h : i64,
        m : Mixed,
        p : Point
    ) -> i64 #calling_convention(.c) #no_context)
) -> i64 : ---
hs_call_floats_spill #foreign(STRUCTS) : fn(
    f : (fn(
        a : Double4,
        b : Double4,
        c : Double2,
        d : f64,
        e : Vec2,
        f : f32
    ) -> f64 #calling_convention(.c) #no_context)
) -> f64 : ---

hs_integers_spill #foreign(STRUCTS) : fn(
    a : i64,
    b : i64,
    c : i64,
    d : i64,
    e : i64,
    f : i64,
    g : i64,
    s : Int3,
    h : i64,
    m : Mixed,
    p : Point
) -> i64 : ---
hs_floats_spill #foreign(STRUCTS) : fn(a : Double4, b : Double4, c : Double2, d : f64, e : Vec2, f : f32) -> f64 : ---
hs_everything #foreign(STRUCTS) : fn(
    p : Point,
    d : Double4,
    l : Long3,
    v : Vec3,
    b : Bytes3,
    i : Int3,
    e : Double2,
    n : i64,
    f : f32
) -> f64 : ---

hs_address #foreign(STRUCTS) : fn(which : i32) -> rawptr : ---

PointValue :: alias fn(p : Point) -> Point #calling_convention(.c)
Vec3Value :: alias fn(a : Vec3, b : Vec3) -> Vec3 #calling_convention(.c) #no_context
MakePoint :: alias fn(x : i32, y : i32) -> Point #calling_convention(.c) #no_context
MakeDouble4 :: alias fn(x : f64) -> Double4 #calling_convention(.c) #no_context
MakeVec2 :: alias fn(x : f32) -> Vec2 #calling_convention(.c) #no_context
TakePoint :: alias fn(p : Point) -> i64 #calling_convention(.c) #no_context
AddLong3 :: alias fn(a : Long3, b : Long3, k : i64) -> Long3 #calling_convention(.c) #no_context
TakeIntegers :: alias fn(
    a : i64,
    b : i64,
    c : i64,
    d : i64,
    e : i64,
    f : i64,
    g : i64,
    s : Int3,
    h : i64,
    m : Mixed,
    p : Point
) -> i64 #calling_convention(.c) #no_context
TakeFloats :: alias fn(a : Double4, b : Double4, c : Double2, d : f64, e : Vec2, f : f32) -> f64 #calling_convention(.c)
    #no_context
TakeEverything :: alias fn(
    p : Point,
    d : Double4,
    l : Long3,
    v : Vec3,
    b : Bytes3,
    i : Int3,
    e : Double2,
    n : i64,
    f : f32
) -> f64 #calling_convention(.c) #no_context

/** From a function without a context, which has no carrier: it calls the value itself. */
added_bare #calling_convention(.c) #no_context :: fn(value : Vec3Value, a : Vec3) -> Vec3 {
    return value(a, a)
}

/** Calls through function values, C's own and Hemera's; 0, or which went wrong. */
calls_through_values :: fn() -> int {
    if cast[TakePoint](hs_address(0))(Point.{x = 7, y = 8}) != 7008 {
        return 80
    }
    made :: cast[MakePoint](hs_address(1))(3, 4)
    if made.x != 3 || made.y != 4 {
        return 81
    }
    // Written where the caller says, on every system
    four :: cast[MakeDouble4](hs_address(2))(1.5)
    by_name :: hs_make_double4(1.5)
    if four.x != by_name.x || four.y != by_name.y || four.z != by_name.z || four.w != by_name.w || four.x == four.w {
        return 82
    }
    // Past the registers, onto the stack
    s :: Int3.{a = 1, b = 2, c = 3}
    m :: Mixed.{a = 3, b = 0.5}
    p :: Point.{x = 2, y = 1}
    integers :: cast[TakeIntegers](hs_address(3))(1, 2, 3, 4, 5, 6, 7, s, 8, m, p)
    if integers != hs_integers_spill(1, 2, 3, 4, 5, 6, 7, s, 8, m, p) || integers < 100000 {
        return 83
    }
    a :: Double4.{x = 1, y = 2, z = 3, w = 4}
    b :: Double4.{x = 5, y = 6, z = 7, w = 8}
    c :: Double2.{x = 1, y = 2}
    e :: Vec2.{x = 3, y = 4}
    floats :: cast[TakeFloats](hs_address(4))(a, b, c, 0.5, e, 0.25)
    if floats != hs_floats_spill(a, b, c, 0.5, e, 0.25) || floats < 12000.0 {
        return 84
    }
    sum :: cast[AddLong3](hs_address(5))(Long3.{a = 1, b = 2, c = 3}, Long3.{a = 10, b = 20, c = 30}, 100)
    sum_by_name :: hs_add_long3(Long3.{a = 1, b = 2, c = 3}, Long3.{a = 10, b = 20, c = 30}, 100)
    if sum.a != sum_by_name.a || sum.b != sum_by_name.b || sum.c != sum_by_name.c || sum.c <= 30 {
        return 85
    }
    l :: Long3.{a = 1, b = 2, c = 3}
    v :: Vec3.{x = 1, y = 2, z = 3}
    bytes :: Bytes3.{a = 1, b = 2, c = 3}
    everything :: cast[TakeEverything](hs_address(6))(p, a, l, v, bytes, s, c, 5, 0.5)
    if everything != hs_everything(p, a, l, v, bytes, s, c, 5, 0.5) || everything < 30000.0 {
        return 86
    }
    two :: cast[MakeVec2](hs_address(7))(2.5)
    two_by_name :: hs_make_vec2(2.5)
    if two.x != two_by_name.x || two.y != two_by_name.y || two.x == 0.0 {
        return 87
    }
    // Hemera's, with a context and without, and from a function without one
    point_value : PointValue = give_point
    turned :: point_value(Point.{x = 1, y = 2})
    if turned.x != 2 || turned.y != 2 {
        return 88
    }
    vec3_value : Vec3Value = give_vec3
    by_value :: vec3_value(v, v)
    vec3_by_name :: give_vec3(v, v)
    if by_value.x != vec3_by_name.x || by_value.y != vec3_by_name.y || by_value.z != vec3_by_name.z || by_value.x == 0.0 {
        return 89
    }
    bare :: added_bare(cast[Vec3Value](hs_address(8)), v)
    bare_by_name :: hs_add_vec3(v, v)
    if bare.x != bare_by_name.x || bare.y != bare_by_name.y || bare.z != bare_by_name.z || bare.x == 0.0 {
        return 90
    }
    // A foreign function itself as a value, called here
    foreign_value : TakePoint = hs_point
    return if foreign_value(p) == 2001 { 0 } else { 91 }
}

main :: fn() -> int {
    // Taken
    if hs_point(Point.{x = 12, y = -3}) != 11997 {
        return 1
    }
    if hs_bytes3(Bytes3.{a = 1, b = 2, c = 3}) != 10203 {
        return 2
    }
    if hs_vec2(Vec2.{x = 1, y = 2}) != 12.0 {
        return 3
    }
    if hs_vec3(Vec3.{x = 1, y = 2, z = 3}) != 123.0 {
        return 4
    }
    if hs_double2(Double2.{x = 4, y = 5}) != 45.0 {
        return 5
    }
    if hs_double4(Double4.{x = 1, y = 2, z = 3, w = 4}) != 1234.0 {
        return 6
    }
    if hs_mixed(Mixed.{a = 7, b = 0.5}) != 70.5 {
        return 7
    }
    if hs_int3(Int3.{a = 4, b = 5, c = 6}) != 40506 {
        return 8
    }
    if hs_long3(Long3.{a = 7, b = 8, c = 9}) != 70809 {
        return 9
    }
    if hs_arrayed(Arrayed.{f = f32.[1, 2], i = 3}) != 123.0 {
        return 10
    }
    if hs_nested(Nested.{p = Point.{x = 1, y = 2}, w = 3}) != 123.0 {
        return 11
    }
    if hs_text(Text.{text = "abc", count = 3}) != 3097099 {
        return 12
    }
    if hs_flags(Flags.{on = true, level = 2, delta = -5}) != 101995 {
        return 13
    }

    // Given
    point :: hs_make_point(3, 4)
    if point.x != 3 || point.y != 4 {
        return 20
    }
    bytes :: hs_make_bytes3(7)
    if bytes.a != 7 || bytes.b != 8 || bytes.c != 9 {
        return 21
    }
    vec2 :: hs_make_vec2(1.5)
    if vec2.x != 1.5 || vec2.y != 2.5 {
        return 22
    }
    vec3 :: hs_make_vec3(1.5)
    if vec3.x != 1.5 || vec3.y != 2.5 || vec3.z != 3.5 {
        return 23
    }
    double2 :: hs_make_double2(0.25)
    if double2.x != 0.25 || double2.y != 1.25 {
        return 24
    }
    double4 :: hs_make_double4(0.25)
    if double4.x != 0.25 || double4.y != 1.25 || double4.z != 2.25 || double4.w != 3.25 {
        return 25
    }
    mixed :: hs_make_mixed(-9, 0.75)
    if mixed.a != -9 || mixed.b != 0.75 {
        return 26
    }
    int3 :: hs_make_int3(-1)
    if int3.a != -1 || int3.b != 0 || int3.c != 1 {
        return 27
    }
    long3 :: hs_make_long3(1 << 40)
    if long3.a != 1 << 40 || long3.b != (1 << 40) + 1 || long3.c != (1 << 40) + 2 {
        return 28
    }
    arrayed :: hs_make_arrayed(0.5, 6)
    if arrayed.f[0] != 0.5 || arrayed.f[1] != 1.5 || arrayed.i != 6 {
        return 29
    }
    nested :: hs_make_nested(5, 0.5)
    if nested.p.x != 5 || nested.p.y != 6 || nested.w != 0.5 {
        return 30
    }
    flags :: hs_make_flags(true, 200, -300)
    if !flags.on || flags.level != 200 || flags.delta != -300 {
        return 31
    }
    if hs_small(Small.{f = 1.5, c = -4}) != 11.0 {
        return 32
    }
    small :: hs_make_small(2.5, -100)
    if small.f != 2.5 || small.c != -100 {
        return 33
    }
    either := hs_make_either(0.75)
    if either.f != 0.75 || hs_either(either) != 0.75 {
        return 34
    }

    // Given with others taken
    sum :: hs_add_long3(Long3.{a = 1, b = 2, c = 3}, Long3.{a = 10, b = 20, c = 30}, 100)
    if sum.a != 111 || sum.b != 122 || sum.c != 133 {
        return 40
    }
    added :: hs_add_vec3(Vec3.{x = 1, y = 2, z = 3}, Vec3.{x = 0.5, y = 0.25, z = 0.125})
    if added.x != 1.5 || added.y != 2.25 || added.z != 3.125 {
        return 41
    }

    // Past the registers
    integers :: hs_integers_spill(
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        Int3.{a = 1, b = 2, c = 3},
        8,
        Mixed.{a = 3, b = 0.5},
        Point.{x = 2, y = 1}
    )
    if integers != 1 + 4 + 9 + 16 + 25 + 36 + 49 + 10203 * 8 + 72 + 30 * 10 + 2001 * 11 {
        return 50
    }
    floats :: hs_floats_spill(
        Double4.{x = 1, y = 2, z = 3, w = 4},
        Double4.{x = 5, y = 6, z = 7, w = 8},
        Double2.{x = 1, y = 2},
        0.5,
        Vec2.{x = 3, y = 4},
        0.25
    )
    if floats != 1234.0 + 5678.0 * 2 + 12.0 * 3 + 2.0 + 34.0 * 5 + 1.5 {
        return 51
    }
    everything :: hs_everything(
        Point.{x = 1, y = 2},
        Double4.{x = 1, y = 1, z = 1, w = 1},
        Long3.{a = 1, b = 1, c = 1},
        Vec3.{x = 1, y = 1, z = 1},
        Bytes3.{a = 1, b = 1, c = 1},
        Int3.{a = 1, b = 1, c = 1},
        Double2.{x = 1, y = 1},
        5,
        0.5
    )
    if everything != 1002.0 + 1111.0 + 10101.0 + 111.0 + 10101.0 + 10101.0 + 11.0 + 5.0 + 0.5 {
        return 52
    }
    ones :: Double2.{x = 1, y = 1}
    if hs_small_spill(ones, ones, ones, ones, Small.{f = 1.5, c = -4}, either, 0.5) != 44.0 + 1100.0 + 750.0 + 0.5 {
        return 53
    }

    // C calling Hemera's functions with them
    if hs_call_point(give_point) != 4004 {
        return 60
    }
    if hs_call_bytes3(give_bytes3) != 70605 {
        return 61
    }
    if hs_call_vec2(give_vec2) != 26.5 {
        return 62
    }
    if hs_call_vec3(give_vec3) != 175.625 {
        return 63
    }
    if hs_call_double2(give_double2) != 21.0 {
        return 64
    }
    if hs_call_double4(give_double4) != 4325.0 {
        return 65
    }
    if hs_call_mixed(give_mixed) != 71.0 {
        return 66
    }
    if hs_call_int3(give_int3) != 30201 {
        return 67
    }
    if hs_call_long3(give_long3) != 152637 {
        return 68
    }
    if hs_call_flags(give_flags) != 105995 {
        return 69
    }
    if hs_call_integers_spill(take_integers_bare) != 7654321 {
        return 70
    }
    if hs_call_floats_spill(take_floats_bare) != 4356781236.5 {
        return 71
    }
    if hs_call_small(give_small) != 26.0 {
        return 73
    }
    through_values :: calls_through_values()
    if through_values != 0 {
        return through_values
    }
    // By name from Hemera, it's a call like any other
    turned :: give_point(Point.{x = 1, y = 2})
    if turned.x != 2 || turned.y != 2 || give_bytes3(Bytes3.{a = 1, b = 2, c = 3}).a != 3 {
        return 72
    }
    return 42
}
