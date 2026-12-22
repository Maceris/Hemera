/*
 * Constants holding views of arrays made in place: strings and views worked out by running code, which point to
 * temporaries of that code, and views of array literals and #file_data, which are kept in the program
 * (docs/compilation.md, docs/directives.md).
 */

package constant_views

import testing from "std:testing"

/** A file kept in the program. */
File :: struct {
    /** What it's called. */
    name : string,
    /** Its bytes. */
    data : u8[],
}

/** Files kept as views, next to an array literal's. */
FILES :: File.[
    File.{name = "first", data = #file_data("first.txt")},
    File.{name = "second", data = #file_data("second.txt")},
    File.{name = "literal", data = u8.[104, 105]},
    File.{name = "named", data = NAMED}
]

/** A constant array, which FILES has a view of. */
NAMED :: #file_data("first.txt")

/** One view on its own. */
VIEW : u8[] : #file_data("second.txt")

/** A view of views. */
ROWS : int[][] : int[].[int.[1, 2, 3], int.[4], int.[5, 6]]

/** Many strings, each of an array made in place, so their bytes take up much of the running code's stack. */
TEXTS :: string.[
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt")),
    string_of_bytes(#file_data("first.txt")), string_of_bytes(#file_data("second.txt"))
]

/**
 * Give back what it's given, so a constant calling it is worked out by running it.
 *
 * @param items The items.
 * @return items, the same view.
 */
same :: fn(items : int[]) -> int[] {
    return items
}

/** A view that running code gave, of a literal made in place. */
CALLED :: same(int.[7, 8, 9])

/**
 * Add up items.
 *
 * @param items The items.
 * @return Their sum, 0 for none.
 */
sum :: fn(items : int[]) -> int {
    total := 0
    for item in items {
        total += item
    }
    return total
}

strings_of_arrays_made_in_place #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    wrong := 0
    for text, i in TEXTS {
        expected :: if i % 2 == 0 { "the first file" } else { "another, the second" }
        if text != expected {
            wrong += 1
        }
    }
    testing.expect_eq(t, wrong, 0, "each string is its file's text")
    inline := #run string_of_bytes(#file_data("second.txt"))
    testing.expect_eq(t, inline, "another, the second", "in a function")
    return .Ok
}

views_running_code_gives #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, CALLED.count, 3, "its count")
    testing.expect_eq(t, sum(CALLED), 24, "its elements")
    return .Ok
}

views_of_arrays_in_constants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, string_of_bytes(FILES[0].data), "the first file", "a struct's view of a file")
    testing.expect_eq(t, string_of_bytes(FILES[1].data), "another, the second", "the next one's")
    testing.expect_eq(t, string_of_bytes(FILES[2].data), "hi", "a view of a literal")
    testing.expect_eq(t, string_of_bytes(FILES[3].data), "the first file", "a view of a named constant")
    testing.expect_eq(t, string_of_bytes(VIEW), "another, the second", "a view on its own")
    total := 0
    for row in ROWS {
        total = total * 100 + sum(row)
    }
    testing.expect_eq(t, total, 60411, "a view of views")
    return .Ok
}

views_of_arrays_while_compiling #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text := #run string_of_bytes(FILES[1].data)
    testing.expect_eq(t, text, "another, the second", "running code reads them too")
    return .Ok
}
