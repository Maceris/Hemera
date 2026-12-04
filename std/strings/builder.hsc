package strings

import runtime from "base:runtime"
import text_buffer from "std:text_buffer"

/**
 * Text built up in memory from an allocator, which grows as text is appended: text_buffer.TextBuffer without its
 * limit, for text of no known length.
 *
 *     builder := strings.make_builder()
 *     defer strings.free_builder(&builder)
 *     for name in names {
 *         strings.builder_append_format(&builder, "%, ", name)
 *     }
 *     use(strings.builder_string(&builder))
 *
 * When the allocator runs out of memory, the builder keeps what it has and sets failed, and appends nothing more until
 * it's cleared, so a run of appends is checked once at the end.
 */
Builder :: struct {
    /** The block the text is built in, from allocator; empty until something's appended. */
    bytes : mut u8[],
    /** How many of bytes hold text, from 0 to bytes.count. */
    count : usize,
    /** Where bytes comes from and goes back to. */
    allocator : runtime.Allocator,
    /** Whether an append needed memory the allocator didn't give, so the text is missing it; only clear resets it. */
    failed : bool,
}

/** The fewest bytes a builder allocates at once. */
BUILDER_MINIMUM :: 64

/**
 * Make an empty builder.
 *
 * @param capacity How many bytes to allocate now, for text whose size is roughly known; 0 allocates nothing until the
 *     first append. When the allocator can't give them, the builder starts failed.
 * @param allocator Where its memory comes from; it's kept, to grow and free with.
 * @return The builder, which free_builder frees.
 */
make_builder :: fn(capacity : usize = 0, allocator := context.allocator) -> Builder {
    builder := Builder.{allocator = allocator}
    if capacity > 0 {
        grow(&builder, capacity)
    }
    return builder
}

/**
 * Give a builder's memory back to its allocator.
 *
 * @param builder The builder, left empty, as make_builder makes one with no capacity; what builder_string gave is
 *     invalid afterwards.
 */
free_builder :: fn(builder : ptr[mut Builder]) {
    if builder.bytes.count > 0 {
        runtime.free_array(builder.bytes, builder.allocator)
    }
    builder.bytes = builder.bytes[0..<0]
    builder.count = 0
    builder.failed = false
}

/**
 * Empty a builder, to build another text in the memory it has.
 *
 * @param builder The builder, left empty and not failed; its memory is kept.
 */
clear_builder :: fn(builder : ptr[mut Builder]) {
    builder.count = 0
    builder.failed = false
}

/**
 * Give what's been appended so far.
 *
 * @param builder The builder; only read.
 * @return The text, a view of the builder's memory, not a copy: an append may move it, and freeing frees it, so copy
 *     it with clone or builder_to_string to keep it.
 */
builder_string :: fn(builder : ptr[Builder]) -> string {
    if builder.count == 0 || builder.count > builder.bytes.count {
        return ""
    }
    return string_of_bytes(builder.bytes[0..<builder.count])
}

/**
 * Copy what's been appended into a new string.
 *
 * @param builder The builder; only read.
 * @param allocator Where the string comes from.
 * @return The copy, as clone gives one: the caller's, given back with free_string and the same allocator.
 * @error OutOfMemory The allocator had no memory for the copy. Any other error the allocator gives is returned the same
 *     way.
 */
builder_to_string :: fn(
    builder : ptr[Builder],
    allocator := context.allocator
) -> Result[string, runtime.AllocatorError] #unrestricted {
    return clone(builder_string(builder), allocator)
}

/**
 * Append text.
 *
 * @param builder The builder, grown as it must be; nothing's appended once it's failed.
 * @param text The text, copied.
 */
builder_append :: fn(builder : ptr[mut Builder], text : string) {
    if !room_for(builder, text.count) {
        return void
    }
    builder.count = put(builder.bytes, builder.count, text)
}

/**
 * Append a byte.
 *
 * @param builder The builder, grown as it must be; nothing's appended once it's failed.
 * @param byte The byte; one byte of a UTF-8 character past ASCII is appended as it is.
 */
builder_append_byte :: fn(builder : ptr[mut Builder], byte : u8) {
    if !room_for(builder, 1) || builder.count >= builder.bytes.count {
        return void
    }
    builder.bytes[builder.count] = byte
    builder.count += 1
}

/**
 * Append a format string with its values filled in, as text_buffer.append_format writes them.
 *
 * @param builder The builder, grown as it must be; nothing's appended once it's failed.
 * @param format_string The text, with a % for each value (docs/format_strings.md).
 * @param values The values, read but not kept.
 */
builder_append_format :: fn(builder : ptr[mut Builder], format_string : string, values : any...) {
    if builder.failed {
        return void
    }
    // Into the room after the text, with more room each time it doesn't fit
    room := builder.bytes.count - builder.count
    if room < BUILDER_MINIMUM {
        room = BUILDER_MINIMUM
    }
    loop {
        if !room_for(builder, room) || builder.count > builder.bytes.count {
            return void
        }
        text := text_buffer.make(builder.bytes[builder.count..<builder.bytes.count])
        text_buffer.append_format(&text, format_string, values)
        if !text.truncated {
            builder.count += text.count
            return void
        }
        room = builder.bytes.count - builder.count + 1
    }
}

/** Make room for count more bytes after the text, if the builder hasn't failed; whether there is. */
room_for :: fn(builder : ptr[mut Builder], count : usize) -> bool {
    if builder.failed {
        return false
    }
    match add_size(builder.count, count) {
        case Some(needed) => return needed <= builder.bytes.count || grow(builder, needed)
        case None => {}
    }
    builder.failed = true
    return false
}

/** Move a builder's text into a block of at least needed bytes, doubling, or set failed; whether it did. */
grow :: fn(builder : ptr[mut Builder], needed : usize) -> bool {
    size := if builder.bytes.count < BUILDER_MINIMUM { cast[usize](BUILDER_MINIMUM) } else { builder.bytes.count }
    loop {
        if size >= needed {
            break
        }
        size = add_size(size, size) or_else needed
    }
    bytes, error :: runtime.new_array(u8, size, builder.allocator)
    if error is_some {
        builder.failed = true
        return false
    }
    put(bytes, 0, builder_string(builder))
    if builder.bytes.count > 0 {
        runtime.free_array(builder.bytes, builder.allocator)
    }
    builder.bytes = bytes
    return true
}
