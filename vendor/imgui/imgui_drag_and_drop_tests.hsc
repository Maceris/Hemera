package imgui

import testing from "std:testing"

/*
 * Tests of the DRAG AND DROP section, upstream's behavior as the expectation. Each runs frames of test_fixtures.hsc's
 * UiFixture: a window with a button to drag from and buttons to drop on.
 */

/** What dnd_frame does in a frame, and what it saw. */
DndFrame :: struct {
    /** The value the source offers, an i32 payload of type "INT" */
    value : i32,
    /** Offer a payload of 40 bytes, past the context's local buffer, rather than value */
    big : bool,
    /** The flags the targets accept with */
    accept_flags : ImGuiDragDropFlags,
    /** Whether begin_drag_drop_source returned true */
    source_began : bool,
    /** What set_drag_drop_payload returned: whether a target accepted the payload this frame or the last */
    source_accepted : bool,
    /** Whether the target's begin_drag_drop_target returned true */
    target_began : bool,
    /** The value delivered to the "INT" target, set on the frame it's delivered */
    delivered : i32,
    /** Whether the "INT" target was delivered a payload this frame */
    was_delivered : bool,
    /** Whether the "INT" target saw a payload before its delivery (with AcceptBeforeDelivery) and one previewing */
    peeked : bool,
    previewing : bool,
    /** Whether the "TEXT" target was given a payload */
    other_accepted : bool,
    /** The last byte of the big payload, as delivered */
    big_last : u8,
    /** The buttons' rectangles */
    source_rect : ImRect,
    target_rect : ImRect,
    other_rect : ImRect,
}

/** A frame with the mouse where asked: a window "W" at (20, 20), 300 by 200, with buttons Source, Target, Other. */
dnd_frame :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut DndFrame], mouse : ImVec2, down : bool) {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200], ImGuiCond.FirstUseEver)
    _ = begin(g, "W")

    _ = button(g, "Source", f32.[80, 30])
    frame.source_rect = g.last_item_data.rect
    frame.source_began = begin_drag_drop_source(g)
    if frame.source_began {
        if frame.big {
            bytes : u8[40]
            for i in 0..<bytes.count {
                bytes[i] = cast[u8](i + 1)
            }
            frame.source_accepted = set_drag_drop_payload(g, "BIG", &bytes, size_of(u8[40]))
        }
        else {
            value := frame.value
            frame.source_accepted = set_drag_drop_payload(g, "INT", &value, size_of(i32))
        }
        text_unformatted(g, "Dragging")
        end_drag_drop_source(g)
    }

    _ = button(g, "Target", f32.[80, 30])
    frame.target_rect = g.last_item_data.rect
    frame.target_began = begin_drag_drop_target(g)
    frame.was_delivered = false
    if frame.target_began {
        match accept_drag_drop_payload(g, if frame.big { "BIG" } else { "INT" }, frame.accept_flags) {
            case Some(payload) => {
                if payload.preview {
                    frame.previewing = true
                }
                if !payload.delivery {
                    frame.peeked = true
                }
                else if frame.big {
                    frame.was_delivered = true
                    frame.big_last = dnd_byte_at(payload.data, 39)
                }
                else {
                    frame.was_delivered = true
                    frame.delivered = cast[ptr[i32]](payload.data)^
                }
            }
            case None => {}
        }
        end_drag_drop_target(g)
    }

    _ = button(g, "Other", f32.[80, 30])
    frame.other_rect = g.last_item_data.rect
    if begin_drag_drop_target(g) {
        if accept_drag_drop_payload(g, "TEXT") != null {
            frame.other_accepted = true
        }
        end_drag_drop_target(g)
    }

    end(g)
    render(g)
}

/** A payload's byte at an offset. */
dnd_byte_at :: fn(data : rawptr, at : usize) -> u8 {
    return cast[ptr[u8]](cast[rawptr](cast[usize](data) + at))^
}

/** The middle of a rectangle, floored to a pixel. */
dnd_center :: fn(r : ImRect) -> ImVec2 {
    return f32.[im_trunc((r.min.x + r.max.x) * 0.5), im_trunc((r.min.y + r.max.y) * 0.5)]
}

/** Presses on Source, drags past the threshold, and moves over Target, still held: three frames after a first. */
dnd_drag_to :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut DndFrame], over : ImVec2) {
    dnd_frame(g, frame, NOWHERE, false)
    source :: dnd_center(frame.source_rect)
    dnd_frame(g, frame, source, false)
    dnd_frame(g, frame, source, true)
    dnd_frame(g, frame, source + f32.[0, 12], true)
    dnd_frame(g, frame, over, true)
}

