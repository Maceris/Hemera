package bounds_ok

/*
 * What docs/types.md, Bounds Checking, proves: none of this is reported.
 */

import runtime from "base:runtime"
import bounds_constants from "../bounds_constants"

Event :: enum { Nmi, DoubleFault, MachineCheck }

TABLE :: "0123456789abcdef"

// The docs' examples
examples :: fn(resizable: i8[..], view: i8[], fixed: i8[5], unknown: usize) -> i8 {
    known : usize = 4
    result : i8 = 0
    if known < resizable.count {
        result = resizable[known]
    }
    result = fixed[known]
    if unknown >= fixed.count {
        return result
    }
    result = fixed[unknown]
    for value, index in view {
        result = view[index]
    }
    return result
}

slices :: fn(resizable: i8[..], fixed: i8[10], a: usize, b: usize) -> usize {
    whole := resizable[0..<resizable.count]
    result : i8[] = fixed[2..<5]
    result = fixed[2..=5]
    if a <= b && b <= resizable.count {
        result = resizable[a..<b]
    }
    return whole.count + result.count
}

// Counting down, and up while below the count
down :: fn(values: int[]) -> int {
    total := values.count
    sum := 0
    loop {
        sum += values[total - 1]
        total -= 1
    }
    while total > 0
    return sum
}

up :: fn(values: int[]) -> int {
    i : usize = 0
    sum := 0
    loop {
        sum += values[i]
        i += 1
    }
    while i < values.count
    return sum
}

// What a loop leaves bounded
last_part :: fn(path: string) -> string {
    start : usize = 0
    for character, i in path {
        if character == '/' {
            start = i + 1
        }
    }
    return path[start..<path.count]
}

// A count kept below the room there is
copy :: fn(from: string, to: mut u8[]) -> usize {
    count : usize = 0
    for character in from {
        if count < to.count {
            to[count] = cast[u8](character)
            count += 1
        }
    }
    return count
}

// What an assert says, a bounded index plus a bounded offset, enums, masks and remainders
pieces :: fn(values: int[], count: usize, at: usize, event: Event, hash: u64) -> int {
    runtime.assert(count <= values.count, "count fits")
    total := 0
    for i in 0..<count {
        total += values[i]
    }
    stacks : int[3]
    total += stacks[cast[u8](event)] + stacks[cast[u8](Event.MachineCheck)]
    table : int[16]
    total += table[hash & 15] + table[hash % 16]
    digit :: TABLE[hash % 16]
    if at < values.count && at + 4 <= values.count {
        for k in 0..<cast[usize](4) {
            total += values[at + k]
        }
    }
    return total
}

// view_of's count, and a slice's
made :: fn(values: int[], count: usize) -> int {
    if values.count == 0 {
        return 0
    }
    some :: view_of(&values[0], count)
    total := 0
    for i in 0..<count {
        total += some[i]
    }
    if count <= values.count {
        front :: values[0..<count]
        for i in 0..<count {
            total += front[i]
        }
    }
    return total
}

// An unsigned remainder is below its divisor whatever was divided, wrapped or not
wrapped :: fn(ring: ptr[mut Ring], head: u64, i: u64) -> int {
    return ring.items[(head + i) % 8]
}

Ring :: struct {
    items : int[8],
    count : usize,
}

// A field counted down, or given a value, keeps what was known about it
counted :: fn(ring: ptr[mut Ring]) -> int {
    if ring.count == 0 || ring.count > 8 {
        return 0
    }
    ring.count -= 1
    last :: ring.items[ring.count]
    ring.count = 3
    return last + ring.items[ring.count]
}

main :: fn() -> int {
    return 0
}

// Fields reached through an element at a constant or a local's index (names[2].count, names[i].count)
first_letters :: fn(names: string[], into: mut u8[]) -> usize {
    count : usize = 0
    for i in 0..<names.count {
        if names[i].count > 0 && count < into.count {
            into[count] = cast[u8](names[i][0])
            count += 1
        }
    }
    if names.count > 2 && names[2].count > 1 {
        return cast[usize](names[2][1])
    }
    return count
}

// Scaled indexes: a constant times a loop's name, either way around, plus a constant (4 * i + 3)
words_of :: fn(bytes: ptr[u8[64]], words: ptr[mut u32[16]]) {
    for i in 0..<16 {
        words[i] = cast[u32](bytes[4 * i]) | (cast[u32](bytes[i * 4 + 1]) << 8) | (cast[u32](bytes[2 + 4 * i]) << 16)
            | (cast[u32](bytes[4 * i + 3]) << 24)
    }
}

