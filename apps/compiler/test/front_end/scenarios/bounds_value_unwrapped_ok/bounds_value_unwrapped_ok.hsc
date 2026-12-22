/*
 * A cast of a value that has a function already, to one with the same function in the same place, makes no new one: a call
 * through it writes only what the functions named may (docs/types.md, What a Call Keeps).
 */
package bounds_value_unwrapped_ok

Holder :: struct {
    items : int[8],
    used : usize,
}

Visit :: fn(holder: ptr[mut Holder])

Pair :: struct {
    first : Visit?,
    count : u64,
}

Same :: struct {
    first : Visit,
    count : i64,
}

noop :: fn(holder: ptr[mut Holder]) {
}

read :: fn(holder: ptr[mut Holder], visit: Visit?, pair: Pair) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    if visit is_some {
        bit_cast[Visit](visit)(holder)
    }
    bit_cast[Same](pair).first(holder)
    return holder.items[holder.used]
}

run :: fn(holder: ptr[mut Holder]) -> int {
    return read(holder, noop, Pair.{first = noop, count = 1}) + read(holder, cast[Visit?](null), Pair.{first = noop, count = 1})
}
