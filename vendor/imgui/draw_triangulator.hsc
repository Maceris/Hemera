package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImTriangulator, ImDrawList concave polygon fill
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_TRIANGULATOR_PORTED :: false

// [SECTION] ImTriangulator, ImDrawList concave polygon fill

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

triangulator_node_unlink :: fn(triangulator_node : ptr[mut ImTriangulatorNode]) {
    not_ported("ImTriangulatorNode::Unlink isn't ported")
}

ImTriangulatorNodeSpan :: struct {
    data : ptr[mut ptr[mut ImTriangulatorNode]]?,
    size : i32,
}

triangulator_node_span_push_back :: fn(
    triangulator_node_span : ptr[mut ImTriangulatorNodeSpan],
    node : ptr[mut ImTriangulatorNode]
) {
    not_ported("ImTriangulatorNodeSpan::push_back isn't ported")
}

triangulator_node_span_find_erase_unsorted :: fn(triangulator_node_span : ptr[mut ImTriangulatorNodeSpan], idx : i32) {
    not_ported("ImTriangulatorNodeSpan::find_erase_unsorted isn't ported")
}

ImTriangulator :: struct {
    triangles_left : i32,
    nodes          : ptr[mut ImTriangulatorNode]?,
    ears           : ImTriangulatorNodeSpan,
    reflexes       : ImTriangulatorNodeSpan,
}

triangulator_estimate_triangle_count :: fn(points_count : i32) -> i32 {
    not_ported("ImTriangulator::EstimateTriangleCount isn't ported")
}

triangulator_estimate_scratch_buffer_size :: fn(points_count : i32) -> i32 {
    not_ported("ImTriangulator::EstimateScratchBufferSize isn't ported")
}

/*
 * Distribute storage for nodes, ears and reflexes.
 * FIXME-OPT: if everything is convex, we could report it to caller and let it switch to an convex renderer
 * (this would require first building reflexes to bail to convex if empty, without even building nodes)
 */
triangulator_init :: fn(
    triangulator : ptr[mut ImTriangulator],
    points : ptr[ImVec2],
    points_count : i32,
    scratch_buffer : rawptr
) {
    not_ported("ImTriangulator::Init isn't ported")
}

triangulator_build_nodes :: fn(triangulator : ptr[mut ImTriangulator], points : ptr[ImVec2], points_count : i32) {
    not_ported("ImTriangulator::BuildNodes isn't ported")
}

triangulator_build_reflexes :: fn(triangulator : ptr[mut ImTriangulator]) {
    not_ported("ImTriangulator::BuildReflexes isn't ported")
}

triangulator_build_ears :: fn(triangulator : ptr[mut ImTriangulator]) {
    not_ported("ImTriangulator::BuildEars isn't ported")
}

triangulator_get_next_triangle :: fn(triangulator : ptr[mut ImTriangulator], out_triangle : ptr[mut u32[3]]) {
    not_ported("ImTriangulator::GetNextTriangle isn't ported")
}

triangulator_flip_node_list :: fn(triangulator : ptr[mut ImTriangulator]) {
    not_ported("ImTriangulator::FlipNodeList isn't ported")
}

// A triangle is an ear is no other vertex is inside it. We can test reflexes vertices only (see reference algorithm)
triangulator_is_ear :: fn(
    triangulator : ptr[ImTriangulator],
    i0 : i32,
    i1 : i32,
    i2 : i32,
    v0 : ImVec2,
    v1 : ImVec2,
    v2 : ImVec2
) -> bool {
    not_ported("ImTriangulator::IsEar isn't ported")
}

triangulator_reclassify_node :: fn(triangulator : ptr[mut ImTriangulator], n1 : ptr[mut ImTriangulatorNode]) {
    not_ported("ImTriangulator::ReclassifyNode isn't ported")
}

/*
 * Use ear-clipping algorithm to triangulate a simple polygon (no self-interaction, no holes).
 * (Reminder: we don't perform any coarse clipping/culling in ImDrawList layer!
 * It is up to the caller to avoid making costly calls that will be outside the visible area.
 * As concave fill is noticeably more expensive than other primitives, be mindful of this...
 * Caller can build AABB of points, and avoid filling if 'draw_list->_CmdHeader.ClipRect.Overlays(points_bb) == false')
 */
draw_list_add_concave_poly_filled :: fn(
    draw_list : ptr[mut ImDrawList],
    points : ptr[ImVec2],
    points_count : i32,
    col : u32
) {
    not_ported("ImDrawList::AddConcavePolyFilled isn't ported")
}
