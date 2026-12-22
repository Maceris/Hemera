package lua_host

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Scratch, the memory an action call's parameters are read into (actions.hsc). Actions themselves are tested through
 * scripts, in vm_tests.hsc and env_tests.hsc.
 */

/** Whether every byte of a block is this. */
all_bytes :: fn(block : mut rawptr, size : usize, value : u8) -> bool {
    for byte in view_of(cast[ptr[mut u8]](block), size) {
        if byte != value {
            return false
        }
    }
    return true
}

/** Set every byte of a block. */
fill_bytes :: fn(block : mut rawptr, size : usize, value : u8) {
    for &byte in view_of(cast[ptr[mut u8]](block), size) {
        byte^ = value
    }
}

scratch_is_given_back_to_a_mark #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(CountingAllocator)
    defer runtime.free(counter)
    scratch := runtime.new(Scratch)
    defer runtime.free(scratch)
    scratch.backing = counting_allocator(counter)
    testing.expect(t, scratch_allocate(scratch, 0, 1) == null, "nothing asked for is nothing given")
    testing.expect(t, scratch_allocate(scratch, 8, 32) == null, "nor an alignment its blocks haven't")
    // Chunk after chunk, each twice the last, with what's in them kept apart
    first := scratch_allocate(scratch, 100, 1)
    fill_bytes(first, 100, 1)
    mark := scratch_mark(scratch)
    aligned := scratch_allocate(scratch, 16, 16)
    testing.expect_eq(t, cast[usize](cast[uintptr](aligned)) % 16, cast[usize](0), "aligned")
    for round in 0..<3 {
        for i in 0..<30 {
            block := scratch_allocate(scratch, 3000, 8)
            testing.require(t, block != null, "a block")?
            testing.expect(t, all_bytes(block, 3000, 0), "zeroed, though it was used before")
            fill_bytes(block, 3000, 0xEE)
        }
        testing.expect_eq(t, scratch.count, cast[usize](5), "5 chunks of 4096 to 65536 bytes hold it, each time")
        testing.expect_eq(t, counter.blocks, cast[i64](5), "made once")
        testing.expect(t, all_bytes(first, 100, 1), "what's before the mark is as it was")
        scratch_restore(scratch, mark)
        again := scratch_allocate(scratch, 16, 16)
        testing.expect(t, again == aligned, "what's after it is given again")
    }
    // One bigger than twice the last chunk
    testing.expect(t, scratch_allocate(scratch, 1024 * 1024, 16) != null, "a big one has a chunk of its own size")
    free_scratch(scratch)
    testing.expect(t, counter.blocks == 0 && counter.bytes == 0, "every chunk's given back")
    testing.expect(t, scratch_allocate(scratch, 10, 1) != null, "and it can be used again")
    free_scratch(scratch)
    testing.expect_eq(t, counter.blocks, cast[i64](0), "and freed")
    return .Ok
}

scratch_is_an_allocator #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(CountingAllocator)
    defer runtime.free(counter)
    scratch := runtime.new(Scratch)
    defer runtime.free(scratch)
    scratch.backing = counting_allocator(counter)
    allocator := scratch_allocator(scratch)
    block, error :: allocator.function(allocator.data, 10, 1, null, 0)
    testing.require(t, error == null && block.count == 10, "a block")?
    fill_bytes(cast[mut rawptr](block.data), 10, 7)
    grown, failed :: allocator.function(allocator.data, 20, 1, block.data, 10)
    testing.require(t, failed == null && grown.count == 20, "bigger")?
    testing.expect(t, all_bytes(cast[mut rawptr](grown.data), 10, 7), "with what was in it")
    testing.expect(t, all_bytes(cast[mut rawptr](grown.data) + 10, 10, 0), "and the rest zero")
    freed, wrong :: allocator.function(allocator.data, 0, 1, grown.data, 20)
    testing.expect(t, wrong == null && freed.count == 0, "a free does nothing until the scratch's own")
    free_scratch(scratch)
    testing.expect_eq(t, counter.blocks, cast[i64](0), "everything's given back")
    return .Ok
}
