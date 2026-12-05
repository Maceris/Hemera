/*
 * std/strings: finding from the end, cutting and trimming, comparing, lines and fields, the new strings join,
 * concat, replace, repeat, lowercase and uppercase make, and joins into fixed bytes.
 */
package strings_test

import strings from "std:strings"
import testing from "std:testing"

finds_from_the_end #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, strings.find_last("a.b.c", "."), 3, "the last dot")
    testing.expect_eq(t, strings.find_last("abcabc", "abc"), 3, "the last of two")
    testing.expect_eq(t, strings.find_last("aaa", "aa"), 1, "overlapping an earlier one")
    testing.expect_eq(t, strings.find_last("abc", "abc"), 0, "the whole text")
    testing.expect_eq(t, strings.find_last("abc", ""), 3, "empty, at the end")
    testing.expect_none(t, strings.find_last("abc", "x"), "not there")
    testing.expect_none(t, strings.find_last("ab", "abc"), "longer than the text")
    testing.expect_none(t, strings.find_last("", "a"), "in nothing")
    return .Ok
}

cuts_and_trims #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, strings.cut_prefix("--verbose", "--"), "verbose", "a prefix")
    testing.expect_none(t, strings.cut_prefix("-v", "--"), "not the prefix")
    testing.expect_eq(t, strings.cut_suffix("main.hsc", ".hsc"), "main", "a suffix")
    testing.expect_none(t, strings.cut_suffix("main.c", ".hsc"), "not the suffix")
    testing.expect_eq(t, strings.cut_prefix("abc", ""), "abc", "an empty prefix")
    testing.expect_eq(t, strings.trim_start("  a b  "), "a b  ", "spaces at the start")
    testing.expect_eq(t, strings.trim_end("  a b \r\n"), "  a b", "spaces at the end")
    testing.expect_eq(t, strings.trim(" \t "), "", "all spaces")
    testing.expect_eq(t, strings.trim_any("\"quoted\"", "\""), "quoted", "quotes")
    testing.expect_eq(t, strings.trim_any("1.500", "0"), "1.5", "zeros at the end")
    testing.expect_eq(t, strings.trim_any("xyxhixy", "yx"), "hi", "several, in any order")
    testing.expect_eq(t, strings.trim_any("xxx", "x"), "", "every byte")
    testing.expect_eq(t, strings.trim_any("abc", ""), "abc", "nothing to take off")
    return .Ok
}

compares #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, strings.compare("apple", "banana"), -1, "a first")
    testing.expect_eq(t, strings.compare("pear", "peach"), 1, "b first")
    testing.expect_eq(t, strings.compare("same", "same"), 0, "equal")
    testing.expect_eq(t, strings.compare("app", "apple"), -1, "the start of the other first")
    testing.expect_eq(t, strings.compare("apple", "app"), 1, "and the other way")
    testing.expect_eq(t, strings.compare("", ""), 0, "both empty")
    testing.expect_eq(t, strings.compare("Z", "a"), -1, "uppercase before lowercase")
    testing.expect_eq(t, strings.compare("é", "z"), 1, "past ASCII after it, as unsigned bytes")
    testing.expect(t, strings.equal_ignoring_case("Content-Length", "content-LENGTH"), "the case of letters")
    testing.expect(t, !strings.equal_ignoring_case("abc", "abd"), "other letters")
    testing.expect(t, !strings.equal_ignoring_case("abc", "ab"), "other counts")
    testing.expect(t, !strings.equal_ignoring_case("[", "{"), "not letters")
    return .Ok
}

goes_through_lines #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    expected :: string.["one", "", "three", "four"]
    lines := strings.lines("one\n\r\nthree\r\nfour\n")
    for line in expected {
        testing.expect_eq(t, strings.next_line(&lines), line, "the next line")
    }
    testing.expect_none(t, strings.next_line(&lines), "no line after a newline at the end")
    testing.expect_none(t, strings.next_line(&lines), "nor after that")
    unended := strings.lines("a\nb")
    testing.expect_eq(t, strings.next_line(&unended), "a", "the first")
    testing.expect_eq(t, strings.next_line(&unended), "b", "the last, without a newline")
    testing.expect_none(t, strings.next_line(&unended), "then none")
    empty := strings.lines("")
    testing.expect_none(t, strings.next_line(&empty), "no lines in nothing")
    blank := strings.lines("\n")
    testing.expect_eq(t, strings.next_line(&blank), "", "one empty line")
    testing.expect_none(t, strings.next_line(&blank), "and only one")
    return .Ok
}