// A bounded value times a constant, from a loop's name that starts at 0, then a remainder
rounds :: fn(table: ptr[u8[160]]) -> u32 {
    total : u32 = 0
    for round in 0..<12 {
        s := (round % 10) * 16
        total += cast[u32](table[(s + 15) % 160])
    }
    return total
}

// A slice ending at a remainder, which is at most the count
first_part :: fn(buffer: ptr[u8[1000]], count: usize) -> u8[] {
    return buffer[0..<count % 1001]
}

// A difference against a constant, like count - at >= 16, once at is known to be at most count
blocks_of :: fn(data: u8[]) -> u32 {
    total : u32 = 0
    at : usize = 0
    loop {
        total += cast[u32](data[at + 15])
        at += 16
    }
    while data.count - at >= 16
    if 4 <= data.count - at {
        total += cast[u32](data[at + 3])
    }
    return total
}

// Sums of scaled loop names, like 16 * b + 4 * j + k
tiles :: fn(grid: ptr[u8[64]]) -> u32 {
    total : u32 = 0
    for b in 0..<4 {
        for j in 0..<4 {
            for k in 0..<4 {
                total += cast[u32](grid[16 * b + 4 * j + k])
            }
        }
    }
    return total
}

// A floored remainder by a constant is never negative, even of a signed value
floored :: fn(ring: ptr[int[16]], i: int) -> int {
    return ring[i %% 16]
}

// A sum of two terms compared as it is, then indexed by the same sum
sum_written_out :: fn(into: mut u8[], at: usize) {
    for i in cast[usize](0)..<4 {
        if at + i < into.count {
            into[at + i] = 1
        }
    }
}

// The count of a fixed array through a pointer is a constant
through_pointer :: fn(p: ptr[u8[8]], i: usize) -> u8 {
    if i < p.count {
        return p[i]
    }
    return 0
}

// An if expression's value is what its branches give: the least of two counts
least_of :: fn(text: u8[], want: usize) -> u8[] {
    n :: if want < text.count { want } else { text.count }
    return text[0..<n]
}

// Both arrays indexed to the least of their counts
copy_least :: fn(from: u8[], into: mut u8[]) {
    n :: if from.count < into.count { from.count } else { into.count }
    for i in 0..<n {
        into[i] = from[i]
    }
}

// Branches of an else if too
clamped :: fn(text: u8[], want: int) -> u8[] {
    n :: if want < 0 { cast[usize](0) } else if cast[usize](want) < text.count { cast[usize](want) } else { text.count }
    return text[0..<n]
}

// A counter kept below a fixed array's count through a loop, its bound widened to the count it's compared against
fixed_counter :: fn(given: u8[]) -> usize {
    shown : u8[40]
    n := cast[usize](0)
    for byte in given {
        if n < shown.count {
            shown[n] = byte
            n += 1
        }
    }
    return shown[0..<n].count
}

Named :: struct {
    name : u8[32],
    count : usize,
}

// A store into one field keeps what's known of the struct's others, its index proven
kept_count :: fn(named: ptr[mut Named], given: u8[]) -> usize {
    named.count = 0
    for byte, i in given {
        if i < named.name.count {
            named.name[i] = byte
            named.count = i + 1
        }
    }
    return named.name[0..<named.count].count
}

Counted :: struct {
    items : int[8],
    count : usize,
}

// Writes no memory but its own locals: a call to it keeps what's known through pointers
sum_of :: fn(values: int[]) -> int {
    total := 0
    for value in values {
        total += value
    }
    return total
}

// Two that call each other, writing nothing either
is_even :: fn(n: u32) -> bool {
    return if n == 0 { true } else { is_odd(n - 1) }
}

is_odd :: fn(n: u32) -> bool {
    return if n == 0 { false } else { is_even(n - 1) }
}

kept_across_calls :: fn(counted: ptr[Counted], values: int[]) -> int {
    if counted.count >= counted.items.count {
        return 0
    }
    total := sum_of(values)
    if is_even(3) {
        total += 1
    }
    return counted.items[counted.count] + total
}

// A count kept beside its fixed array, declared at most its count: known wherever it's read
Kept :: struct {
    name : u8[32],
    count #at_most(name.count) : usize,
}

Levelled :: struct {
    level #at_most(7) : u8,
}

