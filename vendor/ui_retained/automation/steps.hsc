package ui_retained_automation

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained from "vendor:ui_retained"
import ui_retained_bindings from "vendor:ui_retained/bindings"

/** A test's hold on a UI. */
Steps :: struct #scoped {
    /** The driver's context, whose GUI function calls ui_retained.frame on ui. */
    ctx : ptr[mut driver.ImGuiTestContext],
    /** The UI. */
    ui : ptr[mut ui_retained.Ui],
    /** How long a step waits before it fails, in seconds of the UI's time, not the clock's. */
    patience : f32 = 2,
}

/**
 * What a node can be waited to be (ui_retained.Condition). All but Absent need the selector to name exactly one node.
 */
Condition :: alias ui_retained.Condition

/** Whether a selector's node is as a condition says, now. */
holds :: fn(steps : ptr[Steps], selector : string, condition : Condition) -> bool {
    return ui_retained.holds(steps.ui, selector, condition)
}

/** Run a frame, adding its seconds to waited; false, with none run, once that's past the steps' patience. */
another_frame :: fn(steps : ptr[Steps], waited : ptr[mut f32]) -> bool {
    if waited^ >= steps.patience {
        return false
    }
    driver.yield(steps.ctx)
    waited^ += steps.ctx.frame_delta_time
    return true
}

/** How a selector's nodes are, for a failure's note. */
note_node :: fn(steps : ptr[Steps], selector : string) {
    t :: &steps.ctx.t
    found :: ui_retained.find(steps.ui, selector)
    match ui_retained.get(steps.ui, found.node) {
        case Some(
            node
        ) => testing.note(
            t,
            "% names % nodes; the first: %, shown %, states %, text '%'",
            selector,
            found.count,
            ui_retained.kind_name(node.spec.kind),
            node.shown,
            cast[u32](node.states),
            ui_retained.text_of(steps.ui, found.node)
        )
        case None => testing.note(t, "% names no node", selector)
    }
}

/**
 * Run frames until a selector's node is as a condition says.
 *
 * @param steps The steps.
 * @param selector The node (ui_retained.find).
 * @param condition What it's to be.
 * @param location Where the step is; the caller's own.
 * @return Ok once it is, at once if it already was; Failed, recorded, once patience runs out.
 */
wait :: fn(
    steps : ptr[Steps],
    selector : string,
    condition : Condition,
    location := #caller_location
) -> testing.Outcome {
    waited := cast[f32](0)
    loop {
        if holds(steps, selector, condition) {
            return .Ok
        }
        if !another_frame(steps, &waited) {
            break
        }
    }
    note_node(steps, selector)
    testing.note(&steps.ctx.t, "waited % s for it to be %", waited, condition)
    testing.fail(&steps.ctx.t, "a node to be as waited for", location)
    return .Error(.Failed)
}

/** Run frames until a selector's node's text is this, as wait. A TextInput's is its text as edited. */
wait_text :: fn(steps : ptr[Steps], selector : string, text : string, location := #caller_location) -> testing.Outcome {
    waited := cast[f32](0)
    loop {
        found :: ui_retained.find(steps.ui, selector)
        if found.count == 1 && strings.equal(ui_retained.text_of(steps.ui, found.node), text) {
            return .Ok
        }
        if !another_frame(steps, &waited) {
            break
        }
    }
    note_node(steps, selector)
    testing.note(&steps.ctx.t, "waited % s for its text to be '%'", waited, text)
    testing.fail(&steps.ctx.t, "a node's text to be as waited for", location)
    return .Error(.Failed)
}

/** Run frames until a selector names exactly this many nodes, as wait. */
wait_count :: fn(
    steps : ptr[Steps],
    selector : string,
    count : usize,
    location := #caller_location
) -> testing.Outcome {
    waited := cast[f32](0)
    loop {
        if ui_retained.find(steps.ui, selector).count == count {
            return .Ok
        }
        if !another_frame(steps, &waited) {
            break
        }
    }
    note_node(steps, selector)
    testing.note(&steps.ctx.t, "waited % s for % nodes", waited, count)
    testing.fail(&steps.ctx.t, "a selector to name as many nodes as waited for", location)
    return .Error(.Failed)
}

