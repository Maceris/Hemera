package bounds_ok

/*
 * What docs/types.md, Bounds Checking, proves: none of this is reported.
 */

import runtime from "base:runtime"
import intrinsics from "base:intrinsics"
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

/*
 * A struct literal's fields given by name are values, not stores, so functions that build one write nothing: calls to
 * them, in a loop over a count read through a pointer, keep that count known
 */
Span :: struct {
    low : int,
    high : int,
}

span_of :: fn(low: int, high: int) -> Span {
    return Span.{low = low, high = high}
}

wider :: fn(span: Span) -> int {
    made :: Span.{high = span.high + 1, low = span.low}
    return made.high - made.low
}

Spans :: struct {
    items : Span[..],
}

kept_across_literals :: fn(spans: ptr[Spans]) -> int {
    total := 0
    for i in 0..<spans.items.count #reverse {
        total += wider(span_of(spans.items[i].low, spans.items[i].high))
    }
    return total
}

/*
 * What a call or a store keeps: only what it may write, by type, is forgotten (docs/types.md, What a Call Keeps).
 * Storing a dynamic array's element keeps its count; calls that write only another struct's fields, or another array's
 * count through runtime's ResizableArray, keep the rest.
 */
Pane :: struct {
    width : int,
    hidden : bool,
}

Desk :: struct {
    panes : ptr[mut Pane][..],
    frame : usize,
    marks : u8[16],
    mark_count : usize,
}

hide :: fn(pane: ptr[mut Pane]) {
    pane.hidden = true
}

raise :: fn(desk: ptr[mut Desk], pane #escaping : ptr[mut Pane]) {
    for i in 0..<desk.panes.count {
        if desk.panes[i] == pane {
            at := i
            loop {
                if at + 1 < desk.panes.count {
                    desk.panes[at] = desk.panes[at + 1]
                }
                at += 1
            }
            while at + 1 < desk.panes.count
            desk.panes[desk.panes.count - 1] = pane
            return void
        }
    }
}

hide_all :: fn(desk: ptr[mut Desk]) {
    for i in 0..<desk.panes.count {
        hide(desk.panes[i])
        desk.frame += 1
    }
}

mark_after_reset :: fn(desk: ptr[mut Desk], list: ptr[mut int[..]]) -> u8 {
    if desk.mark_count >= desk.marks.count {
        return 0
    }
    array_reset(list)
    return desk.marks[desk.mark_count]
}

Overlay :: struct {
    header : u32,
    body : u8[12],
}

// Through a generic call's result, as runtime.resizable's: what's stored is still known by its type
cleared :: fn(list: ptr[mut int[..]]) {
    runtime.resizable(list).count = 0
}

