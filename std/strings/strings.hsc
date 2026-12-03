package strings

import runtime from "base:runtime"
import text_buffer from "std:text_buffer"

/**
 * How many bytes format tries on the stack first, which most results fit in.
 *
 * A longer result is formatted again into memory from the allocator, twice as big each time until it fits.
 */
FORMAT_STACK_SIZE :: 256

/**
 * Make a new string of a format string with its values filled in, as text_buffer.append_format does it.
 *
 *     match strings.format("frame %", index) {
 *         case Ok(name) => keep(name)
 *         case Error(_) => {}
 *     }
 *
 * The result is #unrestricted: it's the allocator's memory, never the values', so it can be kept anywhere. A result
 * longer than FORMAT_STACK_SIZE is formatted more than once, into scratch memory from allocator that's freed again.
 *
 * @param format_string The text, with a % for each value (docs/format_strings.md).
 * @param values The values, read but not kept.
 * @param allocator Where the string comes from.
 * @return The string, the caller's, given back with free_string and the same allocator; an empty result allocates
 *     nothing.
 * @error OutOfMemory The allocator had no memory for the string, or for scratch memory to format it in; nothing is
 *     left allocated. Any other error the allocator gives is returned the same way.
 */
format :: fn(
    format_string : string,
    values : any...,
    allocator := context.allocator
) -> Result[string, runtime.AllocatorError] #unrestricted {
    storage : u8[FORMAT_STACK_SIZE]
    text := text_buffer.make(storage)
    text_buffer.append_format(&text, format_string, values)
    if !text.truncated {
        return clone(text_buffer.as_string(&text), allocator)
    }
    size : usize = FORMAT_STACK_SIZE * 2
    loop {
        bytes, error :: runtime.new_array(u8, size, allocator)
        match error {
            case Some(failure) => return .Error(failure)
            case None => {}
        }
        larger := text_buffer.make(bytes)
        text_buffer.append_format(&larger, format_string, values)
        if !larger.truncated {
            result :: clone(text_buffer.as_string(&larger), allocator)
            runtime.free_array(bytes, allocator)
            return result
        }
        runtime.free_array(bytes, allocator)
        size *= 2
    }
}

/**
 * Copy text into a new string.
 *
 * @param text The text, which can be anywhere: a view of the stack, or of memory about to be freed.
 * @param allocator Where the copy comes from.
 * @return The copy, the caller's, given back with free_string and the same allocator; #unrestricted, so it can be kept
 *     anywhere. Empty text gives "", allocating nothing.
 * @error OutOfMemory The allocator had no memory for the copy. Any other error the allocator gives is returned the same
 *     way.
 */
clone :: fn(text : string, allocator := context.allocator) -> Result[string, runtime.AllocatorError] #unrestricted {
    if text.count == 0 {
        return .Ok("")
    }
    bytes, error :: runtime.new_array(u8, text.count, allocator)
    match error {
        case Some(failure) => return .Error(failure)
        case None => {}
    }
    if bytes.count == 0 {
        return .Ok("")
    }
    for character, index in text {
        if index < bytes.count {
            bytes[index] = cast[u8](character)
        }
    }
    return .Ok(string_of(&bytes[0], bytes.count))
}

/**
 * Give back a string from format or clone, to the allocator it came from.
 *
 * @param text The string, invalid afterwards; an empty one is ignored, since it was never allocated.
 * @param allocator The allocator it came from.
 */
free_string :: fn(text : string, allocator := context.allocator) {
    if text.count == 0 {
        return void
    }
    runtime.free_array(bit_cast[u8[]](text), allocator)
}

/**
 * Tell whether two strings have the same bytes.
 *
 * @param a One string, only read.
 * @param b The string to compare it with, only read; which of the two is which doesn't matter.
 * @return True if they have the same count and bytes, byte for byte: no Unicode normalization or case folding.
 */
equal :: fn(a : string, b : string) -> bool {
    if a.count != b.count {
        return false
    }
    for character, index in a {
        if index >= b.count || b[index] != character {
            return false
        }
    }
    return true
}

