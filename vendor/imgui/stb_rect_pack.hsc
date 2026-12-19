package imgui

/*
 * Ported from Dear ImGui's imstb_rectpack.h: stb_rect_pack.h 1.01 by Sean Barrett, as Dear ImGui modified it, under
 * the license at the end of this file (MIT, Copyright (c) 2017 Sean Barrett, or public domain).
 *
 * The atlas packs its rectangles with it, as upstream's does: std has no rectangle packer. Its nodes link to each
 * other by index rather than by pointer, so the context and the caller's nodes can live anywhere: an index below
 * num_nodes is one of the caller's nodes, num_nodes and num_nodes + 1 are the context's two extra ones, and
 * STBRP_NULL is none. Each function that follows the links is given the caller's nodes again, as stbrp_init_target
 * was. What Dear ImGui doesn't use (the STBRP_LARGE_RECTS switch, which 1.01 always has on) isn't ported.
 */

/*
 * [DEAR IMGUI]
 * This is a slightly modified version of stb_rect_pack.h 1.01.
 * Grep for [DEAR IMGUI] to find the changes.
 *
 * stb_rect_pack.h - v1.02 - public domain - rectangle packing
 * Sean Barrett 2014
 *
 * Useful for e.g. packing rectangular textures into an atlas.
 * Does not do rotation.
 *
 * Not necessarily the awesomest packing method, but better than
 * the totally naive one in stb_truetype (which is primarily what
 * this is meant to replace).
 *
 * Has only had a few tests run, may have issues.
 *
 * This library currently uses the Skyline Bottom-Left algorithm.
 *
 * Please note: better rectangle packers are welcome! Please
 * implement them to the same API, but with a different init
 * function.
 *
 * Credits
 *
 *  Library
 *    Sean Barrett
 *  Minor features
 *    Martins Mozeiko
 *    github:IntellectualKitty
 *
 *  Bugfixes / warning fixes
 *    Jeremy Jaussaud
 *    Fabian Giesen
 *    Joshua Simmons
 */

stbrp_coord :: alias i32

/** Mostly for internal use, but this is the maximum supported coordinate value. */
STBRP__MAXVAL : stbrp_coord : 0x7fffffff

/** No node: upstream's NULL stbrp_node*. */
STBRP_NULL : i32 : -1

/** A link that's the context's active_head, rather than a node's next: upstream's &context->active_head. */
STBRP_LINK_HEAD : i32 : -2

stbrp_rect :: struct {
    /** reserved for your use: */
    id : i32,
    /** input: */
    w : stbrp_coord,
    h : stbrp_coord,
    /** output: */
    x : stbrp_coord,
    y : stbrp_coord,
    /** non-zero if valid packing */
    was_packed : i32,
}

STBRP_HEURISTIC_Skyline_default : i32 : 0

STBRP_HEURISTIC_Skyline_BL_sortHeight : i32 : STBRP_HEURISTIC_Skyline_default

STBRP_HEURISTIC_Skyline_BF_sortHeight : i32 : 1

/*
 * the details of the following structures don't matter to you, but they must
 * be visible so you can handle the memory allocations for them
 */
stbrp_node :: struct {
    x : stbrp_coord,
    y : stbrp_coord,
    /** Upstream: stbrp_node*; the index of the next node, or STBRP_NULL. */
    next : i32,
}

stbrp_context :: struct {
    width     : i32,
    height    : i32,
    align     : i32,
    init_mode : i32,
    heuristic : i32,
    num_nodes : i32,
    /** Upstream: stbrp_node*; indexes, as stbrp_node.next is. */
    active_head : i32,
    free_head : i32,
    /** we allocate two extra nodes so optimal user-node-count is 'width' not 'width+2' */
    extra : stbrp_node[2],
}

STBRP__INIT_skyline : i32 : 1

/** A node by its index: one of the caller's nodes, or one of the context's extra two. */
stbrp__node_at :: fn(context : ptr[mut stbrp_context], nodes : mut stbrp_node[], n : i32) -> ptr[mut stbrp_node] {
    assert(n >= 0, "stbrp: a link to no node was followed")
    if n < context.num_nodes {
        at :: cast[usize](n)
        // Bounds: num_nodes is the count stbrp_init_target was given, which the checks don't know is nodes.count
        assert(at < nodes.count, "stbrp: the nodes given aren't the ones stbrp_init_target was")
        return &nodes[at]
    }
    extra :: cast[usize](n - context.num_nodes)
    assert(extra < 2, "stbrp: a link past the context's extra nodes")
    return &context.extra[extra]
}

