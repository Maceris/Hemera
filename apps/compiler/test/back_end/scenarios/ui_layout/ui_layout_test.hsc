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

takes_a_percent_with_an_offset #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words : Words
    root :: layout.add(&tree, layout.NO_NODE, layout.Node.{width = layout.fixed(200), direction = .Row})
    half :: layout.add(&tree, root, layout.Node.{width = layout.percent(50, -20), height = layout.fixed(1)})
    more :: layout.add(&tree, root, layout.Node.{width = layout.percent(25, 5), height = layout.fixed(1)})
    none :: layout.add(&tree, root, layout.Node.{width = layout.percent(5, -30), height = layout.fixed(1)})
    lay(&tree, &words)
    is_at(t, &tree, half, 0, 0, 80, 1, "pixels are taken off a percent")
    is_at(t, &tree, more, 80, 0, 55, 1, "or added to it")
    is_at(t, &tree, none, 135, 0, 0, 1, "but never to less than nothing")
    return .Ok
}

overlays_children #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words : Words
    root :: layout.add(&tree, layout.NO_NODE, layout.Node.{width = layout.fixed(300), height = layout.fixed(300)})
    fits :: layout.add(
        &tree,
        root,
        layout.Node.{direction = .Overlay, padding_x = 10, padding_y = 10, gap = 50, align_x = .Center}
    )
    wide :: layout.add(&tree, fits, layout.Node.{width = layout.fixed(100), height = layout.fixed(20)})
    tall :: layout.add(&tree, fits, layout.Node.{width = layout.fixed(30), height = layout.fixed(80)})
    fill :: layout.add(&tree, fits, layout.Node.{width = layout.grow(), height = layout.grow()})
    corner :: layout.add(
        &tree,
        fits,
        layout.Node.{
            width = layout.fixed(10),
            height = layout.fixed(10),
            anchor_x = .End,
            anchor_y = .End,
            shift_x = 4,
            shift_y = -3,
        }
    )
    lay(&tree, &words)
    is_at(t, &tree, fits, 0, 0, 120, 100, "it fits the widest and the tallest, with no gaps")
    is_at(t, &tree, wide, 10, 10, 100, 20, "each starts from the same corner")
    is_at(t, &tree, tall, 45, 10, 30, 80, "aligned by the box's where it has no anchor")
    is_at(t, &tree, fill, 10, 10, 100, 80, "one that grows fills it")
    is_at(t, &tree, corner, 104, 77, 10, 10, "and one with anchors is by its own, moved by its shift")
    return .Ok
}

floats_by_a_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words := Words.{count = 6}
    root :: layout.add(
        &tree,
        layout.NO_NODE,
        layout.Node.{width = layout.fixed(200), height = layout.fixed(100), padding_x = 20, padding_y = 10}
    )
    button :: layout.add(&tree, root, layout.Node.{width = layout.fixed(60), height = layout.fixed(20)})
    menu :: layout.add(
        &tree,
        root,
        layout.Node.{width = layout.percent(100, 10), float = layout.Float.{to = button, shift_y = 2}}
    )
    item :: layout.add(&tree, menu, layout.Node.{width = layout.grow(), height = layout.fixed(30)})
    after :: layout.add(&tree, root, layout.Node.{width = layout.fixed(60), height = layout.fixed(20)})
    bottom :: layout.add(&tree, root, layout.Node.{width = layout.fixed(60), height = layout.fixed(35)})
    up :: layout.add(
        &tree,
        root,
        layout.Node.{
            width = layout.fixed(50),
            height = layout.fixed(30),
            float = layout.Float.{to = bottom, shift_y = 2},
        }
    )
    big :: layout.add(
        &tree,
        root,
        layout.Node.{width = layout.fixed(190), height = layout.fixed(130), float = layout.Float.{to = after}}
    )
    centred :: layout.add(
        &tree,
        root,
        layout.Node.{
            width = layout.fixed(40),
            height = layout.fixed(10),
            float = layout.Float.{at_x = .Center, at_y = .Center, from_x = .Center, from_y = .Center},
        }
    )
    lay(&tree, &words)
    is_at(t, &tree, menu, 20, 32, 70, 30, "it hangs under its target, sized by it and its own content")
    is_at(t, &tree, item, 20, 32, 70, 30, "with its children in it")
    is_at(t, &tree, after, 20, 30, 60, 20, "and takes no room among its parent's children")
    is_at(t, &tree, up, 20, 18, 50, 30, "with no room under its target, it goes over it")
    is_at(t, &tree, big, 10, 0, 190, 130, "one that fits neither side is moved in, and too tall, starts at the edge")
    is_at(t, &tree, centred, 80, 45, 40, 10, "with no target it's its parent's")
    return .Ok
}

floats_fit_the_root #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tree : layout.Tree
    defer layout.free_tree(&tree)
    words := Words.{count = 6}
    root :: layout.add(
        &tree,
        layout.NO_NODE,
        layout.Node.{width = layout.fixed(35), height = layout.fixed(200), float = layout.Float.{}}
    )
    small :: layout.add(&tree, root, layout.Node.{width = layout.fixed(4), height = layout.fixed(4)})
    tip :: layout.add(&tree, small, layout.Node.{float = layout.Float.{to = 99}})
    text :: layout.add(&tree, tip, layout.Node.{measured = true})
    lay(&tree, &words)
    is_at(t, &tree, root, 0, 0, 35, 200, "the root doesn't float")
    testing.expect_eq(t, layout.node(&tree, tip).w, 35, "content's wrapped to the root, not to its small target")
    testing.expect_eq(t, layout.node(&tree, tip).y, 4, "a target there isn't is its parent")
    testing.expect_eq(t, layout.node(&tree, text).h, 2 * LINE, "at the width it was given")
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