/**
 * Take the bytes of text from start up to end, without copying.
 *
 * @param text The string to take from; it isn't copied, so the view is good only as long as its bytes are.
 * @param start The byte index of the first byte.
 * @param end The byte index past the last, not included. Both are clamped to the text, so a range past its end is cut
 *     short.
 * @return A view of text's bytes, good while they are; "" for an empty or backwards range. It can split a UTF-8
 *     character: indices are bytes.
 */
slice :: fn(text : string, start : usize, end : usize) -> string {
    last :: if end < text.count { end } else { text.count }
    if start >= last {
        return ""
    }
    return string_of(cast[ptr[u8]](cast[rawptr](text.data) + start), last - start)
}

/**
 * Tell whether text starts with a prefix.
 *
 * @param text The string to check, only read.
 * @param prefix The prefix; an empty one starts every text.
 * @return True if text's first bytes are prefix's.
 */
starts_with :: fn(text : string, prefix : string) -> bool {
    return prefix.count <= text.count && equal(slice(text, 0, prefix.count), prefix)
}

/**
 * Tell whether text ends with a suffix.
 *
 * @param text The string to check, only read.
 * @param suffix The suffix; an empty one ends every text.
 * @return True if text's last bytes are suffix's.
 */
ends_with :: fn(text : string, suffix : string) -> bool {
    return suffix.count <= text.count && equal(slice(text, text.count - suffix.count, text.count), suffix)
}

/**
 * Find where part first starts in text, from a byte index on.
 *
 * @param text The text to look in.
 * @param part What to look for; an empty part is found at start.
 * @param start The byte index to start looking at.
 * @return The byte index where part starts, at or after start; null if it isn't there, or start is past where it
 *     could fit.
 */
find :: fn(text : string, part : string, start : usize = 0) -> usize? {
    if part.count > text.count {
        return null
    }
    for index in start..<(text.count - part.count + 1) {
        if equal(slice(text, index, index + part.count), part) {
            return index
        }
    }
    return null
}

/**
 * Tell whether part is anywhere in text.
 *
 * @param text The text to look in.
 * @param part What to look for; an empty part is in every text.
 * @return True if find finds it.
 */
contains :: fn(text : string, part : string) -> bool {
    return find(text, part) != null
}

/**
 * Find where part last starts in text.
 *
 * @param text The text to look in.
 * @param part What to look for; an empty part is found at text.count, the end.
 * @return The byte index where the last part starts, so the found part may overlap an earlier one; null if it isn't
 *     there.
 */
find_last :: fn(text : string, part : string) -> usize? {
    if part.count > text.count {
        return null
    }
    index := text.count - part.count
    loop {
        if equal(slice(text, index, index + part.count), part) {
            return index
        }
        if index == 0 {
            return null
        }
        index -= 1
    }
}

/**
 * Take text without a prefix, without copying.
 *
 * @param text The string to cut; it isn't copied, so the view is good only as long as its bytes are.
 * @param prefix What text should start with; an empty prefix starts every text.
 * @return A view of what follows prefix in text; null if text doesn't start with it.
 */
cut_prefix :: fn(text : string, prefix : string) -> string? {
    if !starts_with(text, prefix) {
        return null
    }
    return slice(text, prefix.count, text.count)
}

/**
 * Take text without a suffix, without copying.
 *
 * @param text The string to cut; it isn't copied, so the view is good only as long as its bytes are.
 * @param suffix What text should end with; an empty suffix ends every text.
 * @return A view of what comes before suffix in text; null if text doesn't end with it.
 */
cut_suffix :: fn(text : string, suffix : string) -> string? {
    if !ends_with(text, suffix) {
        return null
    }
    return slice(text, 0, text.count - suffix.count)
}

/**
 * Compare two strings in byte order, as a sort of names wants them.
 *
 * @param a One string.
 * @param b The other.
 * @return -1 when a comes first, 1 when b does, 0 when they're equal. The first byte that differs decides, as an
 *     unsigned number, so UTF-8 text sorts by code point; when one is the start of the other, the shorter comes first.
 *     No Unicode collation or case folding.
 */
