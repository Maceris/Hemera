package layout

import runtime from "base:runtime"

/** No node: an index past every node's. */
NO_NODE : u32 : 0xffff_ffff

/** How a box's size along an axis is found. */
SizeKind :: enum #backed_by(u8) {
    /** Its content's, within min and max. */
    Fit = 0,
    /** What's left of its parent's, shared with its siblings that grow by weight, within min and max. */
    Grow = 1,
    /** value pixels. */
    Fixed = 2,
    /** value hundredths of its parent's content. */
    Percent = 3,
}

/** A box's size along one axis. */
Axis :: struct {
    /** How it's found. */
    kind : SizeKind = .Fit,
    /** For Fixed, pixels; for Percent, hundredths of the parent's content; for Grow, its weight, more than 0. */
    value : f32,
    /** The least it may be, in pixels. */
    min : f32,
    /** The most it may be, in pixels; 0 for no most. */
    max : f32,
}

/** Its content's size, at least min and at most max (0 for no most). */
fit :: fn(min : f32 = 0, max : f32 = 0) -> Axis {
    return Axis.{kind = .Fit, min = min, max = max}
}

/** What's left of the parent's, shared by weight with other growing siblings, at least min and at most max. */
grow :: fn(weight : f32 = 1, min : f32 = 0, max : f32 = 0) -> Axis {
    return Axis.{kind = .Grow, value = weight, min = min, max = max}
}

/** Exactly some pixels. */
fixed :: fn(pixels : f32) -> Axis {
    return Axis.{kind = .Fixed, value = pixels, min = pixels, max = pixels}
}

/** A percent of the parent's content. */
percent :: fn(hundredths : f32) -> Axis {
    return Axis.{kind = .Percent, value = hundredths}
}

/** Which way a box's children go. */
Direction :: enum #backed_by(u8) {
    /** Top to bottom. */
    Column = 0,
    /** Left to right. */
    Row = 1,
}

/** Where children sit along an axis when there's room left. */
Align :: enum #backed_by(u8) {
    /** At the start: left or top. */
    Start = 0,
    /** In the middle. */
    Center = 1,
    /** At the end: right or bottom. */
    End = 2,
}

/** A box to lay out, or content that's measured: what it's given, then the place and size lay_out found. */
Node :: struct {
    /** Its first child, or NO_NODE. add sets the links; nothing else should. */
    first : u32 = NO_NODE,
    /** Its last child, or NO_NODE. */
    last : u32 = NO_NODE,
    /** Its next sibling, or NO_NODE. */
    next : u32 = NO_NODE,
    /** Its width. */
    width : Axis,
    /** Its height. */
    height : Axis,
    /** Which way its children go. */
    direction : Direction = .Column,
    /** Room inside its edges, left and right, in pixels. */
    padding_x : f32,
    /** Room inside its edges, top and bottom, in pixels. */
    padding_y : f32,
    /** Room kept at its right edge, inside its padding, as for a scroll bar, in pixels. */
    bar : f32,
    /** Room between its children, in pixels. */
    gap : f32,
    /** Where its children sit across, with room left. */
    align_x : Align = .Start,
    /** Where its children sit down, with room left. */
    align_y : Align = .Start,
    /** Whether its content is measured, by lay_out's Measurer, rather than being children: it's to have none. */
    measured : bool,
    /** Whether its children are as tall as they fit, however short it is, and moved up by scroll. */
    scrolls : bool,
    /** For a node that scrolls, how far, in pixels from the top; used as it is, never clamped. */
    scroll : f32,
    // ---- Laid out
    /** Its content's width as Fit finds it: the widest it wants. */
    fit_w : f32,
    /** The narrowest it can be: for wrapped text, its longest word. */
    min_w : f32,
    /** Its content's height as Fit finds it. */
    fit_h : f32,
    /** Its left edge, in pixels from the root's. */
    x : f32,
    /** Its top edge, in pixels from the root's. */
    y : f32,
    /** Its width. */
    w : f32,
    /** Its height. */
    h : f32,
    /** How tall its content is, its padding included: past h, for a node that scrolls, there's more than shows. */
    content_h : f32,
}

/** The nodes laid out together, the first the root, each before its children. The zero value is an empty one. */
Tree :: struct {
    /** The nodes, from the allocator of the context add first ran in. */
    nodes : Node[..],
    /** What a node past the tree's is read and written as, so a bad index changes nothing that matters. */
    spare : Node,
}

/** What content wants across, in pixels. */
Width :: struct {
    /** Its width unwrapped, with all the room it could want. */
    want : f32,
    /** The narrowest it can be made: for wrapped text, its longest word. At most want. */
    least : f32,
}

