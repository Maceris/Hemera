package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImTriangulator, ImDrawList concave polygon fill
 * : its functions.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_TRIANGULATOR_PORTED :: true

// [SECTION] ImTriangulator, ImDrawList concave polygon fill

/*
 * Triangulate concave polygons. Based on "Triangulation by Ear Clipping" paper, O(N^2) complexity.
 * Reference: https://www.geometrictools.com/Documentation/TriangulationByEarClipping.pdf
 * Provided as a convenience for user but not used by main library.
 */

ImTriangulatorNodeType :: enum #backed_by(u32) {
    Convex,
    Ear,
    Reflex,
}

ImTriangulatorNode :: struct {
    type_ : ImTriangulatorNodeType,
    index : i32,
    pos   : ImVec2,
    next  : ptr[mut ImTriangulatorNode]?,
    prev  : ptr[mut ImTriangulatorNode]?,
}

/** Unlink: take a node out of its ring, its neighbours joined. */
triangulator_node_unlink :: fn(triangulator_node : ptr[mut ImTriangulatorNode]) {
    node_next(triangulator_node).prev = triangulator_node.prev
    node_prev(triangulator_node).next = triangulator_node.next
}

/**
 * ImTriangulatorNodeSpan: some of the triangulator's nodes, in scratch it doesn't own.
 *
 * Upstream's Data points into the scratch buffer, with room for every node; the port's is a view of the shared data's
 * array of node pointers, so writing to it is bounds checked.
 */
ImTriangulatorNodeSpan :: struct {
    data : mut Optional[ptr[mut ImTriangulatorNode]][],
    size : i32,
}

/** push_back: add a node; the span has room for every node. */
triangulator_node_span_push_back :: fn(
    triangulator_node_span : ptr[mut ImTriangulatorNodeSpan],
    node #escaping : ptr[mut ImTriangulatorNode]
) {
    at :: cast[usize](triangulator_node_span.size)
    // Bounds: the span has a slot for each node, which the checks can't follow
    if at >= triangulator_node_span.data.count {
        assert(false, "room in the span")
        return void
    }
    triangulator_node_span.data[at] = node
    triangulator_node_span.size += 1
}

/** find_erase_unsorted: take out the node of an index, the last moved into its place; nothing when it isn't there. */
triangulator_node_span_find_erase_unsorted :: fn(triangulator_node_span : ptr[mut ImTriangulatorNodeSpan], idx : i32) {
    i := triangulator_node_span.size - 1
    loop {
        if span_node(triangulator_node_span, i).index == idx {
            last :: span_node(triangulator_node_span, triangulator_node_span.size - 1)
            at :: cast[usize](i)
            // Bounds: span_node() checked it
            if at < triangulator_node_span.data.count {
                triangulator_node_span.data[at] = last
            }
            triangulator_node_span.size -= 1
            return void
        }
        i -= 1
    }
    while i >= 0
}

ImTriangulator :: struct {
    // Internal members
    triangles_left : i32,
    nodes          : ptr[mut ImTriangulatorNode]?,
    ears           : ImTriangulatorNodeSpan,
    reflexes       : ImTriangulatorNodeSpan,
}

/** EstimateTriangleCount: how many triangles a polygon of points_count corners makes. */
triangulator_estimate_triangle_count :: fn(points_count : i32) -> i32 {
    return if points_count < 3 { 0 } else { points_count - 2 }
}

/** EstimateScratchBufferSize: the bytes of scratch upstream's triangulator takes for points_count corners. */
triangulator_estimate_scratch_buffer_size :: fn(points_count : i32) -> i32 {
    return cast[i32](size_of(ImTriangulatorNode)) * points_count
        + cast[i32](size_of(ptr[mut ImTriangulatorNode])) * points_count * 2
}

/*
 * Distribute storage for nodes, ears and reflexes.
 * FIXME-OPT: if everything is convex, we could report it to caller and let it switch to an convex renderer
 * (this would require first building reflexes to bail to convex if empty, without even building nodes)
 */
/**
 * Init: start triangulating a simple polygon.
 *
 * Upstream carves one scratch buffer into the nodes and the two spans; the port takes the nodes and the spans' slots
 * as arrays of their own types, which the shared data keeps.
 *
 * @param points The polygon's corners, at least 3, clockwise or not; copied into the nodes.
 * @param nodes Scratch for points.count nodes, which have to stay where they are until triangulating is done.
 * @param node_ptrs Scratch for points.count * 2 node pointers: the ears, then the reflexes.
 */