writes :: fn(into: mut u8[]) {
    if into.count > 0 {
        into[0] = 1
    }
}

kept_bounded :: fn(kept: ptr[mut Kept], given: u8[], other: mut u8[]) -> usize {
    for byte, i in given {
        if i < kept.name.count {
            kept.name[i] = byte
            kept.count = i + 1
        }
    }
    // Known after a call that writes, as it's the field's own bound
    writes(other)
    if kept.count < kept.name.count {
        kept.count += 1
    }
    made := Kept.{count = 3}
    return kept.name[0..<kept.count].count + made.name[0..<made.count].count
}

by_level :: fn(levelled: Levelled, table: u32[8]) -> u32 {
    return table[levelled.level]
}

Queue :: struct {
    events : u32[64],
    count #at_most(events.count) : usize,
    held : u32[4],
}

// What's left once the first are taken, worked out before a call that writes: at most the count, kept across it
left_after_call :: fn(queue: ptr[mut Queue], taken: usize, into: mut u8[]) {
    if taken > queue.count {
        return void
    }
    left :: queue.count - taken
    writes(into)
    for i in 0..<left {
        from :: i + taken
        if from < queue.events.count {
            queue.events[i] = queue.events[from]
        }
    }
    queue.count = left
}

// The range's end, changed in the body, is still what the index is below; an integer read through a pointer
removed :: fn(queue: ptr[mut Queue], gone: u32) {
    for i in 0..<queue.count {
        if queue.events[i] != gone {
            continue
        }
        queue.count -= 1
        return void
    }
}

pointed :: fn(queue: ptr[mut Queue]) {
    for &most in queue.held {
        taken :: if queue.count < cast[usize](most^) { queue.count } else { cast[usize](most^) }
        queue.count = queue.count - taken
    }
}

// A store into a local's own field forgets nothing elsewhere
local_store :: fn(queue: ptr[mut Queue], from: usize) {
    if from > queue.count {
        return void
    }
    left :: queue.count - from
    moved := Kept.{}
    moved.count = 1
    queue.count = left
}

// What a function returns, bounded by a constant, by an array it's given, and by an integer it's given
copy_bounded :: fn[N: usize](into: ptr[mut u8[N]], bytes: u8[]) -> usize {
    copied := cast[usize](0)
    for byte, i in bytes {
        if i >= into.count {
            break
        }
        into[i] = byte
        copied = i + 1
    }
    return copied
}

fewer :: fn(held: usize, taken: usize) -> usize {
    dropped :: if taken < held { taken } else { held }
    return held - dropped
}

from_results :: fn(kept: ptr[mut Kept], given: u8[]) {
    kept.count = copy_bounded(&kept.name, given)
    kept.count = fewer(kept.count, 3)
}

// After two counts are found equal, an index proven for one holds for the other
equal_counts :: fn(a: u8[], b: mut u8[], pair: ptr[Pair]) -> u8 {
    total : u8 = 0
    if a.count == b.count {
        for x, i in a {
            b[i] = x
        }
    }
    if pair.keys.count != pair.values.count {
        return total
    }
    for key, i in pair.keys {
        total += pair.values[i]
    }
    return total
}

Pair :: struct {
    keys : u8[..],
    values : u8[..],
}

// base's min, max and clamp keep what the ifs they stand for prove: an index, a slice's end and a bounded field
CHOSEN_LIMIT :: 16

Chosen :: struct {
    size #at_most(CHOSEN_LIMIT) : usize,
}

chosen :: fn(buffer: u8[8], values: int[], n: usize, i: int, chosen: ptr[mut Chosen]) -> int {
    total := cast[int](buffer[min(n, buffer.count - 1)])
    total += cast[int](buffer[0..<min(n, buffer.count)].count)
    chosen.size = min(n, CHOSEN_LIMIT)
    if values.count == 0 {
        return total
    }
    total += values[clamp(i, 0, cast[int](values.count) - 1)]
    if n < values.count {
        total += values[max(n, 1) - 1]
    }
    return total
}

// A constant defined from another package's, cast or not, proves an index as a literal does
PC_REGISTER : usize : cast[usize](bounds_constants.REGISTER_PC)
REGISTERS :: bounds_constants.REGISTER_COUNT

registers :: fn(saved : u64[17], more : u64[REGISTERS]) -> u64 {
    return saved[PC_REGISTER] + more[PC_REGISTER] + saved[bounds_constants.REGISTER_PC]
}