drags_a_payload_from_a_button_and_drops_it_on_another #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := DndFrame.{value = 42}
    dnd_frame(g, &frame, NOWHERE, false)
    testing.expect(t, !is_drag_drop_active(g) && get_drag_drop_payload(g) == null, "nothing dragged at first")

    source :: dnd_center(frame.source_rect)
    dnd_frame(g, &frame, source, false)
    dnd_frame(g, &frame, source, true)
    testing.expect(t, g.active_id == frame_source_id(g), "the press makes the source active")
    testing.expect(t, !frame.source_began, "but no drag before the mouse moves past the threshold")

    dnd_frame(g, &frame, source + f32.[0, 12], true)
    testing.expect(t, frame.source_began && is_drag_drop_active(g), "dragging starts the drag and drop")
    payload :: get_drag_drop_payload(g) or_else compute[ptr[ImGuiPayload]] {
            return testing.require(t, false, "with the payload set")
        }
    testing.expect(t, payload_is_data_type(payload, "INT") && !payload_is_data_type(payload, "IN"), "of its type")
    testing.expect_eq(t, payload.data_size, 4, "its size")
    testing.expect_eq(t, payload.source_id, g.active_id, "from the active source")
    testing.expect(t, !frame.source_accepted, "not accepted yet")

    target :: dnd_center(frame.target_rect)
    dnd_frame(g, &frame, target, true)
    testing.expect(t, frame.target_began, "the target begins under the mouse")
    testing.expect(t, !frame.was_delivered && !frame.peeked, "and accepts, but delivers nothing while held")
    testing.expect(t, !frame.source_accepted, "the source, submitted first, hears of it only the next frame")
    testing.expect(t, g.drag_drop_accept_id_curr == g.drag_drop_target_id, "the target is the one accepting")

    dnd_frame(g, &frame, target, true)
    testing.expect(t, frame.source_accepted, "the source is told it's accepted")
    testing.expect(t, is_drag_drop_payload_being_accepted(g), "accepted the frame before")
    testing.expect(t, payload.preview, "so it previews")

    frame.value = 7
    dnd_frame(g, &frame, target, false)
    testing.expect(t, frame.was_delivered, "releasing over the target delivers")
    testing.expect_eq(t, frame.delivered, 42, "the payload as it was set")
    testing.expect(t, !is_drag_drop_active(g) && get_drag_drop_payload(g) == null, "and ends the drag and drop")
    testing.expect(t, !frame.other_accepted, "the other target, of another type, was never given it")
    return .Ok
}

/** The source button's ID, as begin_drag_drop_source sees it. */
frame_source_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    window :: find_window_by_name(g, "W") or_return 0
    return window_get_id(g, window, "Source")
}

accept_before_delivery_peeks_at_the_payload #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := DndFrame.{value = 5, accept_flags = ImGuiDragDropFlags_AcceptBeforeDelivery}
    dnd_drag_to(g, &frame, f32.[0, 0])
    target :: dnd_center(frame.target_rect)
    dnd_frame(g, &frame, target, true)
    testing.expect(t, frame.peeked && !frame.was_delivered, "the payload is given before it's delivered")
    testing.expect(t, !frame.previewing, "not previewing on the first frame it's accepted")
    dnd_frame(g, &frame, target, true)
    testing.expect(t, frame.previewing, "previewing from the next")
    dnd_frame(g, &frame, target, false)
    testing.expect(t, frame.was_delivered && frame.delivered == 5, "then delivered on release")
    return .Ok
}

releasing_away_from_a_target_drops_nothing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := DndFrame.{value = 3}
    dnd_drag_to(g, &frame, NOWHERE)
    testing.expect(t, is_drag_drop_active(g), "dragging")
    dnd_frame(g, &frame, NOWHERE, false)
    dnd_frame(g, &frame, NOWHERE, false)
    testing.expect(t, !frame.was_delivered, "nothing delivered")
    testing.expect(t, !is_drag_drop_active(g), "and the drag and drop is over once the button's up")

    // A target of another type never accepts
    frame2 := DndFrame.{value = 3}
    dnd_frame(g, &frame2, NOWHERE, false)
    dnd_drag_to(g, &frame2, dnd_center(frame2.other_rect))
    dnd_frame(g, &frame2, dnd_center(frame2.other_rect), false)
    testing.expect(t, !frame2.other_accepted, "a target of another type doesn't take it")
    return .Ok
}

a_payload_past_16_bytes_is_copied_whole #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := DndFrame.{big = true}
    dnd_drag_to(g, &frame, f32.[0, 0])
    target :: dnd_center(frame.target_rect)
    dnd_frame(g, &frame, target, true)
    payload :: get_drag_drop_payload(g) or_else compute[ptr[ImGuiPayload]] {
            return testing.require(t, false, "a payload")
        }
    testing.expect_eq(t, payload.data_size, 40, "all 40 bytes")
    testing.expect(t, g.drag_drop_payload_buf_heap.count == 40, "kept on the heap, past the local buffer")
    dnd_frame(g, &frame, target, true)
    dnd_frame(g, &frame, target, false)
    testing.expect(t, frame.was_delivered, "delivered")
    testing.expect_eq(t, frame.big_last, cast[u8](40), "its last byte as set")
    testing.expect_eq(t, g.drag_drop_payload_buf_heap.count, 0, "and the heap copy let go after")
    return .Ok
}

clear_drag_drop_resets_the_payload #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := DndFrame.{value = 9}
    dnd_drag_to(g, &frame, NOWHERE)
    testing.expect(t, g.drag_drop_payload.data_frame_count != -1, "a payload set")
    clear_drag_drop(g)
    testing.expect(t, !g.drag_drop_active, "inactive")
    testing.expect_eq(t, g.drag_drop_payload.data_frame_count, -1, "the payload cleared")
    testing.expect(t, g.drag_drop_payload.source_id == 0 && g.drag_drop_payload.data == null, "with no source or data")
    testing.expect(t, !payload_is_data_type(&g.drag_drop_payload, ""), "and no type")
    testing.expect_eq(t, g.drag_drop_accept_frame_count, -1, "nothing accepted")
    return .Ok
}