/** How a tree's measured nodes find their sizes: called while it's laid out, and never to change the tree. */
Measurer :: struct #scoped {
    /** Given to both functions. */
    data : rawptr,
    /** What a node's content wants across: data, and the node's index. */
    width : fn(data : rawptr, node : u32) -> Width,
    /** How tall a node's content is, in pixels: data, the node's index, and the width it was given. */
    height : fn(data : rawptr, node : u32, width : f32) -> f32,
}

/** Empty a tree, keeping its memory for the next. */
clear :: fn(tree : ptr[mut Tree]) {
    runtime.array_reset(&tree.nodes)
}

/** Give a tree's memory back; it's empty, and can be used again. */
free_tree :: fn(tree : ptr[mut Tree]) {
    runtime.array_free(&tree.nodes)
}

/**
 * Add a node, after its parent and its siblings before it.
 *
 * @param tree The tree.
 * @param parent Its parent's index; NO_NODE for the root, which is the first added.
 * @param made How it's laid out; its links are set here, whatever they were.
 * @return Its index, one past the last's.
 */
add :: fn(tree : ptr[mut Tree], parent : u32, made : Node) -> u32 {
    index :: cast[u32](tree.nodes.count)
    added := made
    added.first = NO_NODE
    added.last = NO_NODE
    added.next = NO_NODE
    runtime.array_add(&tree.nodes, added)
    if parent != NO_NODE {
        above :: node(tree, parent)
        if above.last == NO_NODE {
            above.first = index
        }
        else {
            node(tree, above.last).next = index
        }
        above.last = index
    }
    return index
}

/**
 * A node by index.
 *
 * @return It, valid until the next add; for an index past the tree's, a scratch node whose writes are lost.
 */
node :: fn(tree : ptr[mut Tree], index : u32) -> ptr[mut Node] {
    at :: cast[usize](index)
    if at < tree.nodes.count {
        return &tree.nodes[at]
    }
    tree.spare = Node.{}
    return &tree.spare
}

/**
 * Lay out a tree: every node's place and size, from its root's, whose place is 0, 0 and whose size is what it fits (so
 * a root of a window's size is Fixed).
 *
 * @param tree The nodes; an empty tree is left as it is.
 * @param measurer How its measured nodes find their sizes.
 */
lay_out :: fn(tree : ptr[mut Tree], measurer : Measurer) {
    count :: cast[u32](tree.nodes.count)
    // Widths: what each wants, bottom-up; then given, top-down
    for step in cast[u32](0)..<count {
        fit_width(tree, measurer, count - 1 - step)
    }
    for index in cast[u32](0)..<count {
        give_widths(tree, index)
    }
    // Heights, with content wrapped to its width
    for step in cast[u32](0)..<count {
        fit_height(tree, measurer, count - 1 - step)
    }
    for index in cast[u32](0)..<count {
        give_heights(tree, index)
    }
    root :: node(tree, 0)
    root.x = 0
    root.y = 0
    for index in cast[u32](0)..<count {
        place_children(tree, index)
    }
}

/** A size kept within an axis's least and most (0 for no most). */
clamp_axis :: fn(size : f32, axis : Axis) -> f32 {
    low :: max(size, axis.min)
    return if axis.max > 0 && low > axis.max { axis.max } else { low }
}

/** Find what a node wants across, and the least it can take: from its measured content, or its children's. */
fit_width :: fn(tree : ptr[mut Tree], measurer : Measurer, index : u32) {
    made :: node(tree, index)
    want := cast[f32](0)
    least := cast[f32](0)
    if made.measured {
        found :: measurer.width(measurer.data, index)
        want = found.want
        least = found.least
    }
    else {
        row :: made.direction == .Row
        children := cast[f32](0)
        child := made.first
        for step in cast[usize](0)..<tree.nodes.count {
            if child == NO_NODE {
                break
            }
            each :: node(tree, child)
            if row {
                want += each.fit_w
                least += each.min_w
            }
            else {
                want = max(each.fit_w, want)
                least = max(each.min_w, least)
            }
            children += 1
            child = each.next
        }
        if row && children > 1 {
            want += made.gap * (children - 1)
            least += made.gap * (children - 1)
        }
        want += 2 * made.padding_x + made.bar
        least += 2 * made.padding_x + made.bar
    }
    axis :: made.width
    match axis.kind {
        case .Fixed => {
            made.fit_w = axis.value
            made.min_w = axis.value
        }
        case .Percent => {
            made.fit_w = 0
            made.min_w = 0
        }
        case _ => {
            made.fit_w = clamp_axis(want, axis)
            made.min_w = clamp_axis(least, axis)
        }
    }
}

