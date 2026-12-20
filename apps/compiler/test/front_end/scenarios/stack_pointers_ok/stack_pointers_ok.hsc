package stack_pointers_ok

/*
 * What docs/memory.md, Pointers to the Stack, allows: none of this is reported.
 */

sum :: fn(values: int[]) -> int {
    total := 0
    for value in values {
        total += value
    }
    return total
}

count_all :: fn(values: any...) -> usize {
    return values.count
}

// Returning what came from a parameter
trim :: fn(text: string) -> string {
    if text.count == 0 {
        return text
    }
    return text[1..<text.count]
}

first_of :: fn(values: int[]) -> ptr[int] {
    if values.count == 0 {
        todo()
    }
    return &values[0]
}

Holder :: struct { values : int[] }

use_holder :: fn(holder: Holder) -> usize {
    return holder.values.count
}

Parser :: struct #scoped {
    input : u8[],
    line : u32,
}

// Storing back what came through the same #scoped pointer
advance :: fn(parser: ptr[mut Parser]) {
    if parser.input.count == 0 {
        return void
    }
    parser.input = parser.input[1..<parser.input.count]
    parser.line += 1
}

Registry :: struct { first : string }

// Its result is #unrestricted, so it isn't local even when what it's given is
name_for :: fn(values: int[]) -> (name #unrestricted : string, found : bool) {
    return GREETING, values.count > 0
}

// Every result #unrestricted, with no names needed
label_for :: fn(values: int[]) -> Result[string, int] #unrestricted {
    if values.count == 0 {
        return .Error(0)
    }
    return .Ok(GREETING)
}

register :: fn(registry: ptr[mut Registry], name #escaping : string) {
    registry.first = name
}

Shape :: union {
    Circle(f64),
    Label(string),
}

label_length :: fn(shape: ptr[Shape]) -> usize {
    match shape^ {
        case Label(text) => return text.count
        case _ => return 0
    }
}

GREETING :: "hello"

main :: fn(registry: ptr[mut Registry]) -> int {
    buffer : int[16]
    total := sum(buffer)
    count := count_all(total, buffer[0], "text")
    holder := Holder.{ values = buffer }
    length := use_holder(holder)

    bytes : u8[64]
    parser := Parser.{ input = bytes, line = 0 }
    advance(&parser)

    // Pointers within one block, and into an outer block from an inner one
    x := 5
    p := &x
    {
        q := &x
        q^ = 6
    }
    for &element in buffer {
        element^ = 1
    }
    view : int[] = buffer
    trimmed := trim(GREETING)
    first := first_of(buffer)
    register(registry, GREETING)
    name, found :: name_for(buffer)
    register(registry, name)
    match label_for(buffer) {
        case Ok(label_text) => register(registry, label_text)
        case Error(_) => {}
    }
    label := Shape.Label("text")
    return total + p^ + first^ + cast[int](length + count + view.count + trimmed.count + label_length(&label))
}

/*
 * A function that gives back only what's loaded through a pointer to a #scoped struct, like rest's view: given &x, its
 * result is what x holds, here what a parameter's bytes are, not x's own place, so it can be returned.
 */
rest :: fn(parser: ptr[Parser]) -> u8[] {
    return parser.input
}

rest_of :: fn(input: u8[]) -> u8[] {
    parser := Parser.{input = input, line = 0}
    advance(&parser)
    return rest(&parser)
}

/*
 * Handles a library gives out, which never point into the stack (docs/memory.md, Unrestricted Handles): a parameter
 * of one, or of a distinct alias of one, is unrestricted, so it can be kept on the heap and given back, as can what a
 * pointer to one loads, and one made from an integer.
 */
Handle :: distinct alias rawptr #unrestricted
Device :: distinct alias Handle

Devices :: struct {
    first : Device?,
    slots : Device[4],
}

keep_device :: fn(devices : ptr[mut Devices], device : Device) -> Device {
    devices.first = device
    devices.slots[0] = device
    return device
}

device_at :: fn(address : uintptr) -> Device {
    return cast[Device](cast[rawptr](address))
}

keep_through :: fn(devices : ptr[mut Devices], device : ptr[Device]) {
    devices.first = device^
}

// A callback's user data said to be a handle, which only the caller knows
device_from :: fn(devices : ptr[mut Devices], user_data : rawptr) {
    devices.first = cast[Device](user_data)
}