mark_after_cleared :: fn(desk: ptr[mut Desk], list: ptr[mut int[..]], overlay: ptr[mut Overlay]) -> u8 {
    if desk.mark_count >= desk.marks.count {
        return 0
    }
    cleared(list)
    overlay.body[3] = 1
    return desk.marks[desk.mark_count]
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

// An intrinsic writes only what its signature lets it: count_ones, given no pointer, nothing
marks_after_ones :: fn(desk: ptr[mut Desk], bits: u64) -> u8 {
    if desk.mark_count >= desk.marks.count {
        return 0
    }
    ones :: intrinsics.count_ones(bits)
    return desk.marks[desk.mark_count] + cast[u8](ones & 1)
}

/*
 * A function's view, dynamic array or string result has the count every return gives it: an integer parameter's value
 * or an array parameter's count, as given, or a constant
 */
first_of :: fn(items: int[], n: usize) -> int[] {
    if n > items.count {
        todo()
    }
    return items[0..<n]
}

quad_at :: fn(items: int[], at: usize) -> int[] {
    if at > items.count || items.count - at < 4 {
        todo()
    }
    return items[at..<at + 4]
}

same_view :: fn(items: int[]) -> int[] {
    return items
}

counted_results :: fn(items: int[], i: usize) -> int {
    if items.count < 8 || i >= items.count {
        return 0
    }
    head := first_of(items, 3)
    four := quad_at(items, 2)
    return head[2] + four[3] + same_view(items)[i]
}

// Base's array functions change the count by what they're known to: one more, one less, none, or what's given
Stack :: struct {
    items : int[..],
}

pushed_at :: fn(stack: ptr[mut Stack], value: int) -> int {
    at :: stack.items.count
    array_add(&stack.items, value)
    return stack.items[at]
}

pushed_through :: fn(items: ptr[mut int[..]], value: int) -> int {
    at :: items.count
    array_insert(items, 0, value)
    return items[at]
}

removed_last :: fn(stack: ptr[mut Stack]) -> int {
    if stack.items.count < 2 {
        return 0
    }
    array_remove(&stack.items, 0)
    return stack.items[stack.items.count - 1]
}

resized_to :: fn(stack: ptr[mut Stack], i: usize) -> int {
    if i >= stack.items.count {
        return 0
    }
    array_reserve(&stack.items, 64)
    first := stack.items[i]
    array_resize(&stack.items, 4)
    return first + stack.items[3]
}

/*
 * A bool, optional or result that succeeds only when a bool parameter was true: what's given for it holds once the call
 * has, like expect(t, i < n, "") and require(t, i < n, "")?
 */
holds :: fn(ok: bool) -> bool {
    if !ok {
        return false
    }
    return ok
}

outcome_of_held :: fn(held: bool) -> Result[void, int] {
    if held {
        return .Ok
    }
    return .Error(1)
}

required :: fn(held: bool) -> Result[void, int] {
    return outcome_of_held(holds(held))
}

read_if_held :: fn(items: int[], i: usize) -> int {
    if holds(i < items.count) {
        return items[i]
    }
    return 0
}

read_required :: fn(items: int[], i: usize) -> Result[int, int] {
    required(i < items.count)?
    return .Ok(items[i])
}

// Bitwise, of bounded values: & at most the smaller, | and ~ every bit up to the larger's highest
Tables :: struct {
    table : u8[256],
    small : u8[16],
}

mixed_bits :: fn(t: ptr[Tables], h: u8, k: usize) -> u8 {
    a :: cast[usize](h)
    return t.table[a ~ (a >> 4)] + t.table[a | (k & 0xF)] + t.small[(k & 7) | (k & 8)] + t.table[a & k]
}

// A float clamped, converted to an integer, which saturates and makes NaN 0
level_of :: fn(t: ptr[Tables], x: f32) -> u8 {
    return t.table[cast[usize](clamp(x, 0.0, 255.0))] + t.table[cast[u32](min(x, 255.9))]
}

// min is at most what it's given, even beside a value that isn't known
within_min :: fn(items: int[], n: usize, m: usize) -> int[] {
    return items[0..<min(n * m, items.count)]
}

/*
 * A call through a function value writes what any function named as a value of its type writes: here only
 * widen_pane, which writes a Pane's width, so what's known of a Desk's marks is kept
 */
PaneHandler :: fn(pane: ptr[mut Pane])

widen_pane :: fn(pane: ptr[mut Pane]) {
    pane.width += 1
}

mark_after_handler :: fn(desk: ptr[mut Desk], pane: ptr[mut Pane], handler: PaneHandler) -> u8 {
    if desk.mark_count >= desk.marks.count {
        return 0
    }
    handler(pane)
    return desk.marks[desk.mark_count]
}

handled_desk :: fn(desk: ptr[mut Desk], pane: ptr[mut Pane]) -> u8 {
    return mark_after_handler(desk, pane, widen_pane)
}

KERNEL32 :: #library("kernel32")

// Trusted to write no memory the program holds values in, so a call to it keeps what's known
GetTickCount #foreign(KERNEL32) #writes_nothing : fn() -> u32 : ---

mark_after_tick :: fn(desk : ptr[mut Desk]) -> u8 {
    if desk.mark_count >= desk.marks.count {
        return 0
    }
    _ = GetTickCount()
    return desk.marks[desk.mark_count]
}

/*
 * Growing a dynamic array of structs calls the allocator through its function, whose candidates write their own blocks'
 * bytes and headers, and a Pane: what's known of a Desk's marks is kept
 */
Shelf :: struct {
    panes : Pane[..],
    marks : u8[16],
    mark_count : usize,
}

mark_after_shelved :: fn(shelf : ptr[mut Shelf], pane : Pane) -> u8 {
    if shelf.mark_count >= shelf.marks.count {
        return 0
    }
    array_add(&shelf.panes, pane)
    return shelf.marks[shelf.mark_count]
}

/*
 * What a call leaves in memory it's given: what its returns prove of counts and fields through its pointer
 * parameters, and that what it writes through one leaves the rest of what the caller's local reaches.
 */
Buffers :: struct {
    normals : f32[..],
    lengths : f32[..],
}

grow_to :: fn[T](array : ptr[mut T[..]], count : usize) {
    if count > array.capacity {
        array_reserve(array, max(count, array.capacity * 2))
    }
    array_resize(array, count)
}

// Resizing one array keeps what's known of the other's count
resized_beside :: fn(buffers : ptr[mut Buffers], n : usize) -> f32 {
    if n == 0 || buffers.normals.count < n {
        return 0
    }
    grow_to(&buffers.lengths, 5)
    return buffers.normals[n - 1]
}

// grow_to leaves the count it's given
grown :: fn(buffers : ptr[mut Buffers], n : usize) -> f32 {
    if n == 0 {
        return 0
    }
    grow_to(&buffers.normals, n)
    return buffers.normals[n - 1]
}

size_both :: fn(buffers : ptr[mut Buffers], n : usize) {
    grow_to(&buffers.normals, n)
    grow_to(&buffers.lengths, n)
}

// Through a function that sizes both, given the struct's pointer
both_sized :: fn(buffers : ptr[mut Buffers], n : usize) -> f32 {
    if n == 0 {
        return 0
    }
    size_both(buffers, n)
    return buffers.normals[n - 1] + buffers.lengths[n - 1]
}

// A local array, given by its address
grown_local :: fn(n : usize) -> f32 {
    items : f32[..]
    if n == 0 {
        return 0
    }
    grow_to(&items, n)
    return items[n - 1]
}

push_one :: fn(list : ptr[mut int[..]], value : int) {
    array_add(list, value)
}

// One more than it was, through a function that adds
pushed_wrapped :: fn(list : ptr[mut int[..]]) -> int {
    at :: list.count
    push_one(list, 3)
    return list[at]
}

Tally :: struct {
    used : usize,
    marks : u8[4],
}

set_used :: fn(tally : ptr[mut Tally], n : usize) {
    tally.used = n
}

// An integer field it's left
field_set :: fn(tally : ptr[mut Tally], n : usize) -> u8 {
    if n >= tally.marks.count {
        return 0
    }
    set_used(tally, n)
    return tally.marks[tally.used]
}

// A signed result every return of which is at least 0 and at most 255: an index into 256 registers, as a mask's is
register_field :: fn(instruction: u32) -> i32 {
    return cast[i32]((instruction >> 7) & 0xFF)
}

register_of :: fn(registers: ptr[u8[256]], instruction: u32) -> u8 {
    return registers[register_field(instruction)]
}

/*
 * A loop's head keeps what's known between a local and a count the loop first mentions: at is 0 before it, so at most
 * data.count, which coming back around still gives, though at's 0 doesn't
 */
skip_pairs :: fn(data : u8[]) -> usize {
    at : usize = 0
    loop {
        rest := data[at..]
        if rest.count < 2 {
            break
        }
        at += 2
        if at > data.count {
            at = data.count
            break
        }
    }
    return at
}

// And between two locals counted up together from 0, which are equal however far they've gone
copy_paired :: fn(from : u8[16], into : ptr[mut u8[16]]) {
    i : usize = 0
    j : usize = 0
    loop {
        into[j] = from[i]
        i += 1
        j += 1
    }
    while i < 16
}

/*
 * A switch's case's narrow local says nothing after the switch, where the other cases' don't have it; what every case
 * keeps of the locals around it still holds
 */
by_case :: fn(code : u32, regs : ptr[mut i64[256]]) -> i64 {
    at : usize = 0
    op := code & 3
    switch op {
        case 0:
            a := (code >> 8) & 255
            regs[a] += 1
            at = 3
        case 1:
            b := (code >> 16) & 255
            regs[b] += 2
            at = 7
        case _:
            at = 1
    }
    return regs[at]
}

// Constants worked out at compile time are as good as literals
RUN_COUNT : u32 : #run (128)
RUN_HALF : usize : #run half_of(cast[usize](RUN_COUNT))

half_of :: fn(n : usize) -> usize {
    return n / 2
}

by_run_constants :: fn(at : usize) -> i32 {
    whole : u8[RUN_COUNT]
    half : u8[RUN_HALF]
    sum : i32 = 0
    for i in 0..<RUN_COUNT {
        sum += cast[i32](whole[i])
    }
    if at < RUN_HALF {
        sum += cast[i32](half[at]) + cast[i32](whole[at + RUN_HALF])
    }
    return sum
}

// And so is a type's size
WORD : usize : size_of(rawptr)

Extra :: struct {
    bytes : u8[WORD],
}

by_type_sizes :: fn(extra : ptr[Extra], at : usize) -> u8 {
    if at >= WORD {
        return extra.bytes[WORD - 1]
    }
    return extra.bytes[at]
}

// The mirror of i, written with its two subtractions either way round
reversed :: fn(from : u8[], into : mut u8[], n : usize) {
    runtime.assert(into.count >= n && from.count == n, "from is n long, and into at least that")
    for i in 0..<n {
        into[i] = from[n - 1 - i]
        into[i] = from[n - i - 1]
    }
}

SUFFIX :: ".library"

// A constant string's count is its literal's length, with no type written, in a package or a function
constant_strings :: fn(name: string, index: usize) -> usize {
    ending :: ".txt"
    if index < SUFFIX.count && name.count <= ending.count && SUFFIX[index] == SUFFIX[7] && ending[3] == 't' {
        return ending[0..<name.count].count + SUFFIX[0..<8].count
    }
    return 0
}