/** What a link (upstream's stbrp_node**) points to: the active head, or a node's next. */
stbrp__get_link :: fn(context : ptr[mut stbrp_context], nodes : mut stbrp_node[], link : i32) -> i32 {
    if link == STBRP_LINK_HEAD {
        return context.active_head
    }
    return stbrp__node_at(context, nodes, link).next
}

/** Set what a link (upstream's *prev_link = node) points to. */
stbrp__set_link :: fn(context : ptr[mut stbrp_context], nodes : mut stbrp_node[], link : i32, value : i32) {
    if link == STBRP_LINK_HEAD {
        context.active_head = value
        return void
    }
    stbrp__node_at(context, nodes, link).next = value
}

stbrp_setup_heuristic :: fn(context : ptr[mut stbrp_context], heuristic : i32) {
    assert(context.init_mode == STBRP__INIT_skyline, "stbrp: the context isn't initialized")
    assert(
        heuristic == STBRP_HEURISTIC_Skyline_BL_sortHeight || heuristic == STBRP_HEURISTIC_Skyline_BF_sortHeight,
        "stbrp: unknown heuristic"
    )
    context.heuristic = heuristic
}

stbrp_setup_allow_out_of_mem :: fn(context : ptr[mut stbrp_context], allow_out_of_mem : bool) {
    if allow_out_of_mem {
        /*
         * if it's ok to run out of memory, then don't bother aligning them;
         * this gives better packing, but may fail due to OOM (even though
         * the rectangles easily fit). @TODO a smarter approach would be to only
         * quantize once we've hit OOM, then we could get rid of this parameter.
         */
        context.align = 1
    }
    else {
        /*
         * if it's not ok to run out of memory, then quantize the widths
         * so that num_nodes is always enough nodes.
         *
         * I.e. num_nodes * align >= width
         *                  align >= width / num_nodes
         *                  align = ceil(width/num_nodes)
         */
        context.align = (context.width + context.num_nodes - 1) / context.num_nodes
    }
}

/**
 * Initialize a rectangle packer to pack a rectangle that is 'width' by 'height' in dimensions, using temporary storage
 * provided by the array 'nodes'. You must call this function every time you start packing into a new target.
 *
 * There is no "shutdown" function. The 'nodes' memory must stay valid for the following stbrp_pack_rects() call (or
 * calls), but can be freed after the call (or calls) finish.
 *
 * Note: to guarantee best results, either:
 *       1. make sure 'num_nodes' >= 'width'
 *   or  2. call stbrp_allow_out_of_mem() defined below with 'allow_out_of_mem = 1'
 *
 * If you don't do either of the above things, widths will be quantized to multiples of small integers to guarantee the
 * algorithm doesn't run out of temporary storage.
 *
 * @param nodes At least one; every later call is given the same ones.
 */
stbrp_init_target :: fn(context : ptr[mut stbrp_context], width : i32, height : i32, nodes : mut stbrp_node[]) {
    assert(nodes.count > 0, "stbrp: at least one node is needed")
    num_nodes :: cast[i32](nodes.count)
    for &node, i in nodes {
        node.next = if i + 1 < nodes.count { cast[i32](i + 1) } else { STBRP_NULL }
    }
    context.init_mode = STBRP__INIT_skyline
    context.heuristic = STBRP_HEURISTIC_Skyline_default
    context.free_head = 0
    context.active_head = num_nodes
    context.width = width
    context.height = height
    context.num_nodes = num_nodes
    stbrp_setup_allow_out_of_mem(context, false)

    // node 0 is the full width, node 1 is the sentinel (lets us not store width explicitly)
    context.extra[0].x = 0
    context.extra[0].y = 0
    context.extra[0].next = num_nodes + 1
    context.extra[1].x = width
    context.extra[1].y = 1 << 30
    context.extra[1].next = STBRP_NULL
}