triangulator_init :: fn(
    triangulator : ptr[mut ImTriangulator],
    points : ImVec2[],
    nodes #escaping : mut ImTriangulatorNode[],
    node_ptrs #escaping : mut Optional[ptr[mut ImTriangulatorNode]][]
) {
    points_count :: points.count
    ptrs_count :: points_count * 2
    // Bounds: the scratch has room for every point (and points_count * 2 didn't wrap); upstream asserts only the 3
    if points_count < 3 || points_count > ptrs_count || nodes.count < points_count || node_ptrs.count < ptrs_count {
        assert(false, "scratch for every point, and at least 3")
        return void
    }
    triangulator.triangles_left = triangulator_estimate_triangle_count(cast[i32](points_count))
    triangulator.nodes = &nodes[0] // points_count x Node
    triangulator.ears.data = node_ptrs[0..<points_count] // points_count x Node*
    triangulator.reflexes.data = node_ptrs[points_count..<ptrs_count] // points_count x Node*
    triangulator_build_nodes(triangulator, points, nodes)
    triangulator_build_reflexes(triangulator)
    triangulator_build_ears(triangulator)
}

/** BuildNodes: a ring of nodes, one for each point, in order. */
triangulator_build_nodes :: fn(
    triangulator : ptr[mut ImTriangulator],
    points : ImVec2[],
    nodes #escaping : mut ImTriangulatorNode[]
) {
    points_count :: points.count
    // Bounds: Init checked there's a node for each point
    assert(nodes.count >= points_count && points_count > 0, "a node for each point")
    for i in 0..<points_count {
        nodes[i].type_ = .Convex
        nodes[i].index = cast[i32](i)
        nodes[i].pos = points[i]
        nodes[i].next = if i + 1 < points_count { &nodes[i + 1] } else { null }
        nodes[i].prev = if i > 0 { &nodes[i - 1] } else { null }
    }
    nodes[0].prev = &nodes[points_count - 1]
    nodes[points_count - 1].next = &nodes[0]
}

/** BuildReflexes: mark the nodes whose corners turn the wrong way, and list them. */
triangulator_build_reflexes :: fn(triangulator : ptr[mut ImTriangulator]) {
    n1 := first_node(triangulator)
    i := triangulator.triangles_left
    loop {
        if !im_triangle_is_clockwise(node_prev(n1).pos, n1.pos, node_next(n1).pos) {
            n1.type_ = .Reflex
            triangulator_node_span_push_back(&triangulator.reflexes, n1)
        }
        i -= 1
        n1 = node_next(n1)
    }
    while i >= 0
}

/** BuildEars: mark the convex nodes that are ears, and list them. */
triangulator_build_ears :: fn(triangulator : ptr[mut ImTriangulator]) {
    n1 := first_node(triangulator)
    i := triangulator.triangles_left
    loop {
        if n1.type_ == .Convex
            && triangulator_is_ear(
                triangulator,
                node_prev(n1).index,
                n1.index,
                node_next(n1).index,
                node_prev(n1).pos,
                n1.pos,
                node_next(n1).pos
            ) {
            n1.type_ = .Ear
            triangulator_node_span_push_back(&triangulator.ears, n1)
        }
        i -= 1
        n1 = node_next(n1)
    }
    while i >= 0
}

/**
 * GetNextTriangle: return relative indexes for next triangle, and clip it off; there have to be triangles left.
 *
 * @param out_triangle Set to the triangle's three corners, as indexes of the points given to Init.
 */
