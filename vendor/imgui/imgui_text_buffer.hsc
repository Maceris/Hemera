package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import text_buffer as std_text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiTextBuffer, ImGuiTextIndex. The buffer keeps upstream's zero terminator, so buf.count is
 * the text's count and one, or 0 before anything's appended.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_TEXT_BUFFER_PORTED :: true

// [SECTION] ImGuiTextBuffer, ImGuiTextIndex

/*
 * Upstream's static: char ImGuiTextBuffer::EmptyString[1] = { 0 }. An empty string is "" here, so it isn't needed.
 */

/**
 * ImGuiTextBuffer::append: add text at the end.
 *
 * @param str The text; upstream's (str, str_end), or to its terminator, is the whole string.
 */
text_buffer_append :: fn(text_buffer : ptr[mut ImGuiTextBuffer], str : string) {
    len :: str.count

    // Add zero-terminator the first time
    write_off :: text_buffer_write_offset(text_buffer, len)
    at :: write_off - 1
    end :: at + len
    // Bounds: the end is below the count text_buffer_write_offset made, which the checks don't carry
    if end >= text_buffer.buf.count {
        return void
    }
    text_buffer.buf[end] = 0
    if len != 0 {
        intrinsics.mem_copy(
            cast[mut rawptr](runtime.resizable(&text_buffer.buf).data + at),
            cast[rawptr](str.data),
            len
        )
    }
}

/**
 * Where text of len bytes goes, the buffer grown to hold it and its zero terminator: upstream's shared start of
 * append and appendfv. The port's own.
 *
 * @return The offset just past the old text and one, as upstream's write_off: the text goes at one less.
 */
text_buffer_write_offset :: fn(text_buffer : ptr[mut ImGuiTextBuffer], len : usize) -> usize {
    write_off :: if text_buffer.buf.count != 0 { text_buffer.buf.count } else { 1 }
    needed_sz :: write_off + len
    capacity :: runtime.resizable(&text_buffer.buf).capacity
    if needed_sz >= capacity {
        new_capacity :: capacity * 2
        array_reserve(&text_buffer.buf, if needed_sz > new_capacity { needed_sz } else { new_capacity })
    }
    array_resize(&text_buffer.buf, needed_sz)
    return write_off
}

/**
 * ImGuiTextBuffer::appendf and appendfv: add formatted text at the end.
 *
 * @param format_string A format string in Hemera's syntax (docs/format_strings.md), as upstream's printf one.
 * @param args The values.
 */
text_buffer_appendf :: fn(text_buffer : ptr[mut ImGuiTextBuffer], format_string : string, args : any...) {
    /*
     * Upstream measures the text first, then formats it into place. Here it's formatted into the room past the end,
     * the buffer grown and the formatting done again when it didn't fit.
     */
    start :: if text_buffer.buf.count != 0 { text_buffer.buf.count - 1 } else { 0 }
    room := max(runtime.resizable(&text_buffer.buf).capacity, start + 64)
    loop {
        // The room is made part of the buffer, so sizing it down after keeps what's written there
        array_resize(&text_buffer.buf, room)
        spare :: text_buffer.buf[min(start, text_buffer.buf.count)..]
        formatted := std_text_buffer.make(spare)
        std_text_buffer.append_format(&formatted, format_string, args)
        if !formatted.truncated {
            len :: formatted.count
            if len == 0 {
                // Nothing appended: the buffer as it was, its terminator kept (or none, for one never appended to)
                array_resize(&text_buffer.buf, if start != 0 { start + 1 } else { 0 })
                return void
            }
            array_resize(&text_buffer.buf, start + len + 1)
            if start + len < text_buffer.buf.count {
                text_buffer.buf[start + len] = 0
            }
            return void
        }
        room = room * 2
    }
}

/**
 * ImGuiTextIndex::append: index the lines of base from old_size to new_size.
 *
 * @param base The text indexed, from its first byte; at least new_size bytes.
 * @param old_size How much of base was indexed before, at least 0.
 * @param new_size How much of base is indexed now, at least old_size and at least text_index.end_offset.
 */
text_index_append :: fn(text_index : ptr[mut ImGuiTextIndex], base : string, old_size : i32, new_size : i32) {
    assert(
        old_size >= 0 && new_size >= old_size && new_size >= text_index.end_offset,
        "ImGuiTextIndex::append: sizes out of order"
    )
    if old_size == new_size {
        return void
    }
    if text_index.end_offset == 0 || str_char_at(base, cast[usize](text_index.end_offset - 1)) == '\n' {
        array_add(&text_index.offsets, text_index.end_offset)
    }
    base_end :: min(cast[usize](new_size), base.count)
    for p in cast[usize](max(old_size, 0))..<base_end {
        // Don't push a trailing offset on last \n
        if base[p] == '\n' && p + 1 < base_end {
            array_add(&text_index.offsets, cast[i32](p + 1))
        }
    }
    text_index.end_offset = max(text_index.end_offset, new_size)
}