/** Give a node's children their widths, from its own. */
give_widths :: fn(tree : ptr[mut Tree], index : u32) {
    parent :: node(tree, index)
    if index == 0 {
        parent.w = parent.fit_w
    }
    inner :: max(parent.w - 2 * parent.padding_x - parent.bar, 0)
    if parent.direction == .Column {
        child := parent.first
        for step in cast[usize](0)..<tree.nodes.count {
            if child == NO_NODE {
                break
            }
            each :: node(tree, child)
            each.w = across(each, each.width, each.fit_w, each.min_w, inner)
            child = each.next
        }
        return void
    }
    share(tree, parent, inner, true)
}

/** A child's size across its parent: what its axis says, within what the parent has. */
across :: fn(each : ptr[Node], axis : Axis, fit : f32, least : f32, inner : f32) -> f32 {
    return match axis.kind {
        case .Fixed => axis.value
        case .Percent => clamp_axis(inner * axis.value / 100, axis)
        case .Grow => clamp_axis(inner, axis)
        case .Fit => if fit <= inner {
            fit
        }
        else {
            max(least, inner)
        }
    }
}

/**
 * Share a box's room along its direction among its children: fixed and percent sizes first, then each the size it
 * fits; what's left grown into by weight, in rounds, each round giving all of it or pinning a child at its most; or,
 * with too little, children shrunk towards their least, the widest first.
 *
 * @param tree The nodes.
 * @param parent The box.
 * @param inner Its room along its direction, its padding taken off.
 * @param widths Whether it's widths shared, across a row, or heights, down a column.
 */
share :: fn(tree : ptr[mut Tree], parent : ptr[Node], inner : f32, widths : bool) {
    children := cast[f32](0)
    used := cast[f32](0)
    weight := cast[f32](0)
    child := parent.first
    for step in cast[usize](0)..<tree.nodes.count {
        if child == NO_NODE {
            break
        }
        each :: node(tree, child)
        axis :: if widths { each.width } else { each.height }
        fit :: if widths { each.fit_w } else { each.fit_h }
        size :: match axis.kind {
            case .Fixed => axis.value
            case .Percent => clamp_axis(inner * axis.value / 100, axis)
            case _ => fit
        }
        set_size(each, widths, size)
        used += size
        if axis.kind == .Grow {
            weight += if axis.value > 0 { axis.value } else { cast[f32](1) }
        }
        children += 1
        child = each.next
    }
    room := inner - used - (if children > 1 { parent.gap * (children - 1) } else { cast[f32](0) })
    // Grown into, in rounds: a child at its most leaves the rest to the others
    for round in cast[usize](0)..<16 {
        if room <= 0.01 || weight <= 0 {
            break
        }
        given := cast[f32](0)
        pinned := cast[f32](0)
        child = parent.first
        for step in cast[usize](0)..<tree.nodes.count {
            if child == NO_NODE {
                break
            }
            each :: node(tree, child)
            axis :: if widths { each.width } else { each.height }
            if axis.kind == .Grow {
                part :: if axis.value > 0 { axis.value } else { cast[f32](1) }
                before :: size_of_node(each, widths)
                wanted :: before + room * part / weight
                after :: if axis.max > 0 && wanted > axis.max { axis.max } else { wanted }
                if axis.max > 0 && wanted >= axis.max && before < axis.max {
                    pinned += part
                }
                if before < after {
                    set_size(each, widths, after)
                    given += after - before
                }
            }
            child = each.next
        }
        room -= given
        weight -= pinned
        if given <= 0.01 {
            break
        }
    }
    // Shrunk, widest first, towards each child's least
    for round in cast[usize](0)..<64 {
        if room >= -0.01 {
            break
        }
        widest := NO_NODE
        widest_size := cast[f32](0)
        child = parent.first
        for step in cast[usize](0)..<tree.nodes.count {
            if child == NO_NODE {
                break
            }
            each :: node(tree, child)
            axis :: if widths { each.width } else { each.height }
            least :: if widths { each.min_w } else { cast[f32](0) }
            size :: size_of_node(each, widths)
            if axis.kind != .Fixed && size > least + 0.01 && size > widest_size {
                widest = child
                widest_size = size
            }
            child = each.next
        }
        if widest == NO_NODE {
            break
        }
        each :: node(tree, widest)
        least :: if widths { each.min_w } else { cast[f32](0) }
        cut :: if widest_size - least < -room { widest_size - least } else { -room }
        set_size(each, widths, widest_size - cut)
        room += cut
    }
}

