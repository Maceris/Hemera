/*
 * std/strings' Builder: appending text, bytes and formats, growing past a block, and keeping its text when the
 * allocator refuses.
 */
package strings_test

import memory from "std:memory"
import strings from "std:strings"
import testing from "std:testing"

builds #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    testing.expect_eq(t, strings.builder_string(&builder), "", "empty at first")
    strings.builder_append(&builder, "frames: ")
    strings.builder_append_format(&builder, "% of %", 3, 10)
    strings.builder_append_byte(&builder, cast[u8]('!'))
    testing.expect_eq(t, strings.builder_string(&builder), "frames: 3 of 10!", "appended in order")
    copy :: testing.require_ok(t, strings.builder_to_string(&builder), "a copy")?
    defer strings.free_string(copy)
    strings.clear_builder(&builder)
    testing.expect_eq(t, strings.builder_string(&builder), "", "cleared")
    testing.expect_eq(t, copy, "frames: 3 of 10!", "the copy kept")
    return .Ok
}

grows #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    builder := strings.make_builder(4)
    defer strings.free_builder(&builder)
    for i in 0..<1000 {
        strings.builder_append_format(&builder, "%,", i)
    }
    text :: strings.builder_string(&builder)
    testing.expect(t, strings.starts_with(text, "0,1,2,"), "its start")
    testing.expect(t, strings.ends_with(text, "998,999,"), "its end")
    testing.expect_eq(t, text.count, 10 * 2 + 90 * 3 + 900 * 4, "every number")
    // One format longer than a block at once
    long :: testing.require_ok(t, strings.repeat("x", 5000), "a long string")?
    defer strings.free_string(long)
    strings.clear_builder(&builder)
    strings.builder_append_format(&builder, "[%]", long)
    testing.expect_eq(t, strings.builder_string(&builder).count, 5002, "formatted whole")
    testing.expect(t, !builder.failed, "and not failed")
    return .Ok
}

fails_without_memory #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    failing :: testing.require_some(t, memory.make_failing(2), "a failing allocator")?
    defer memory.free_failing(failing)
    builder := strings.make_builder(allocator = memory.failing_allocator(failing))
    defer strings.free_builder(&builder)
    strings.builder_append(&builder, "first")
    testing.expect_eq(t, strings.builder_string(&builder), "first", "the first allocation given")
    long :: testing.require_ok(t, strings.repeat("y", 100), "a longer string")?
    defer strings.free_string(long)
    strings.builder_append(&builder, long)
    testing.expect(t, builder.failed, "the second refused")
    strings.builder_append(&builder, "more")
    testing.expect_eq(t, strings.builder_string(&builder), "first", "and the text kept, nothing more appended")
    return .Ok
}