compare :: fn(a : string, b : string) -> int {
    for character, index in a {
        if index >= b.count {
            return 1
        }
        other :: b[index]
        if cast[u8](character) != cast[u8](other) {
            return if cast[u8](character) < cast[u8](other) { -1 } else { 1 }
        }
    }
    return if a.count < b.count { -1 } else { 0 }
}

/**
 * Tell whether two strings are the same but for the case of ASCII letters, like HTTP header names or hex digits.
 *
 * @param a One string.
 * @param b The other.
 * @return True if they have the same count and their bytes are equal once A to Z are taken as a to z. Letters past
 *     ASCII must match exactly: no Unicode case folding.
 */
equal_ignoring_case :: fn(a : string, b : string) -> bool {
    if a.count != b.count {
        return false
    }
    for character, index in a {
        if index >= b.count || to_lower(b[index]) != to_lower(character) {
            return false
        }
    }
    return true
}

/**
 * Tell whether a character is a space, as trim takes them.
 *
 * @param character One byte of text: the bytes of a UTF-8 character past ASCII are never spaces.
 * @return True for a space, tab, carriage return or newline; false for anything else, other Unicode spaces included.
 */
is_space :: fn(character : char) -> bool {
    return character == ' ' || character == '\t' || character == '\r' || character == '\n'
}

/**
 * Take text without the spaces (is_space) at either end, without copying.
 *
 * @param text The string to trim; it isn't copied, so the view is good only as long as its bytes are.
 * @return A view of text's bytes, good while they are; "" if it's all spaces.
 */
trim :: fn(text : string) -> string {
    return trim_end(trim_start(text))
}

/**
 * Take text without the spaces (is_space) at its start, without copying.
 *
 * @param text The string to trim; it isn't copied, so the view is good only as long as its bytes are.
 * @return A view of text's bytes from its first that isn't a space, good while they are; "" if it's all spaces.
 */
trim_start :: fn(text : string) -> string {
    start : usize = 0
    for character in text {
        if !is_space(character) {
            break
        }
        start += 1
    }
    return slice(text, start, text.count)
}

/**
 * Take text without the spaces (is_space) at its end, without copying.
 *
 * @param text The string to trim; it isn't copied, so the view is good only as long as its bytes are.
 * @return A view of text's bytes up to its last that isn't a space, good while they are; "" if it's all spaces.
 */
trim_end :: fn(text : string) -> string {
    end := text.count
    loop {
        if end == 0 || !is_space(text[end - 1]) {
            break
        }
        end -= 1
    }
    return slice(text, 0, end)
}

/**
 * Take text without any of some bytes at either end, without copying, like the quotes around a value or the zeros
 * after a decimal point.
 *
 * @param text The string to trim; it isn't copied, so the view is good only as long as its bytes are.
 * @param characters The bytes to take off, in any order, each counted once however often it's given. A byte of a UTF-8
 *     character past ASCII is taken off on its own, so give only ASCII to keep the result valid UTF-8. Empty takes
 *     nothing off.
 * @return A view of text's bytes from the first not in characters to the last, good while they are; "" if every byte
 *     is.
 */
trim_any :: fn(text : string, characters : string) -> string {
    start : usize = 0
    for character in text {
        if !has_byte(characters, character) {
            break
        }
        start += 1
    }
    end := text.count
    loop {
        if end <= start || !has_byte(characters, text[end - 1]) {
            break
        }
        end -= 1
    }
    return slice(text, start, end)
}

/** Whether a byte is among characters. */
has_byte :: fn(characters : string, wanted : char) -> bool {
    for character in characters {
        if character == wanted {
            return true
        }
    }
    return false
}

/**
 * The lines of text, a line at a time, without copying.
 *
 *     lines := strings.lines(text)
 *     loop {
 *         line :: strings.next_line(&lines) or_break
 *         use(line)
 *     }
 *
 * A line ends at a newline, which isn't in it, nor is a carriage return before it, so text from Windows reads the
 * same. A newline at the very end ends the last line rather than starting another, and "" has no lines. #scoped, since
 * it views the text, which may be a buffer on the stack.
 */
Lines :: struct #scoped {
    /** What's left of the text, after the lines given so far and their newlines. */
    rest : string,
}

