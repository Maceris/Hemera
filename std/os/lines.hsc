package os

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/**
 * Get the process's standard input, to read with read or a LineReader.
 *
 *     input :: os.standard_input() or_return 1
 *     reader := os.make_line_reader(input)
 *     defer os.free_line_reader(&reader)
 *     loop {
 *         line :: os.read_line(&reader) or_return 1
 *         text :: line or_break
 *         use(text)
 *     }
 *
 * On Windows, reading a console gives what's typed as UTF-8, and a line starting with Ctrl+Z ends it; a pipe or a
 * file gives its bytes as they are.
 *
 * @return The process's standard input, which it doesn't own: it mustn't be closed.
 * @error Other On Windows, the process has none, like one started without a console or a redirection.
 * @error Unsupported The target has no standard input: SlopOS, whose terminal is a protocol of its own, or no system.
 */
standard_input :: fn() -> Result[File, OsError] {
    file, error :: system_standard_input()
    return as_result(file, error)
}

/**
 * Reads a file a line at a time, through a buffer, so each read of the system's takes many lines.
 *
 * A line is everything up to a line feed, which isn't part of it, nor is a carriage return just before it; the last
 * line needn't end in one. The buffer grows to hold the longest line, from the allocator given to make_line_reader.
 */
LineReader :: struct {
    /** What's read. */
    file : File,
    /** The buffer, from allocator. */
    buffer : mut u8[],
    /** Where in buffer what's read but not yet given starts. */
    start : usize,
    /** Where it ends. */
    end : usize,
    /** Whether the file's end was read, so what's in the buffer is all that's left. */
    ended : bool,
    /** Where buffer comes from and goes back to. */
    allocator : runtime.Allocator,
}

/** How many bytes a LineReader's buffer starts with. */
LINE_READER_START :: 4096

/**
 * Make a line reader for a file.
 *
 * @param file The file, opened for reading; the reader doesn't own it, so it's closed separately, after the reader's
 *     done with.
 * @param allocator Where the buffer comes from; nothing's allocated until the first read_line.
 * @return The reader, which free_line_reader frees.
 */
make_line_reader :: fn(file : File, allocator := context.allocator) -> LineReader {
    return LineReader.{file = file, allocator = allocator}
}

/**
 * Give a line reader's buffer back.
 *
 * @param reader The reader; the last line read_line gave is invalid afterwards, and the reader can't be read again.
 */
free_line_reader :: fn(reader : ptr[mut LineReader]) {
    if reader.buffer.count > 0 {
        runtime.free_array(reader.buffer, reader.allocator)
    }
    reader.buffer = reader.buffer[0..<0]
    reader.start = 0
    reader.end = 0
}

/**
 * Read the next line.
 *
 * @param reader The reader.
 * @return The line without its line feed (or carriage return and line feed), a view of the reader's buffer that the
 *     next read_line or free_line_reader invalidates, so copy it to keep it; empty for an empty line. Null at the end,
 *     after the last line.
 * @error OutOfMemory The buffer couldn't grow to hold the line; what's read stays, for a read after there's memory.
 * @error AccessDenied The file wasn't opened for reading.
 * @error IsADirectory The file is a folder's handle.
 * @error Unsupported The target has no file system.
 * @error Other Anything else the system reported while reading.
 */
read_line :: fn(reader : ptr[mut LineReader]) -> Result[string?, OsError] {
    searched := reader.start
    loop {
        // A line feed in what's read already
        at := searched
        loop {
            if at >= reader.end || at >= reader.buffer.count {
                break
            }
            if reader.buffer[at] == cast[u8]('\n') {
                return .Ok(take_line(reader, at, at + 1))
            }
            at += 1
        }
        searched = reader.end
        if reader.ended {
            if reader.start >= reader.end {
                return .Ok(null)
            }
            return .Ok(take_line(reader, reader.end, reader.end))
        }
        // More: move what's left to the start, or grow when it fills the buffer
        if reader.start > 0 {
            left :: reader.end - reader.start
            if left > 0 {
                intrinsics.mem_copy(
                    cast[mut rawptr](reader.buffer.data),
                    cast[rawptr](reader.buffer.data) + reader.start,
                    left
                )
            }
            searched -= reader.start
            reader.start = 0
            reader.end = left
        }
        if reader.end == reader.buffer.count {
            size :: if reader.buffer.count == 0 { cast[usize](LINE_READER_START) } else { reader.buffer.count * 2 }
            larger, error :: runtime.new_array(u8, size, reader.allocator)
            if error != null {
                return .Error(.OutOfMemory)
            }
            if reader.end > 0 {
                intrinsics.mem_copy_non_overlapping(
                    cast[mut rawptr](larger.data),
                    cast[rawptr](reader.buffer.data),
                    reader.end
                )
            }
            if reader.buffer.count > 0 {
                runtime.free_array(reader.buffer, reader.allocator)
            }
            reader.buffer = larger
        }
        if reader.end >= reader.buffer.count {
            return .Error(.OutOfMemory)
        }
        count, error :: system_read(reader.file, reader.buffer[reader.end..<reader.buffer.count])
        if error != null {
            return .Error(error or_else .Other)
        }
        if count == 0 {
            reader.ended = true
        }
        reader.end += count
    }
}

/**
 * Give the line up to an end, and move past it.
 *
 * @param reader The reader.
 * @param line_end Where the line ends, at its line feed or the end of what's read.
 * @param next Where what's after it starts.
 * @return The line, without a carriage return at its end when a line feed followed it.
 */
take_line :: fn(reader : ptr[mut LineReader], line_end : usize, next : usize) -> string {
    start :: reader.start
    end := line_end
    if next > line_end && end > start && end <= reader.buffer.count && reader.buffer[end - 1] == cast[u8]('\r') {
        end -= 1
    }
    reader.start = next
    if start > end || end > reader.buffer.count {
        return ""
    }
    return string_of_bytes(reader.buffer[start..<end])
}