/** A node's width or height. */
size_of_node :: fn(each : ptr[Node], widths : bool) -> f32 {
    return if widths { each.w } else { each.h }
}

/** Set a node's width or height. */
set_size :: fn(each : ptr[mut Node], widths : bool, size : f32) {
    if widths {
        each.w = size
    }
    else {
        each.h = size
    }
}

/** Find what a node wants down: its content's height at its width, or its children's heights. */
fit_height :: fn(tree : ptr[mut Tree], measurer : Measurer, index : u32) {
    made :: node(tree, index)
    want := cast[f32](0)
    if made.measured {
        want = measurer.height(measurer.data, index, made.w)
    }
    else {
        column :: made.direction == .Column
        children := cast[f32](0)
        child := made.first
        for step in cast[usize](0)..<tree.nodes.count {
            if child == NO_NODE {
                break
            }
            each :: node(tree, child)
            if column {
                want += each.fit_h
            }
            else {
                want = max(each.fit_h, want)
            }
            children += 1
            child = each.next
        }
        if column && children > 1 {
            want += made.gap * (children - 1)
        }
        want += 2 * made.padding_y
    }
    made.content_h = want
    axis :: made.height
    made.fit_h = if axis.kind == .Fixed {
        axis.value
    }
    else if axis.kind == .Percent {
        cast[f32](0)
    }
    else {
        clamp_axis(want, axis)
    }
    // A scroll area fits no more than it's given; its content scrolls
    if made.scrolls && axis.kind != .Fixed {
        made.fit_h = clamp_axis(0, axis)
    }
}

/** Give a node's children their heights, from its own. */
give_heights :: fn(tree : ptr[mut Tree], index : u32) {
    parent :: node(tree, index)
    if index == 0 {
        parent.h = parent.fit_h
    }
    inner :: max(parent.h - 2 * parent.padding_y, 0)
    if parent.direction == .Row {
        child := parent.first
        for step in cast[usize](0)..<tree.nodes.count {
            if child == NO_NODE {
                break
            }
            each :: node(tree, child)
            each.h = across(each, each.height, each.fit_h, each.fit_h, inner)
            child = each.next
        }
        return void
    }
    // A scroll area's children aren't squeezed into it: they're as tall as they fit
    if parent.scrolls {
        child := parent.first
        for step in cast[usize](0)..<tree.nodes.count {
            if child == NO_NODE {
                break
            }
            each :: node(tree, child)
            each.h = if each.height.kind == .Fixed { each.height.value } else { each.fit_h }
            child = each.next
        }
        return void
    }
    share(tree, parent, inner, false)
}

/** Place a node's children inside it: along its direction with gaps, aligned, scrolled by its scroll. */
place_children :: fn(tree : ptr[mut Tree], index : u32) {
    parent :: node(tree, index)
    row :: parent.direction == .Row
    inner_w :: max(parent.w - 2 * parent.padding_x - parent.bar, 0)
    inner_h :: max(parent.h - 2 * parent.padding_y, 0)
    used := cast[f32](0)
    children := cast[f32](0)
    child := parent.first
    for step in cast[usize](0)..<tree.nodes.count {
        if child == NO_NODE {
            break
        }
        each :: node(tree, child)
        used += if row { each.w } else { each.h }
        children += 1
        child = each.next
    }
    if children > 1 {
        used += parent.gap * (children - 1)
    }
    if parent.scrolls {
        parent.content_h = used + 2 * parent.padding_y
    }
    room :: (if row { inner_w } else { inner_h }) - used
    main_align :: if row { parent.align_x } else { parent.align_y }
    offset := match main_align {
        case .Start => cast[f32](0)
        case .Center => max(room, 0) / 2
        case .End => max(room, 0)
    }
    scroll :: if parent.scrolls { parent.scroll } else { cast[f32](0) }
    child = parent.first
    for step in cast[usize](0)..<tree.nodes.count {
        if child == NO_NODE {
            break
        }
        each :: node(tree, child)
        if row {
            each.x = parent.x + parent.padding_x + offset
            each.y = parent.y + parent.padding_y + aligned(parent.align_y, inner_h - each.h)
            offset += each.w + parent.gap
        }
        else {
            each.x = parent.x + parent.padding_x + aligned(parent.align_x, inner_w - each.w)
            each.y = parent.y + parent.padding_y + offset - scroll
            offset += each.h + parent.gap
        }
        child = each.next
    }
}

/** How far into room something's put by an alignment. */
aligned :: fn(align : Align, room : f32) -> f32 {
    return match align {
        case .Start => cast[f32](0)
        case .Center => max(room, 0) / 2
        case .End => max(room, 0)
    }
}
