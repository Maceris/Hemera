/*
 * W4000: a generic argument the call's arguments bind again. Two calls give theirs twice; the two that don't are a
 * literal, which binds only its default type, and a value that binds nothing of T.
 */
package redundant_generics

Thing :: struct {
    value : int,
}

make_thing :: fn() -> Thing? {
    return Thing.{value = 3}
}

store :: fn[T](value : T) -> usize {
    return size_of(T)
}

kept :: fn[F](make : (fn() -> F?)) -> int {
    made :: make() or_return 0
    return made.value
}

main :: fn() -> int {
    byte : u8 = 7
    // Given twice: byte and make_thing bind T and F as the calls do
    twice :: store[u8](byte) + cast[usize](kept[Thing](make_thing))
    // Not twice: 0 alone would make T an int, and a float literal an f64
    once :: store[u8](0) + store[f32](1.5)
    return cast[int](twice + once)
}