/** find minimum y position if it starts at x1 */
stbrp__skyline_find_min_y :: fn(
    c : ptr[mut stbrp_context],
    nodes : mut stbrp_node[],
    first : i32,
    x0 : i32,
    width : i32,
    pwaste : ptr[mut i32]
) -> i32 {
    node := first
    x1 :: x0 + width

    assert(stbrp__node_at(c, nodes, first).x <= x0, "stbrp: the first node is past x0")

    // we ended up handling this in the caller for efficiency
    assert(stbrp__node_at(c, nodes, stbrp__node_at(c, nodes, node).next).x > x0, "stbrp: the next node isn't past x0")

    assert(stbrp__node_at(c, nodes, node).x <= x0, "stbrp: the node is past x0")

    min_y := cast[i32](0)
    waste_area := cast[i32](0)
    visited_width := cast[i32](0)
    loop {
        at :: stbrp__node_at(c, nodes, node)
        next :: stbrp__node_at(c, nodes, at.next)
        if at.y > min_y {
            /*
             * raise min_y higher.
             * we've accounted for all waste up to min_y,
             * but we'll now add more waste for everything we've visited
             */
            waste_area += visited_width * (at.y - min_y)
            min_y = at.y
            // the first time through, visited_width might be reduced
            if at.x < x0 {
                visited_width += next.x - x0
            }
            else {
                visited_width += next.x - at.x
            }
        }
        else {
            // add waste area
            under_width := next.x - at.x
            if under_width + visited_width > width {
                under_width = width - visited_width
            }
            waste_area += under_width * (min_y - at.y)
            visited_width += under_width
        }
        node = at.next
    }
    while stbrp__node_at(c, nodes, node).x < x1

    pwaste^ = waste_area
    return min_y
}

stbrp__findresult :: struct {
    x : i32,
    y : i32,
    /** Upstream: stbrp_node**; a link as stbrp__get_link takes, or STBRP_NULL when nothing fits. */
    prev_link : i32,
}

stbrp__skyline_find_best_pos :: fn(
    c : ptr[mut stbrp_context],
    nodes : mut stbrp_node[],
    width_in : i32,
    height : i32
) -> stbrp__findresult {
    best_waste := cast[i32](1 << 30)
    best_x := cast[i32](0)
    best_y := cast[i32](1 << 30)
    best := STBRP_NULL

    // align to multiple of c->align
    width := width_in + c.align - 1
    width -= width % c.align
    assert(width % c.align == 0, "stbrp: the width isn't aligned")

    // if it can't possibly fit, bail immediately
    if width > c.width || height > c.height {
        return stbrp__findresult.{x = 0, y = 0, prev_link = STBRP_NULL}
    }

    node := c.active_head
    prev := STBRP_LINK_HEAD
    loop {
        at :: stbrp__node_at(c, nodes, node)
        if at.x + width > c.width {
            break
        }
        waste : i32 = 0
        y :: stbrp__skyline_find_min_y(c, nodes, node, at.x, width, &waste)
        if c.heuristic == STBRP_HEURISTIC_Skyline_BL_sortHeight {
            /*
             * actually just want to test BL
             * bottom left
             */
            if y < best_y {
                best_y = y
                best = prev
            }
        }
        else {
            // best-fit
            if y + height <= c.height {
                // can only use it if it first vertically
                if y < best_y || (y == best_y && waste < best_waste) {
                    best_y = y
                    best_waste = waste
                    best = prev
                }
            }
        }
        prev = node
        node = stbrp__node_at(c, nodes, node).next
    }

    best_x = if best == STBRP_NULL { cast[i32](0) } else { stbrp__node_at(c, nodes, stbrp__get_link(c, nodes, best)).x }

    /*
     * if doing best-fit (BF), we also have to try aligning right edge to each node position
     *
     * e.g, if fitting
     *
     *     ____________________
     *    |____________________|
     *
     *            into
     *
     *   |                         |
     *   |             ____________|
     *   |____________|
     *
     * then right-aligned reduces waste, but bottom-left BL is always chooses left-aligned
     *
     * This makes BF take about 2x the time
     */

    if c.heuristic == STBRP_HEURISTIC_Skyline_BF_sortHeight {
        tail := c.active_head
        node = c.active_head
        prev = STBRP_LINK_HEAD
        // find first node that's admissible
        loop {
            tail = stbrp__node_at(c, nodes, tail).next
        }
        while stbrp__node_at(c, nodes, tail).x < width
        loop {
            xpos :: stbrp__node_at(c, nodes, tail).x - width
            assert(xpos >= 0, "stbrp: a position left of the target")
            // find the left position that matches this
            loop {
                prev = node
                node = stbrp__node_at(c, nodes, node).next
            }
            while stbrp__node_at(c, nodes, stbrp__node_at(c, nodes, node).next).x <= xpos
            assert(
                stbrp__node_at(c, nodes, stbrp__node_at(c, nodes, node).next).x > xpos
                    && stbrp__node_at(c, nodes, node).x <= xpos,
                "stbrp: the node found doesn't hold the position"
            )
            waste : i32 = 0
            y :: stbrp__skyline_find_min_y(c, nodes, node, xpos, width, &waste)
            if y + height <= c.height {
                if y <= best_y {
                    if y < best_y || waste < best_waste || (waste == best_waste && xpos < best_x) {
                        best_x = xpos
                        // STBRP_ASSERT(y <= best_y); [DEAR IMGUI]
                        best_y = y
                        best_waste = waste
                        best = prev
                    }
                }
            }
            tail = stbrp__node_at(c, nodes, tail).next
        }
        while tail != STBRP_NULL
    }

    return stbrp__findresult.{x = best_x, y = best_y, prev_link = best}
}