/**
 * Start going through text's lines.
 *
 * @param text The text, which the lines are views of: it must outlive them, and the Lines.
 * @return The lines, given one at a time by next_line.
 */
lines :: fn(text : string) -> Lines {
    return Lines.{rest = text}
}

/**
 * Give the next line.
 *
 * @param lines The lines, moved on past this one.
 * @return The line, a view of the text without its newline or a carriage return before it; "" for an empty line;
 *     null once every line has been given.
 */
next_line :: fn(lines : ptr[mut Lines]) -> string? {
    if lines.rest.count == 0 {
        return null
    }
    line := lines.rest
    match find(lines.rest, "\n") {
        case Some(found) => {
            line = slice(lines.rest, 0, found)
            lines.rest = slice(lines.rest, found + 1, lines.rest.count)
        }
        case None => lines.rest = ""
    }
    return cut_suffix(line, "\r") or_else line
}

/**
 * The words of text, a word at a time, without copying: the runs of bytes between spaces (is_space), like the fields
 * of a line of a table or a command.
 *
 *     words := strings.fields("  ls   -l ")
 *     loop {
 *         word :: strings.next_field(&words) or_break    // "ls", then "-l"
 *         use(word)
 *     }
 *
 * Spaces at either end, or several together, give no empty words, so text that's all spaces has none. #scoped, as
 * Lines is.
 */
Fields :: struct #scoped {
    /** What's left of the text, after the words given so far. */
    rest : string,
}

/**
 * Start going through text's words.
 *
 * @param text The text, which the words are views of: it must outlive them, and the Fields.
 * @return The words, given one at a time by next_field.
 */
fields :: fn(text : string) -> Fields {
    return Fields.{rest = text}
}

/**
 * Give the next word.
 *
 * @param words The words, moved on past this one.
 * @return The word, a view of the text with no spaces in it and never empty; null once every word has been given.
 */
next_field :: fn(words : ptr[mut Fields]) -> string? {
    rest :: trim_start(words.rest)
    if rest.count == 0 {
        words.rest = ""
        return null
    }
    end : usize = 0
    for character in rest {
        if is_space(character) {
            break
        }
        end += 1
    }
    words.rest = slice(rest, end, rest.count)
    return slice(rest, 0, end)
}

/**
 * The pieces of text between each separator, a piece at a time, without copying.
 *
 *     pieces := strings.split("a,b,,c", ",")
 *     loop {
 *         match strings.next(&pieces) {
 *             case Some(piece) => use(piece)    // "a", "b", "", "c"
 *             case None => break
 *         }
 *     }
 *
 * Text without the separator is one piece, and "" is one empty piece. An empty separator gives
 * the whole text as one piece.
 */
Split :: struct {
    /** What's left of the text, after the pieces given so far and their separators. */
    rest : string,
    /** What the text is split at; empty to give the whole text as one piece. */
    separator : string,
    /** Whether the last piece was given, so next gives no more. */
    done : bool,
}

/**
 * Start splitting text at each separator.
 *
 * @param text The text, which the pieces are views of: it must outlive them, and the Split.
 * @param separator What to split at, which isn't in any piece; empty to give the whole text as one piece.
 * @return The pieces, given one at a time by next.
 */
split :: fn(text : string, separator : string) -> Split {
    return Split.{rest = text, separator = separator, done = false}
}

/**
 * Give the next piece of a split.
 *
 * @param pieces The split, moved on past the piece.
 * @return The piece, a view of the text, empty between two separators in a row or at either end; null once every
 *     piece has been given. There's always at least one piece, "" for empty text.
 */
next :: fn(pieces : ptr[mut Split]) -> string? {
    if pieces.done {
        return null
    }
    if pieces.separator.count > 0 {
        match find(pieces.rest, pieces.separator) {
            case Some(found) => {
                piece :: slice(pieces.rest, 0, found)
                pieces.rest = slice(pieces.rest, found + pieces.separator.count, pieces.rest.count)
                return piece
            }
            case None => {}
        }
    }
    pieces.done = true
    return pieces.rest
}