triangulator_get_next_triangle :: fn(triangulator : ptr[mut ImTriangulator], out_triangle : ptr[mut u32[3]]) {
    if triangulator.ears.size == 0 {
        triangulator_flip_node_list(triangulator)

        node := first_node(triangulator)
        i := triangulator.triangles_left
        loop {
            node.type_ = .Convex
            i -= 1
            node = node_next(node)
        }
        while i >= 0
        triangulator.reflexes.size = 0
        triangulator_build_reflexes(triangulator)
        triangulator_build_ears(triangulator)

        // If we still don't have ears, it means geometry is degenerated.
        if triangulator.ears.size == 0 {
            // Return first triangle available, mimicking the behavior of convex fill.
            assert(triangulator.triangles_left > 0, "Geometry is degenerated")
            // Bounds: Init() gave the span a slot for each node
            if triangulator.ears.data.count > 0 {
                triangulator.ears.data[0] = triangulator.nodes
            }
            triangulator.ears.size = 1
        }
    }

    triangulator.ears.size -= 1
    ear :: span_node(&triangulator.ears, triangulator.ears.size)
    out_triangle[0] = cast[u32](node_prev(ear).index)
    out_triangle[1] = cast[u32](ear.index)
    out_triangle[2] = cast[u32](node_next(ear).index)

    triangulator_node_unlink(ear)
    if ear == first_node(triangulator) {
        triangulator.nodes = ear.next
    }

    triangulator_reclassify_node(triangulator, node_prev(ear))
    triangulator_reclassify_node(triangulator, node_next(ear))
    triangulator.triangles_left -= 1
}

/** FlipNodeList: turn the ring the other way round. */
triangulator_flip_node_list :: fn(triangulator : ptr[mut ImTriangulator]) {
    nodes :: first_node(triangulator)
    prev := nodes
    temp := nodes
    current := node_next(nodes)
    prev.next = prev
    prev.prev = prev
    loop {
        temp = node_next(current)

        current.next = prev
        prev.prev = current
        nodes.next = current
        current.prev = nodes

        prev = current
        current = temp
    }
    while current != nodes
    triangulator.nodes = prev
}

// A triangle is an ear is no other vertex is inside it. We can test reflexes vertices only (see reference algorithm)
/** IsEar: whether no reflex node but the triangle's own corners is inside the triangle v0, v1, v2. */
triangulator_is_ear :: fn(
    triangulator : ptr[ImTriangulator],
    i0 : i32,
    i1 : i32,
    i2 : i32,
    v0 : ImVec2,
    v1 : ImVec2,
    v2 : ImVec2
) -> bool {
    for p in 0..<triangulator.reflexes.size {
        reflex :: span_node(&triangulator.reflexes, p)
        if reflex.index != i0 && reflex.index != i1 && reflex.index != i2 {
            if im_triangle_contains_point(v0, v1, v2, reflex.pos) {
                return false
            }
        }
    }
    return true
}

/** ReclassifyNode: work out whether a node is convex, an ear or reflex again, moving it between the lists. */
triangulator_reclassify_node :: fn(triangulator : ptr[mut ImTriangulator], n1 #escaping : ptr[mut ImTriangulatorNode]) {
    // Classify node
    type_ : ImTriangulatorNodeType
    n0 :: node_prev(n1)
    n2 :: node_next(n1)
    if !im_triangle_is_clockwise(n0.pos, n1.pos, n2.pos) {
        type_ = .Reflex
    }
    else if triangulator_is_ear(triangulator, n0.index, n1.index, n2.index, n0.pos, n1.pos, n2.pos) {
        type_ = .Ear
    }
    else {
        type_ = .Convex
    }

    // Update lists when a type changes
    if type_ == n1.type_ {
        return void
    }
    if n1.type_ == .Reflex {
        triangulator_node_span_find_erase_unsorted(&triangulator.reflexes, n1.index)
    }
    else if n1.type_ == .Ear {
        triangulator_node_span_find_erase_unsorted(&triangulator.ears, n1.index)
    }
    if type_ == .Reflex {
        triangulator_node_span_push_back(&triangulator.reflexes, n1)
    }
    else if type_ == .Ear {
        triangulator_node_span_push_back(&triangulator.ears, n1)
    }
    n1.type_ = type_
}

/*
 * Use ear-clipping algorithm to triangulate a simple polygon (no self-interaction, no holes).
 * (Reminder: we don't perform any coarse clipping/culling in ImDrawList layer!
 * It is up to the caller to avoid making costly calls that will be outside the visible area.
 * As concave fill is noticeably more expensive than other primitives, be mindful of this...
 * Caller can build AABB of points, and avoid filling if 'rect_overlaps(draw_list.cmd_header.clip_rect, points_bb) ==
 * false')
 */