stbrp__skyline_pack_rectangle :: fn(
    context : ptr[mut stbrp_context],
    nodes : mut stbrp_node[],
    width : i32,
    height : i32
) -> stbrp__findresult {
    // find best position according to heuristic
    res := stbrp__skyline_find_best_pos(context, nodes, width, height)

    /*
     * bail if:
     *    1. it failed
     *    2. the best node doesn't fit (we don't always check this)
     *    3. we're out of memory
     */
    if res.prev_link == STBRP_NULL || res.y + height > context.height || context.free_head == STBRP_NULL {
        res.prev_link = STBRP_NULL
        return res
    }

    // on success, create new node
    node :: context.free_head
    stbrp__node_at(context, nodes, node).x = res.x
    stbrp__node_at(context, nodes, node).y = res.y + height

    context.free_head = stbrp__node_at(context, nodes, node).next

    /*
     * insert the new node into the right starting point, and
     * let 'cur' point to the remaining nodes needing to be
     * stitched back in
     */

    cur := stbrp__get_link(context, nodes, res.prev_link)
    if stbrp__node_at(context, nodes, cur).x < res.x {
        // preserve the existing one, so start testing with the next one
        next :: stbrp__node_at(context, nodes, cur).next
        stbrp__node_at(context, nodes, cur).next = node
        cur = next
    }
    else {
        stbrp__set_link(context, nodes, res.prev_link, node)
    }

    // from here, traverse cur and free the nodes, until we get to one that shouldn't be freed
    loop {
        next :: stbrp__node_at(context, nodes, cur).next
        if next == STBRP_NULL || stbrp__node_at(context, nodes, next).x > res.x + width {
            break
        }
        // move the current node to the free list
        stbrp__node_at(context, nodes, cur).next = context.free_head
        context.free_head = cur
        cur = next
    }

    // stitch the list back in
    stbrp__node_at(context, nodes, node).next = cur

    if stbrp__node_at(context, nodes, cur).x < res.x + width {
        stbrp__node_at(context, nodes, cur).x = res.x + width
    }

    return res
}

/** Upstream's rect_height_compare, for qsort: taller first, then wider, then in their original order. */
rect_height_compare :: fn(p : ptr[stbrp_rect], q : ptr[stbrp_rect]) -> i32 {
    if p.h > q.h {
        return -1
    }
    if p.h < q.h {
        return 1
    }
    if p.w > q.w {
        return -1
    }
    if p.w < q.w {
        return 1
    }
    return if p.was_packed < q.was_packed {
        cast[i32](-1)
    }
    else if p.was_packed > q.was_packed {
        cast[i32](1)
    }
    else {
        cast[i32](0)
    }
}

/** Upstream's rect_original_order, for qsort: in the order they were given. */
rect_original_order :: fn(p : ptr[stbrp_rect], q : ptr[stbrp_rect]) -> i32 {
    return if p.was_packed < q.was_packed {
        cast[i32](-1)
    }
    else if p.was_packed > q.was_packed {
        cast[i32](1)
    }
    else {
        cast[i32](0)
    }
}

