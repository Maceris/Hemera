package strings

import runtime from "base:runtime"

/*
 * New strings made from others. Each is the caller's, from the allocator it was given, and given back with free_string
 * and that allocator; #unrestricted, so it can be kept anywhere. An empty result is "", allocating nothing.
 */

/**
 * Join strings into a new one, with a separator between each and the next.
 *
 * @param pieces The strings, in order, only read; none gives "".
 * @param separator What goes between each piece and the next, not before the first or after the last.
 * @param allocator Where the string comes from.
 * @return The pieces joined: `join(string.["a", "b", "c"], ", ")` is "a, b, c".
 * @error OutOfMemory The allocator had no memory for the string, or its size is more than a usize holds; nothing is
 *     left allocated. Any other error the allocator gives is returned the same way.
 */
join :: fn(
    pieces : string[],
    separator : string,
    allocator := context.allocator
) -> Result[string, runtime.AllocatorError] #unrestricted {
    total : usize = 0
    for piece, index in pieces {
        if index > 0 {
            total = add_size(total, separator.count) or_return .Error(.OutOfMemory)
        }
        total = add_size(total, piece.count) or_return .Error(.OutOfMemory)
    }
    if total == 0 {
        return .Ok("")
    }
    bytes, error :: runtime.new_array(u8, total, allocator)
    match error {
        case Some(failure) => return .Error(failure)
        case None => {}
    }
    at : usize = 0
    for piece, index in pieces {
        if index > 0 {
            at = put(bytes, at, separator)
        }
        at = put(bytes, at, piece)
    }
    return .Ok(string_of_bytes(bytes))
}

/**
 * Put strings together into a new one.
 *
 * @param pieces The strings, in order, only read; none gives "".
 * @param allocator Where the string comes from.
 * @return The pieces one after another, as join with an empty separator gives them.
 * @error OutOfMemory As join gives it.
 */
concat :: fn(pieces : string[], allocator := context.allocator) -> Result[string, runtime.AllocatorError] #unrestricted {
    return join(pieces, "", allocator)
}

/**
 * Make a new string of text with every part in it replaced.
 *
 * @param text The text, only read.
 * @param part What to replace. The places are found from the start, each after the one before, so they never overlap:
 *     "aa" in "aaa" is replaced once. An empty part replaces nothing, giving a copy of text.
 * @param replacement What goes in each place instead; it may be empty, to take every part out.
 * @param allocator Where the string comes from.
 * @return The text with the replacements made.
 * @error OutOfMemory The allocator had no memory for the string, or its size is more than a usize holds; nothing is
 *     left allocated. Any other error the allocator gives is returned the same way.
 */
replace :: fn(
    text : string,
    part : string,
    replacement : string,
    allocator := context.allocator
) -> Result[string, runtime.AllocatorError] #unrestricted {
    if part.count == 0 {
        return clone(text, allocator)
    }
    // The size: text without each part, with a replacement for each
    total := text.count
    at : usize = 0
    loop {
        found :: find(text, part, at) or_break
        total = add_size(total - part.count, replacement.count) or_return .Error(.OutOfMemory)
        at = found + part.count
    }
    if total == 0 {
        return .Ok("")
    }
    bytes, error :: runtime.new_array(u8, total, allocator)
    match error {
        case Some(failure) => return .Error(failure)
        case None => {}
    }
    written : usize = 0
    at = 0
    loop {
        found :: find(text, part, at) or_break
        written = put(bytes, written, slice(text, at, found))
        written = put(bytes, written, replacement)
        at = found + part.count
    }
    put(bytes, written, slice(text, at, text.count))
    return .Ok(string_of_bytes(bytes))
}

/**
 * Make a new string of text over and over.
 *
 * @param text The text, only read.
 * @param count How many times; 0 gives "".
 * @param allocator Where the string comes from.
 * @return text count times, one after another.
 * @error OutOfMemory The allocator had no memory for the string, or its size is more than a usize holds; nothing is
 *     left allocated. Any other error the allocator gives is returned the same way.
 */
repeat :: fn(text : string, count : usize, allocator := context.allocator) -> Result[string, runtime.AllocatorError] #unrestricted {
    if text.count == 0 || count == 0 {
        return .Ok("")
    }
    if count > ~cast[usize](0) / text.count {
        return .Error(.OutOfMemory)
    }
    bytes, error :: runtime.new_array(u8, text.count * count, allocator)
    match error {
        case Some(failure) => return .Error(failure)
        case None => {}
    }
    at : usize = 0
    for time in 0..<count {
        at = put(bytes, at, text)
    }
    return .Ok(string_of_bytes(bytes))
}

/**
 * Make a copy of text with its ASCII letters lowercase.
 *
 * @param text The text, only read.
 * @param allocator Where the string comes from.
 * @return The copy, the same count of bytes, with A to Z made a to z; every other byte, those of letters past ASCII
 *     included, as it was. No Unicode case mapping.
 * @error OutOfMemory The allocator had no memory for the copy. Any other error the allocator gives is returned the same
 *     way.
 */
lowercase :: fn(text : string, allocator := context.allocator) -> Result[string, runtime.AllocatorError] #unrestricted {
    return copy_mapped(text, false, allocator)
}

/**
 * Make a copy of text with its ASCII letters uppercase.
 *
 * @param text The text, only read.
 * @param allocator Where the string comes from.
 * @return The copy, the same count of bytes, with a to z made A to Z; every other byte as it was, as lowercase keeps
 *     them.
 * @error OutOfMemory As lowercase gives it.
 */
uppercase :: fn(text : string, allocator := context.allocator) -> Result[string, runtime.AllocatorError] #unrestricted {
    return copy_mapped(text, true, allocator)
}

/** Copy text, each ASCII letter made uppercase or lowercase. */
copy_mapped :: fn(
    text : string,
    upper : bool,
    allocator : runtime.Allocator
) -> Result[string, runtime.AllocatorError] #unrestricted {
    if text.count == 0 {
        return .Ok("")
    }
    bytes, error :: runtime.new_array(u8, text.count, allocator)
    match error {
        case Some(failure) => return .Error(failure)
        case None => {}
    }
    for character, index in text {
        if index < bytes.count {
            mapped :: if upper { to_upper(character) } else { to_lower(character) }
            bytes[index] = cast[u8](mapped)
        }
    }
    return .Ok(string_of_bytes(bytes))
}

/** Copy text into bytes at an offset, as much of it as fits; give where the copy ends. */
put :: fn(into : mut u8[], at : usize, text : string) -> usize {
    for character, index in text {
        if at + index < into.count {
            into[at + index] = cast[u8](character)
        }
    }
    return at + text.count
}

/** a + b, or null when that's more than a usize holds. */
add_size :: fn(a : usize, b : usize) -> usize? {
    if b > ~cast[usize](0) - a {
        return null
    }
    return a + b
}