/**
 * AddConcavePolyFilled: a simple polygon of any shape, filled, with an anti-aliased fringe when the list's flags have
 * ImDrawFlags_AAFill.
 *
 * @param points Its corners; fewer than 3 draw nothing.
 */
draw_list_add_concave_poly_filled :: fn(draw_list : ptr[mut ImDrawList], points : ImVec2[], col : u32) {
    points_count :: points.count
    if points_count < 3 || (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    data :: draw_list_data(draw_list)
    uv :: data.tex_uv_white_pixel
    triangulator := ImTriangulator.{}
    triangle : u32[3]
    count :: cast[i32](points_count)
    if (draw_list.flags & ImDrawFlags_AAFill) != 0 {
        // Anti-aliased Fill
        AA_SIZE :: draw_list.fringe_scale
        col_trans :: col & ~IM_COL32_A_MASK
        idx_count :: (count - 2) * 3 + count * 6
        vtx_count :: (count * 2)
        draw_list_prim_reserve(draw_list, idx_count, vtx_count)

        // Add indexes for fill
        vtx_inner_idx :: draw_list.vtx_current_idx
        vtx_outer_idx :: draw_list.vtx_current_idx + 1

        // Upstream carves TempBuffer into the triangulator's scratch; the port's has arrays of its own
        triangulator_init_from_scratch(&triangulator, data, points)
        loop {
            triangulator_get_next_triangle(&triangulator, &triangle)
            write_idx(draw_list, vtx_inner_idx + (triangle[0] << 1))
            write_idx(draw_list, vtx_inner_idx + (triangle[1] << 1))
            write_idx(draw_list, vtx_inner_idx + (triangle[2] << 1))
        }
        while triangulator.triangles_left > 0

        // Compute normals
        grow_to(&data.temp_buffer, points_count)
        temp_normals :: data.temp_buffer[0..<points_count]
        i0 := points_count - 1
        for i1 in 0..<points_count {
            p0 :: points[i0]
            p1 :: points[i1]
            d :: im_normalize2f_over_zero(f32.[p1.x - p0.x, p1.y - p0.y])
            temp_normals[i0].x = d.y
            temp_normals[i0].y = -d.x
            i0 = i1
        }

        i0 = points_count - 1
        for i1 in 0..<points_count {
            // Average normals
            n0 :: temp_normals[i0]
            n1 :: temp_normals[i1]
            dm := im_fixnormal2f(f32.[(n0.x + n1.x) * 0.5, (n0.y + n1.y) * 0.5])
            dm.x *= AA_SIZE * 0.5
            dm.y *= AA_SIZE * 0.5

            // Add vertices
            write_vtx(draw_list, points[i1].x - dm.x, points[i1].y - dm.y, uv, col) // Inner
            write_vtx(draw_list, points[i1].x + dm.x, points[i1].y + dm.y, uv, col_trans) // Outer

            // Add indexes for fringes
            write_idx(draw_list, vtx_inner_idx + (cast[u32](i1) << 1))
            write_idx(draw_list, vtx_inner_idx + (cast[u32](i0) << 1))
            write_idx(draw_list, vtx_outer_idx + (cast[u32](i0) << 1))
            write_idx(draw_list, vtx_outer_idx + (cast[u32](i0) << 1))
            write_idx(draw_list, vtx_outer_idx + (cast[u32](i1) << 1))
            write_idx(draw_list, vtx_inner_idx + (cast[u32](i1) << 1))
            i0 = i1
        }
        draw_list.vtx_current_idx += cast[u32](cast[ImDrawIdx](vtx_count))
    }
    else {
        // Non Anti-aliased Fill
        idx_count :: (count - 2) * 3
        vtx_count :: count
        draw_list_prim_reserve(draw_list, idx_count, vtx_count)
        for i in 0..<points_count {
            write_vtx(draw_list, points[i].x, points[i].y, uv, col)
        }
        // Upstream carves TempBuffer into the triangulator's scratch; the port's has arrays of its own
        triangulator_init_from_scratch(&triangulator, data, points)
        loop {
            triangulator_get_next_triangle(&triangulator, &triangle)
            write_idx(draw_list, draw_list.vtx_current_idx + triangle[0])
            write_idx(draw_list, draw_list.vtx_current_idx + triangle[1])
            write_idx(draw_list, draw_list.vtx_current_idx + triangle[2])
        }
        while triangulator.triangles_left > 0
        draw_list.vtx_current_idx += cast[u32](cast[ImDrawIdx](vtx_count))
    }
}

/*
 * The port's own helpers for this section.
 */

/**
 * A node's next in the ring. Upstream follows Next unchecked; once Init has built the ring every node has one, which
 * the optional can't say, so it's asserted.
 */
node_next :: fn(node : ptr[ImTriangulatorNode]) -> ptr[mut ImTriangulatorNode] {
    return node.next or_else compute[ptr[mut ImTriangulatorNode]] {
            assert(false, "a triangulator node in a ring")
            intrinsics.trap()
        }
}

/** A node's previous in the ring, as node_next. */
node_prev :: fn(node : ptr[ImTriangulatorNode]) -> ptr[mut ImTriangulatorNode] {
    return node.prev or_else compute[ptr[mut ImTriangulatorNode]] {
            assert(false, "a triangulator node in a ring")
            intrinsics.trap()
        }
}

/** The triangulator's first node, which Init set. */
first_node :: fn(triangulator : ptr[ImTriangulator]) -> ptr[mut ImTriangulatorNode] {
    return triangulator.nodes or_else compute[ptr[mut ImTriangulatorNode]] {
            assert(false, "an initialized triangulator")
            intrinsics.trap()
        }
}

/** A span's node at an index, which is under its size. */
span_node :: fn(span : ptr[ImTriangulatorNodeSpan], i : i32) -> ptr[mut ImTriangulatorNode] {
    // Bounds: the index is under the span's size, which is within its slots; the checks can't follow that
    if i < 0 || cast[usize](i) >= span.data.count {
        assert(false, "a node in the span")
        intrinsics.trap()
    }
    return span.data[cast[usize](i)] or_else compute[ptr[mut ImTriangulatorNode]] {
            assert(false, "a node in the span")
            intrinsics.trap()
        }
}

/** Init() with the shared data's triangulator scratch, made big enough for the points first. */
triangulator_init_from_scratch :: fn(
    triangulator : ptr[mut ImTriangulator],
    data : ptr[mut ImDrawListSharedData],
    points : ImVec2[]
) {
    points_count :: points.count
    ptrs_count :: points_count * 2
    grow_to(&data.temp_triangulator_nodes, points_count)
    grow_to(&data.temp_triangulator_node_ptrs, ptrs_count)
    nodes : mut ImTriangulatorNode[] = data.temp_triangulator_nodes
    node_ptrs : mut Optional[ptr[mut ImTriangulatorNode]][] = data.temp_triangulator_node_ptrs
    // Bounds: grow_to made them that big, which the checks can't follow through the call
    if points_count > nodes.count || ptrs_count > node_ptrs.count {
        assert(false, "triangulator scratch for every point")
        return void
    }
    triangulator_init(triangulator, points, nodes[0..<points_count], node_ptrs[0..<ptrs_count])
}

/**
 * Write an index where draw_list_prim_reserve() left room, as upstream writes through _IdxWritePtr. Checked as
 * im_append_tri is.
 */
write_idx :: fn(draw_list : ptr[mut ImDrawList], idx : u32) {
    at :: draw_list.idx_write_ptr
    // Bounds: PrimReserve reserved it, which its caller knows but this function can't be told
    if at < draw_list.idx_buffer.count {
        draw_list.idx_buffer[at] = cast[ImDrawIdx](idx)
    }
    draw_list.idx_write_ptr = at + 1
}

/**
 * Write a vertex where draw_list_prim_reserve() left room without counting it in vtx_current_idx, as upstream writes
 * through _VtxWritePtr here and counts them all after. Checked as im_append_vtx is.
 */
write_vtx :: fn(draw_list : ptr[mut ImDrawList], px : f32, py : f32, uv : ImVec2, col : u32) {
    at :: draw_list.vtx_write_ptr
    // Bounds: PrimReserve reserved it, which its caller knows but this function can't be told
    if at < draw_list.vtx_buffer.count {
        draw_list.vtx_buffer[at] = ImDrawVert.{pos = f32.[px, py], uv = uv, col = col}
    }
    draw_list.vtx_write_ptr = at + 1
}