/** Run frames until a program's own condition holds, as wait: called with data before each. */
wait_until :: fn(
    steps : ptr[Steps],
    condition : (fn(data : rawptr) -> bool),
    data : rawptr,
    location := #caller_location
) -> testing.Outcome {
    waited := cast[f32](0)
    loop {
        if condition(data) {
            return .Ok
        }
        if !another_frame(steps, &waited) {
            break
        }
    }
    testing.note(&steps.ctx.t, "waited % s", waited)
    testing.fail(&steps.ctx.t, "a condition to hold", location)
    return .Error(.Failed)
}

/**
 * Move the mouse over a node's middle, once it's shown, scrolling the areas it's in with the wheel until it's in view.
 *
 * @return Ok with the mouse over it; Failed, recorded, if it never shows, can't be scrolled into view, or, for a
 *     control, something else is over it.
 */
hover :: fn(steps : ptr[Steps], selector : string, location := #caller_location) -> testing.Outcome {
    return move_over(steps, selector, true, location)
}

/** As hover; exposed is whether a control's to be what ImGui has as hovered, as none is while something's dragged. */
move_over :: fn(
    steps : ptr[Steps],
    selector : string,
    exposed : bool,
    location := #caller_location
) -> testing.Outcome {
    wait(steps, selector, .Shown, location)?
    ctx :: steps.ctx
    handle :: ui_retained.find(steps.ui, selector).node
    waited := cast[f32](0)
    loop {
        node :: ui_retained.get(steps.ui, handle) or_break
        // Not through node after a frame, which may add nodes and so move them all
        before :: node.rect
        middle :: (before.min + before.max) * 0.5
        area :: scroll_hiding(steps.ui, node, middle)
        match area {
            case None => {
                driver.mouse_move_to_pos(ctx, middle)
                driver.yield(ctx)
                now :: ui_retained.get(steps.ui, handle) or_break
                still :: now.rect.min.x == before.min.x && now.rect.min.y == before.min.y
                control :: now.spec.kind == .Button || now.spec.kind == .Checkbox || now.spec.kind == .TextInput
                disabled :: (now.states & ui_retained.States_Disabled) != 0
                over :: ctx.ui_context.hovered_id == now.imgui_id
                    || ctx.ui_context.hovered_id_previous_frame == now.imgui_id
                if still && (!exposed || !control || disabled || over) {
                    return .Ok
                }
            }
            case Some(rect) => {
                driver.mouse_move_to_pos(ctx, (rect.min + rect.max) * 0.5)
                driver.mouse_wheel_y(ctx, if middle.y < rect.min.y { 1 } else { -1 })
                driver.yield(ctx)
            }
        }
        waited += steps.ctx.frame_delta_time
        if waited >= steps.patience {
            break
        }
    }
    note_node(steps, selector)
    testing.fail(&steps.ctx.t, "to get the mouse over a node: it's gone, out of reach, or covered", location)
    return .Error(.Failed)
}

/** The rectangle of the innermost scroll area whose edge hides a point of a node in it; null if none does. */
scroll_hiding :: fn(ui : ptr[mut ui_retained.Ui], node : ptr[ui_retained.Node], point : imgui.ImVec2) -> imgui.ImRect? {
    above := node.parent
    loop {
        if above == ui_retained.NO_NODE {
            return null
        }
        area :: ui_retained.node_at(ui, above)
        if area.spec.kind == .Scroll && (point.y < area.rect.min.y || point.y >= area.rect.max.y) {
            return area.rect
        }
        above = area.parent
    }
}

/**
 * Click a node's middle with the left button, once it's shown and usable. When it returns, the click's action has run
 * and what it changed is laid out.
 *
 * @return Ok if it was clicked; Failed, recorded, as wait and hover fail.
 */
