/*
 * Two optionals compared with == and != (docs/types.md, Optionals): equal when both hold nothing, or both hold values
 * that are equal.
 */

package optional_comparisons

import testing from "std:testing"

/**
 * Find text, as a lookup that may come up empty would.
 *
 * @param text Any text.
 * @return The text itself; none when it's empty.
 */
found :: fn(text : string) -> string? {
    if text.count == 0 {
        return null
    }
    return text
}

compares_optional_numbers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    five : u64? = 5
    other_five : u64? = 5
    six : u64? = 6
    none : u64? = null
    other_none : u64? = null
    testing.expect(t, five == other_five && !(five != other_five), "two optionals holding equal values are equal")
    testing.expect(t, five != six && !(five == six), "two optionals holding different values differ")
    testing.expect(
        t,
        five != none && none != five,
        "one holding a value differs from one holding nothing, either way round"
    )
    testing.expect(t, none == other_none && !(none != other_none), "two holding nothing are equal")
    return .Ok
}

compares_optional_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(
        t,
        found("abc") == found("abc") && found("abc") != found("abd"),
        "strings held compare by their bytes"
    )
    testing.expect(
        t,
        found("") == found("") && found("") != found("abc"),
        "two empty finds are equal, and differ from a found string"
    )
    return .Ok
}

compares_optional_strings_with_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Variables, rather than constants, which are made optional themselves
    for text in string.["abc", "a longer one"] {
        testing.expect(t, found(text) == text && text == found(text), "one that holds the text, either way round")
        testing.expect(t, !(found(text) != text) && !(text != found(text)), "and isn't different")
        testing.expect(t, found("abd") != text && text != found("abd"), "one that holds another of the same length")
        testing.expect(t, found("") != text && text != found(""), "one that holds none")
    }
    empty := ""
    testing.expect(t, found("") != empty, "none isn't an empty text")
    return .Ok
}

/** A handle, as a lookup would give. */
Id :: struct {
    index : u32,
    generation : u32,
}

find_id :: fn(index : u32) -> Id? {
    if index == 0 {
        return null
    }
    return Id.{index = index, generation = 7}
}

compares_optional_structs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    id := Id.{index = 3, generation = 7}
    testing.expect(t, find_id(3) == id && !(find_id(3) != id), "an optional holding a struct equals the same struct")
    testing.expect(t, id == find_id(3) && id != find_id(4), "either way round")
    testing.expect(t, find_id(0) != id && !(id == find_id(0)), "one holding nothing equals no struct")
    testing.expect(t, find_id(3) == find_id(3) && find_id(3) != find_id(4), "two optionals holding structs")
    testing.expect(t, find_id(0) == find_id(0) && find_id(0) != find_id(3), "and holding none")
    return .Ok
}
