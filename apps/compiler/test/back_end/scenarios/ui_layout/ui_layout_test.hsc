/*
 * std/ui/layout on its own: boxes shared along a row, content measured by a callback and given its width before its
 * height is asked for, boxes shrunk to no less than they can be, a scrolled column, and an index past the tree's.
 */

package ui_layout_test

import testing from "std:testing"
import layout from "std:ui/layout"

/** Content for the measurer: count words, each WORD wide, as many to a line as fit, a line LINE tall. */
Words :: struct {
    count : f32,
    /** How often each function was called. */
    widths : i32,
    heights : i32,
    /** The width given last. */
    given : f32,
}

WORD :: 10.0
LINE :: 8.0

words_width :: fn(data : rawptr, node : u32) -> layout.Width {
    words :: cast[ptr[mut Words]](data)
    words.widths += 1
    return layout.Width.{want = words.count * WORD, least = WORD}
}

words_height :: fn(data : rawptr, node : u32, width : f32) -> f32 {
    words :: cast[ptr[mut Words]](data)
    words.heights += 1
    words.given = width
    lines := cast[f32](0)
    left := words.count
    loop {
        left -= max(cast[f32](cast[i32](width / WORD)), 1)
        lines += 1
    }
    while left > 0
    return lines * LINE
}

lay :: fn(tree : ptr[mut layout.Tree], words : ptr[mut Words]) {
    layout.lay_out(tree, layout.Measurer.{data = words, width = words_width, height = words_height})
}

is_at :: fn(
    t : ptr[mut testing.T],
    tree : ptr[mut layout.Tree],
    node : u32,
    x : f32,
    y : f32,
    w : f32,
    h : f32,
    what : string
) {
    placed :: layout.node(tree, node)
    testing.expect_eq(t, placed.x, x, what)
    testing.expect_eq(t, placed.y, y, what)
    testing.expect_eq(t, placed.w, w, what)
    testing.expect_eq(t, placed.h, h, what)
}

shares_a_row #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words : Words
    root :: layout.add(
        &tree,
        layout.NO_NODE,
        layout.Node.{
            width = layout.fixed(200),
            height = layout.fixed(50),
            direction = .Row,
            padding_x = 10,
            padding_y = 5,
            gap = 10,
            align_y = .Center,
        }
    )
    left :: layout.add(&tree, root, layout.Node.{width = layout.fixed(40), height = layout.fixed(20)})
    one :: layout.add(&tree, root, layout.Node.{width = layout.grow(1), height = layout.grow()})
    three :: layout.add(&tree, root, layout.Node.{width = layout.grow(3), height = layout.percent(50)})
    lay(&tree, &words)
    is_at(t, &tree, root, 0, 0, 200, 50, "the root's as big as it's fixed")
    is_at(t, &tree, left, 10, 15, 40, 20, "a fixed box starts after the padding, centred across")
    is_at(t, &tree, one, 60, 5, 30, 40, "a growing one takes its weight's part of what's left")
    is_at(t, &tree, three, 100, 15, 90, 20, "and another three times it")
    testing.expect_eq(t, words.widths, 0, "nothing's measured that isn't content")
    return .Ok
}

wraps_measured_content #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words := Words.{count = 7}
    root :: layout.add(&tree, layout.NO_NODE, layout.Node.{width = layout.fixed(35), padding_x = 2, gap = 1})
    text :: layout.add(&tree, root, layout.Node.{measured = true})
    under :: layout.add(&tree, root, layout.Node.{width = layout.grow(), height = layout.fixed(4)})
    lay(&tree, &words)
    is_at(t, &tree, text, 2, 0, 31, 24, "seven words wrap to three lines in room for three a line")
    is_at(t, &tree, under, 2, 25, 31, 4, "and what's under them goes below the lines")
    testing.expect_eq(t, layout.node(&tree, root).h, 29, "the box fits both")
    testing.expect_eq(t, words.given, 31, "its height was asked for at the width it was given")
    testing.expect_eq(t, words.widths, 1, "its width once")
    testing.expect_eq(t, words.heights, 1, "its height once")
    return .Ok
}

shrinks_to_the_least #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words := Words.{count = 6}
    root :: layout.add(&tree, layout.NO_NODE, layout.Node.{width = layout.fixed(60), direction = .Row})
    text :: layout.add(&tree, root, layout.Node.{measured = true})
    kept :: layout.add(&tree, root, layout.Node.{width = layout.fixed(55), height = layout.fixed(1)})
    lay(&tree, &words)
    is_at(t, &tree, text, 0, 0, WORD, 6 * LINE, "content is squeezed to its longest word and no further")
    is_at(t, &tree, kept, WORD, 0, 55, 1, "and a fixed box isn't squeezed at all")
    return .Ok
}

scrolls_a_column #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words : Words
    root :: layout.add(
        &tree,
        layout.NO_NODE,
        layout.Node.{width = layout.fixed(50), height = layout.fixed(30), padding_y = 2, scrolls = true, scroll = 12}
    )
    _ = layout.add(&tree, root, layout.Node.{width = layout.grow(), height = layout.fixed(40)})
    second :: layout.add(&tree, root, layout.Node.{width = layout.grow(), height = layout.fixed(40)})
    lay(&tree, &words)
    is_at(t, &tree, second, 0, 30, 50, 40, "children keep their heights, moved up by the scroll")
    testing.expect_eq(t, layout.node(&tree, root).content_h, 84, "the content's height is known past what shows")
    return .Ok
}

keeps_room_for_a_bar #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words : Words
    root :: layout.add(
        &tree,
        layout.NO_NODE,
        layout.Node.{width = layout.fixed(100), padding_x = 5, bar = 10, align_x = .End}
    )
    wide :: layout.add(&tree, root, layout.Node.{width = layout.grow(), height = layout.fixed(1)})
    small :: layout.add(&tree, root, layout.Node.{width = layout.fixed(20), height = layout.fixed(1)})
    lay(&tree, &words)
    is_at(t, &tree, wide, 5, 0, 80, 1, "a child grows to the bar, not under it")
    is_at(t, &tree, small, 65, 1, 20, 1, "and one at the end stops before it")
    return .Ok
}

survives_bad_indexes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words : Words
    lay(&tree, &words)
    root :: layout.add(&tree, layout.NO_NODE, layout.Node.{width = layout.fixed(9)})
    layout.node(&tree, 77).w = 5
    testing.expect_eq(t, layout.node(&tree, 77).w, 0, "a write past the tree is lost")
    _ = layout.add(&tree, 77, layout.Node.{width = layout.fixed(3)})
    lay(&tree, &words)
    testing.expect_eq(t, layout.node(&tree, root).w, 9, "and changes nothing in it")
    layout.clear(&tree)
    testing.expect_eq(t, tree.nodes.count, 0, "a cleared tree is empty")
    return .Ok
}
