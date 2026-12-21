package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of the memory cap (global_State.memlimit, README Types and plan.md 2.5): what it counts, capbytes, is every
 * byte the state holds, the collector's count and the bytes held through l_stateallocf (luaL_Buffer's boxes and the
 * external strings luaL_pushresult makes of them) alike.
 */

/** An allocator over another, counting the bytes it holds: what it gave and wasn't given back. */
ByteCounter :: struct {
    inner : runtime.Allocator,
    bytes : i64,
    /** The most bytes it has held at once. */
    peak : i64,
}

/** ByteCounter's allocator function: runtime.AllocatorFn, passing every call to inner and counting what succeeds. */
byte_counter_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    counter := cast[ptr[mut ByteCounter]](allocator_data)
    result, error :: counter.inner.function(counter.inner.data, size, alignment, old_memory, old_size, location)
    if error == null {
        if old_memory != null {
            counter.bytes -= cast[i64](old_size)
        }
        counter.bytes += cast[i64](size)
        if counter.bytes > counter.peak {
            counter.peak = counter.bytes
        }
    }
    return result, error
}

/** A state over counter, with the libraries open and its output going into capture. */
counted_bytes_state :: fn(
    counter #escaping : ptr[mut ByteCounter],
    capture #escaping : ptr[mut SnippetCapture]
) -> ptr[mut lua_State]? {
    L := lua_newstate(runtime.Allocator.{byte_counter_function, cast[rawptr](counter)}, TEST_SEED) or_return null
    test_done(luaL_openlibs(L))
    lua_setwritef(L, snippet_write, capture)
    return L
}

/* The cap's count is exactly what the allocator holds, at every point: with buffer strings held, and after. */
cap_counts_what_the_allocator_holds #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture")?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    counter := runtime.new(ByteCounter)
    defer runtime.free(counter)
    counter^ = ByteCounter.{inner = context.allocator}
    L := testing.require_some(t, counted_bytes_state(counter, capture), "a state")?
    g := G(L)
    testing.expect_eq(t, cast[i64](capbytes(g)), counter.bytes, "after opening")
    testing.expect_eq(t, g.allocfbytes, 0, "nothing held through l_stateallocf yet")
    gc_run(t, L, "local t = {} for i = 1, 1000 do t[i] = {i, 'k' .. i} end X = t")
    testing.expect_eq(t, cast[i64](capbytes(g)), counter.bytes, "after tables")
    // string.rep builds each string in a box, which becomes an external string of 100001 bytes
    gc_run(t, L, "Y = {} for i = 1, 40 do Y[i] = string.rep('x', 100000) end")
    testing.expect_eq(t, cast[i64](capbytes(g)), counter.bytes, "after buffer strings")
    testing.expect_ge(t, g.allocfbytes, 40 * 100001, "the strings' bytes are held through l_stateallocf")
    testing.expect_lt(t, gettotalbytes(g), 1000000, "and the collector doesn't count them, as upstream")
    // a buffer that grows (box resized) and one closed by an error
    gc_run(t, L, "local a = string.rep('a', 3000) Z = string.format('%s%s%s%s', a, a .. 'b', a .. 'c', a .. 'd')")
    gc_run(t, L, "pcall(string.format, '%s%d', string.rep('y', 5000), {})")
    testing.expect_eq(t, cast[i64](capbytes(g)), counter.bytes, "after a growing buffer and an error")
    gc_run(t, L, "X = nil Y = nil Z = nil collectgarbage() collectgarbage()")
    testing.expect_eq(t, cast[i64](capbytes(g)), counter.bytes, "after they're freed")
    testing.expect_eq(t, g.allocfbytes, 0, "every external string given back through l_stateallocf")
    lua_close(L)
    testing.expect_eq(t, counter.bytes, 0, "closing gives everything back")
    return .Ok
}

/*
 * Strings built by luaL_Buffer count against the cap: 40 strings of 100000 bytes don't fit under 300 KB, and the
 * failure is "not enough memory", which pcall catches; the state goes on, and garbage buffer strings, made one after
 * another under the same cap, fit, as the collector frees them.
 */
cap_counts_buffer_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture")?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    counter := runtime.new(ByteCounter)
    defer runtime.free(counter)
    counter^ = ByteCounter.{inner = context.allocator}
    L := testing.require_some(t, counted_bytes_state(counter, capture), "a state")?
    g := G(L)
    g.memlimit = capbytes(g) + 300000
    gc_run(
        t,
        L,
        "local ok, e = pcall(function () Y = {} for i = 1, 40 do Y[i] = string.rep('x', 100000) end end) print(ok, e, #Y < 4)"
    )
    testing.expect_le(t, counter.peak, cast[i64](g.memlimit), "the allocator never held more than the cap")
    counter.peak = 0
    gc_run(t, L, "Y = nil for i = 1, 200 do local s = string.rep('z', 100000) end print('garbage fits')")
    testing.expect_le(t, counter.peak, cast[i64](g.memlimit), "nor with garbage strings")
    g.memlimit = 0
    lua_close(L)
    expect_lines(
        t,
        string_of(&capture.bytes[0], capture.count),
        string.["false\tnot enough memory\ttrue", "garbage fits"]
    )
    testing.expect_eq(t, counter.bytes, 0, "closing gives everything back")
    return .Ok
}