goes_through_fields #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    words := strings.fields("  ls \t -l\n/tmp  ")
    testing.expect_eq(t, strings.next_field(&words), "ls", "the first")
    testing.expect_eq(t, strings.next_field(&words), "-l", "the second")
    testing.expect_eq(t, strings.next_field(&words), "/tmp", "the third")
    testing.expect_none(t, strings.next_field(&words), "no empty word for spaces at the end")
    spaces := strings.fields(" \t ")
    testing.expect_none(t, strings.next_field(&spaces), "none in spaces")
    one := strings.fields("word")
    testing.expect_eq(t, strings.next_field(&one), "word", "a word alone")
    testing.expect_none(t, strings.next_field(&one), "then none")
    return .Ok
}

joins_into_fixed_bytes #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    storage : u8[8]
    testing.expect_eq(t, strings.join_into(storage, string.["a", "b", "c"], ", "), "a, b, c", "all of it fits")
    testing.expect_eq(t, strings.join_into(storage, string.[], ", "), "", "nothing joined")
    testing.expect_eq(t, strings.concat_into(storage, string.["ab", "", "cd"]), "abcd", "concatenated")
    testing.expect_eq(t, strings.concat_into(storage, string.["abcdef", "ghij"]), "abcdefgh", "cut where it ends")
    // A separator goes in whole or not at all
    testing.expect_eq(t, strings.join_into(storage, string.["abcdefg", "h"], ", "), "abcdefg", "no part of a separator")
    testing.expect_eq(t, strings.join_into(storage, string.["abcdef", "g"], ", "), "abcdef", "no separator without g")
    testing.expect_eq(t, strings.join_into(storage, string.["abcde", "fgh"], ", "), "abcde, f", "and what fits")
    // Never inside a character: é is two bytes, € three
    testing.expect_eq(t, strings.concat_into(storage, string.["abcdefg", "é"]), "abcdefg", "é doesn't fit in one byte")
    testing.expect_eq(t, strings.concat_into(storage, string.["abcde", "€"]), "abcde€", "€ fits in three")
    testing.expect_eq(t, strings.concat_into(storage, string.["abcdef", "€"]), "abcdef", "but not in two")
    testing.expect_eq(t, strings.concat_into(storage, string.["ab", "éé€"]), "abéé", "cut after the last whole one")
    empty : mut u8[]
    testing.expect_eq(t, strings.join_into(empty, string.["a", "b"], ","), "", "nothing fits in nothing")
    return .Ok
}

makes_new_strings #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    joined :: testing.require_ok(t, strings.join(string.["a", "b", "c"], ", "), "join")?
    defer strings.free_string(joined)
    testing.expect_eq(t, joined, "a, b, c", "joined")
    testing.expect_eq(t, testing.require_ok(t, strings.join(string.[], ", "), "join nothing")?, "", "nothing joined")
    alone :: testing.require_ok(t, strings.join(string.["alone"], ", "), "join one")?
    defer strings.free_string(alone)
    testing.expect_eq(t, alone, "alone", "one piece, no separator")
    together :: testing.require_ok(t, strings.concat(string.["ab", "", "cd"]), "concat")?
    defer strings.free_string(together)
    testing.expect_eq(t, together, "abcd", "concatenated")

    replaced :: testing.require_ok(t, strings.replace("a-b-c", "-", "+-+"), "replace")?
    defer strings.free_string(replaced)
    testing.expect_eq(t, replaced, "a+-+b+-+c", "replaced, longer")
    shorter :: testing.require_ok(t, strings.replace("one two two", "two", "2"), "replace shorter")?
    defer strings.free_string(shorter)
    testing.expect_eq(t, shorter, "one 2 2", "replaced, shorter")
    once :: testing.require_ok(t, strings.replace("aaa", "aa", "b"), "replace overlapping")?
    defer strings.free_string(once)
    testing.expect_eq(t, once, "ba", "never overlapping")
    gone :: testing.require_ok(t, strings.replace("xx", "x", ""), "replace with nothing")?
    testing.expect_eq(t, gone, "", "everything taken out")
    same :: testing.require_ok(t, strings.replace("abc", "", "x"), "replace nothing")?
    defer strings.free_string(same)
    testing.expect_eq(t, same, "abc", "an empty part replaces nothing")

    repeated :: testing.require_ok(t, strings.repeat("ab", 3), "repeat")?
    defer strings.free_string(repeated)
    testing.expect_eq(t, repeated, "ababab", "three times")
    testing.expect_eq(t, testing.require_ok(t, strings.repeat("ab", 0), "repeat none")?, "", "no times")
    testing.expect_error(t, strings.repeat("ab", ~cast[usize](0)), .OutOfMemory, "more than a usize holds")

    lower :: testing.require_ok(t, strings.lowercase("Hello, ÉMILE!"), "lowercase")?
    defer strings.free_string(lower)
    testing.expect_eq(t, lower, "hello, Émile!", "ASCII letters only")
    upper :: testing.require_ok(t, strings.uppercase("Hello, world"), "uppercase")?
    defer strings.free_string(upper)
    testing.expect_eq(t, upper, "HELLO, WORLD", "uppercase")
    return .Ok
}