click :: fn(steps : ptr[Steps], selector : string, location := #caller_location) -> testing.Outcome {
    wait(steps, selector, .Enabled, location)?
    hover(steps, selector, location)?
    driver.mouse_click(steps.ctx)
    driver.yield(steps.ctx)
    return .Ok
}

/**
 * Drag a node by its middle with the left button and drop it on the middle of another, once they're shown and usable,
 * scrolling to each. When it returns, the action of what it was dropped on has run, and what that changed is laid out.
 *
 * @param from What to drag (ui_retained.set_drag).
 * @param onto What to drop it on (ui_retained.set_drop).
 * @return Ok if it was dropped there; Failed, recorded, as click fails, or if it can't be dragged, or isn't taken: it's
 *     let go of then, and goes back.
 */
drag :: fn(steps : ptr[Steps], from : string, onto : string, location := #caller_location) -> testing.Outcome {
    wait(steps, from, .Enabled, location)?
    hover(steps, from, location)?
    ctx :: steps.ctx
    driver.mouse_down(ctx)
    driver.mouse_lift_drag_threshold(ctx)
    driver.yield(ctx)
    node :: ui_retained.find(steps.ui, from).node
    held :: ui_retained.dragged(steps.ui)
    if held.generation == 0 || held.index != node.index {
        driver.mouse_up(ctx)
        note_node(steps, from)
        testing.fail(&ctx.t, "a node to be dragged", location)
        return .Error(.Failed)
    }
    moved := move_over(steps, onto, false, location)
    if moved is_ok {
        // ImGui has a target only from the frame after it's first over it
        driver.yield(ctx)
        target :: ui_retained.find(steps.ui, onto).node
        states :: ui_retained.node_at(steps.ui, target.index).states
        if (states & ui_retained.States_Targeted) == 0 {
            note_node(steps, onto)
            testing.fail(&ctx.t, "a node to take what's dragged over it", location)
            moved = .Error(.Failed)
        }
    }
    driver.mouse_up(ctx)
    driver.yield(ctx)
    return moved
}

/** Replace a TextInput's text by typing, leaving it focused; an Outcome as click's. */
type_into :: fn(steps : ptr[Steps], selector : string, text : string, location := #caller_location) -> testing.Outcome {
    click(steps, selector, location)?
    wait(steps, selector, .Focused, location)?
    driver.key_chars_replace(steps.ctx, text)
    return wait_text(steps, selector, text, location)
}

/**
 * Press a chord of vendor:ui_retained/bindings and let it go: keys for whatever has the keyboard, and the mouse's
 * buttons and wheel where the mouse is.
 */
press_chord :: fn(steps : ptr[Steps], chord : ui_retained_bindings.Chord) {
    ctx :: steps.ctx
    key :: ui_retained_bindings.key_of_chord(chord)
    if !ui_retained_bindings.is_mouse(key) {
        driver.key_press(ctx, chord)
        driver.yield(ctx)
        return void
    }
    modifiers :: ui_retained_bindings.modifiers_of(chord)
    if modifiers != ui_retained_bindings.NO_CHORD {
        driver.key_down(ctx, modifiers)
    }
    if ui_retained_bindings.is_wheel(key) {
        driver.mouse_wheel(
            ctx,
            if key == ui_retained_bindings.WHEEL_UP {
                f32.[0, 1]
            }
            else if key == ui_retained_bindings.WHEEL_DOWN {
                f32.[0, -1]
            }
            else {
                f32.[if key == ui_retained_bindings.WHEEL_LEFT { 1 } else { -1 }, 0]
            }
        )
    }
    else {
        // ImGui has its buttons in the same order as their keys
        driver.mouse_click(ctx, cast[imgui.ImGuiMouseButton](key - cast[u32](imgui.ImGuiKey.MouseLeft)))
    }
    if modifiers != ui_retained_bindings.NO_CHORD {
        driver.key_up(ctx, modifiers)
    }
    driver.yield(ctx)
}

/** Press a key and let it go, for whatever has the keyboard. */
press :: fn(steps : ptr[Steps], key : imgui.ImGuiKey) {
    driver.key_press(steps.ctx, driver.key(key))
    driver.yield(steps.ctx)
}