/*
 * Upstream sorts with STBRP_SORT, qsort. Both orders it sorts by are total (they end with the original index), so any
 * sort gives the same result; this is an insertion sort, as there's seldom more than one rectangle.
 */
stbrp__sort :: fn(rects : mut stbrp_rect[], compare : (fn(p : ptr[stbrp_rect], q : ptr[stbrp_rect]) -> i32)) {
    for i in cast[usize](1)..<rects.count {
        moving :: rects[i]
        j := i
        loop {
            if j == 0 {
                break
            }
            before :: rects[j - 1]
            if compare(&before, &moving) <= 0 {
                break
            }
            rects[j] = before
            j -= 1
        }
        rects[j] = moving
    }
}

/**
 * Assign packed locations to rectangles. The rectangles are of type 'stbrp_rect' defined below, stored in the array
 * 'rects', and there are 'num_rects' many of them.
 *
 * Rectangles which are successfully packed have the 'was_packed' flag set to a non-zero value and 'x' and 'y' store
 * the minimum location on each axis (i.e. bottom-left in cartesian coordinates, top-left if you imagine y increasing
 * downwards). Rectangles which do not fit have the 'was_packed' flag set to 0.
 *
 * You should not try to access the 'rects' array from another thread while this function is running, as the function
 * temporarily reorders the array while it executes.
 *
 * To pack into another rectangle, you need to call stbrp_init_target again. To continue packing into the same
 * rectangle, you can call this function again. Calling this multiple times with multiple rect arrays will probably
 * produce worse packing results than calling it a single time with the full rectangle array, but the option is
 * available.
 *
 * @param nodes The nodes stbrp_init_target was given.
 * @return Whether all of the rectangles were successfully packed.
 */
stbrp_pack_rects :: fn(context : ptr[mut stbrp_context], nodes : mut stbrp_node[], rects : mut stbrp_rect[]) -> bool {
    all_rects_packed := true

    // we use the 'was_packed' field internally to allow sorting/unsorting
    for &rect, i in rects {
        rect.was_packed = cast[i32](i)
    }

    // sort according to heuristic
    stbrp__sort(rects, rect_height_compare)

    for &rect in rects {
        if rect.w == 0 || rect.h == 0 {
            // empty rect needs no space
            rect.x = 0
            rect.y = 0
        }
        else {
            fr :: stbrp__skyline_pack_rectangle(context, nodes, rect.w, rect.h)
            if fr.prev_link != STBRP_NULL {
                rect.x = fr.x
                rect.y = fr.y
            }
            else {
                rect.x = STBRP__MAXVAL
                rect.y = STBRP__MAXVAL
            }
        }
    }

    // unsort
    stbrp__sort(rects, rect_original_order)

    // set was_packed flags and all_rects_packed status
    for &rect in rects {
        rect.was_packed = if rect.x == STBRP__MAXVAL && rect.y == STBRP__MAXVAL { cast[i32](0) } else { cast[i32](1) }
        if rect.was_packed == 0 {
            all_rects_packed = false
        }
    }

    // return the all_rects_packed status
    return all_rects_packed
}

/*
 * ------------------------------------------------------------------------------
 * This software is available under 2 licenses -- choose whichever you prefer.
 * ------------------------------------------------------------------------------
 * ALTERNATIVE A - MIT License
 * Copyright (c) 2017 Sean Barrett
 * Permission is hereby granted, free of charge, to any person obtaining a copy of
 * this software and associated documentation files (the "Software"), to deal in
 * the Software without restriction, including without limitation the rights to
 * use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 * of the Software, and to permit persons to whom the Software is furnished to do
 * so, subject to the following conditions:
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 * ------------------------------------------------------------------------------
 * ALTERNATIVE B - Public Domain (www.unlicense.org)
 * This is free and unencumbered software released into the public domain.
 * Anyone is free to copy, modify, publish, use, compile, sell, or distribute this
 * software, either in source code form or as a compiled binary, for any purpose,
 * commercial or non-commercial, and by any means.
 * In jurisdictions that recognize copyright laws, the author or authors of this
 * software dedicate any and all copyright interest in the software to the public
 * domain. We make this dedication for the benefit of the public at large and to
 * the detriment of our heirs and successors. We intend this dedication to be an
 * overt act of relinquishment in perpetuity of all present and future rights to
 * this software under copyright law.
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
 * ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
 * WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 * ------------------------------------------------------------------------------
 */
