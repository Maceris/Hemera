package comments

zero :: 0 //C1: a line comment gets one space after its //

//TODO(someone): house markers too
minus_one :: -1

// C2: a run of line comments
// on lines of their own
// becomes one block
first :: 1

/* C3: a block comment's text moves off its opening line,
   each line gets a star, and the closing goes on a line of its own */
second :: 2

/** A one-line doc comment stays as it is */
third :: 3

    /*
       * C4: a comment is indented with the code it's in, stars and all
       */
fourth :: 4

/**
 * C7: tags in order, @param before @return before @error.
 *
 * @return The sum.
 * @error Overflow It didn't fit.
 * @param a The first.
 * @param b The second.
 */
add :: fn(a: int, b: int) -> int {
    return a + b // C8: one space before a trailing comment
}

/**
 * C5: a line that ends up over 120 columns once it's indented is broken at the last space that fits, its continuation starting with the same star.
 * @param value A tag's text that runs past 120 columns continues on the next line, indented 4 spaces past the tag's @, as later lines of it do.
 */
nested :: fn(value: int) {
    if value > 0 {
        if value > 1 {
/*
 * This comment was written with no indent at all, and indenting it with its code takes this line past the width.
 */
            use(value)
        }
    }
}

/**
 * C5: what's left of a broken line joins the paragraph's next line, which is broken in turn if it doesn't fit, so no word
 * is left on a line of its own: this line is long enough already that joining what's left of the line above runs it past
 * the width.
 * A list item isn't joined, nor is a code example, so what's left of a long line before one of them keeps a line of its own:
 * - an item
 *
 * @param value A tag's text joins the lines that go on with it too, indented 4 past the tag's @, as this one does here, and
 *     so its continuation runs on.
 * @return Another tag isn't joined to the one before it.
 */
reflowed :: fn(value : int) -> int {
    return value
}

/**
 * C5: a list item that runs past the width is broken too, its later lines lined up with the words after its marker:
 * - name: a list item long enough that it runs past 120 columns, so the formatter breaks it and lines up the rest of it.
 * 12. a numbered item is lined up past its number and the dot after it, however many digits the number has, all of them.
 *
 *     code_examples(that_run_past_the_width, are_kept_whole, since_breaking_them, would_change_what_they_say, at_all, ok)
 *
 * @param value A tag's text that's already continued on a second line keeps being broken where that line runs long:
 *     this continuation line, written by hand, runs past 120 columns, so it's broken 4 past the tag's @ like the first one.
 */
listed :: fn(value : int) -> int {
    return value
}

empty :: fn() {
    // A block with only a comment keeps it inside
}

long_comments :: fn(value: int) {
    if value > 0 {
        // A line comment on a line of its own that ends up past the width once indented becomes a block comment, broken there.
        /** So does a one-line doc comment that ends up past the width, staying a doc comment, broken where it fits there. */
        use(value)
        // One that holds a block comment's /* opening can't be one, as block comments nest, so it stays past the width.
        use(value) // A trailing comment stays after its code, however long, as there's nowhere else for it on this line.
    }
}

calls :: fn() {
    call(1, // a trailing comment breaks the call, staying after its item
        2)
    call(/* inline */ 3)
}

// A comment in a top-level #if's braces stays in them, with nothing else there, or before what is
#if OS == .Linux {
    // only this
}
#else_if OS == .Mac {
    // before a declaration
    MAC :: true
}
#else {
    // and in #else
}

// A union variant's comment goes after it, a |> stage's after it, and one in empty brackets stays between them
Shape :: union {
    Circle(f32), // a radius
    Square(f32), // a side
    Empty,       // nothing at all
}

placed :: fn() {
    g(/* nothing yet */)
    h(
        // nothing here either
    )
    a := Point.{/* zero */}
    b := Point.{
        // all zero
    }
    total := values
        |> filter(is_even) // the even ones
        |> map(squared)    // their squares
        |> sum()
}

// A comment between a chain's operands stays before its operator
chained :: fn() -> bool {
    return check(
        first
            && second
            // the last one
            && third
    )
}

wide_runs :: fn() {
    x := 1
    // Widths.Push(Region.Available().x * 0.40f);       // e.g. Use 40% of the width for the fields, leaving 60% for            labels.
    // Widths.Push(-Region.Available().x * 0.40f);      // e.g. Use 40% of the width for the labels, leaving 60% for fields.
    // Widths.Push(Fonts.Size() * -12);                     // e.g. Use some width for the labels, leaving the rest for fields.
    x += 1
}

// hemera-format: off
kept   ::   fn( a:int ) -> int   {   return a }
// hemera-format: on
formatted   ::   fn( a:int ) -> int   {   return a }
