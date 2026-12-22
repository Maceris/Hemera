package gamepad

/** The most pads there can be at once; more than that aren't seen until one goes. */
MAX_GAMEPADS :: 8

/** How far a stick is pushed, of 1, before most programs say it is: worn ones don't come back to the middle. */
STICK_DEAD_ZONE : f32 : 0.25
/** How far a trigger is pulled, of 1, before most programs say it is. */
TRIGGER_DEAD_ZONE : f32 : 0.1

/** A pad's buttons, by where they are. Its triggers aren't among them: they're State's. */
Button :: enum {
    /** The four under the right thumb: Xbox's A, B, X and Y, PlayStation's cross, circle, square and triangle. */
    FaceDown,
    FaceRight,
    FaceLeft,
    FaceUp,
    /** The directional pad's. Two next to each other can be held at once. */
    DpadUp,
    DpadDown,
    DpadLeft,
    DpadRight,
    /** The upper of the two at each forefinger: LB and RB, L1 and R1. */
    LeftShoulder,
    RightShoulder,
    /** A stick pressed in: L3 and R3. */
    LeftStick,
    RightStick,
    /** The right of the two in the middle: Start, Menu, Options, +. */
    Start,
    /** The left of the two in the middle: Back, View, Share, Create, -. */
    Back,
}

/** How a pad is at one moment. A zeroed one has nothing held or pushed. */
State :: struct {
    /** Which buttons are held: each one's button_bit. */
    buttons : u32,
    /** The left stick, as the pad gives it, with no dead zone: from -1 at the left to 1 at the right. */
    left_x : f32,
    /** From -1 toward the player, down, to 1 away from them, up. */
    left_y : f32,
    /** The right stick, likewise. */
    right_x : f32,
    /** The right stick, likewise. */
    right_y : f32,
    /** The left trigger: from 0, let go of, to 1, pulled all the way. One that's only a button is 0 or 1. */
    left_trigger : f32,
    /** The right trigger, likewise. */
    right_trigger : f32,
}

/** A place for a pad. */
Slot :: struct {
    /** How the pad is; null while there's none here. */
    state : State?,
    /** Whether the state's one the program made up, which updates leave as it is. */
    made_up : bool,
}

/** The pads there are. Made by open; at one address for its life. For one thread at a time. */
Gamepads :: struct {
    /** A pad keeps its place until it's disconnected; one that's connected takes the first that's free. */
    slots : Slot[MAX_GAMEPADS],
    /** The system's own. */
    system : SystemGamepads,
}

/**
 * Start reading pads. It can't fail: where they can't be read there are none.
 *
 * @return The pads, none of them read before the first update; for close.
 */
open :: fn() -> ptr[mut Gamepads] {
    pads :: new(Gamepads)
    system_open(&pads.system)
    return pads
}

/** Stop reading pads. They, and all that open made, are gone. */
close :: fn(pads : ptr[mut Gamepads]) {
    system_close(&pads.system)
    free(pads)
}

/** See which pads are connected, and how each is now, but for those that are made up: once a frame. */
update :: fn(pads : ptr[mut Gamepads]) {
    system_update(pads)
}

/**
 * How a pad was at the last update.
 *
 * @param pads The pads.
 * @param index Its place, from 0; past MAX_GAMEPADS there are none.
 * @return Its state; null if there's no pad there.
 */
state_of :: fn(pads : ptr[Gamepads], index : usize) -> State? {
    return if index < MAX_GAMEPADS { pads.slots[index].state } else { null }
}

/**
 * How every pad was at the last update, as if they were one, for a program with one player, who may pick up any: what's
 * held on any is held, and each stick and trigger is where it's pushed the furthest.
 *
 * @param pads The pads.
 * @param only_made_up Whether to leave out all but those that are made up.
 * @return The state; null if there are no pads.
 */
combined_state :: fn(pads : ptr[Gamepads], only_made_up : bool = false) -> State? {
    any := false
    all := State.{}
    for &slot in pads.slots {
        state :: slot.state or_continue
        if only_made_up && !slot.made_up {
            continue
        }
        any = true
        all.buttons |= state.buttons
        // A stick is one pad's or another's, not its x from one and its y from the other
        if push_of(state.left_x, state.left_y) > push_of(all.left_x, all.left_y) {
            all.left_x = state.left_x
            all.left_y = state.left_y
        }
        if push_of(state.right_x, state.right_y) > push_of(all.right_x, all.right_y) {
            all.right_x = state.right_x
            all.right_y = state.right_y
        }
        all.left_trigger = max(all.left_trigger, state.left_trigger)
        all.right_trigger = max(all.right_trigger, state.right_trigger)
    }
    return if any { all } else { null }
}

/** How far a stick's pushed, squared. */
push_of :: fn(x : f32, y : f32) -> f32 {
    return x * x + y * y
}

/** A button's bit in State.buttons. */
button_bit :: fn(button : Button) -> u32 {
    return cast[u32](1) << cast[u32](button)
}

/** Whether a button's held. */
is_held :: fn(state : State, button : Button) -> bool {
    return (state.buttons & button_bit(button)) != 0
}

/**
 * How far a stick or trigger is pushed past its dead zone.
 *
 * @param value How far it's pushed: -1 to 1, or 0 to 1; anything past them is taken as them.
 * @param zone The dead zone: from 0, for none, to under 1.
 * @return 0 within the zone; past it, evenly up to 1 or down to -1, so that there's no jump at its edge.
 */
past_dead_zone :: fn(value : f32, zone : f32) -> f32 {
    pushed :: min(if value < 0 { -value } else { value }, 1.0)
    if !(pushed > zone) {
        return 0
    }
    past :: (pushed - zone) / (1.0 - zone)
    return if value < 0 { -past } else { past }
}

/**
 * Put a pad that isn't there in a place, for a test or a recording. Everything that reads pads takes it as any other,
 * and no pad of the system's takes the place while it's there.
 *
 * @param pads The pads.
 * @param index Its place, from 0; nothing is done past MAX_GAMEPADS. A real pad there is hidden until this one goes.
 * @param state How it is, until this is called again; null to take it away, or leave what isn't made up as it is.
 */
make_up :: fn(pads : ptr[mut Gamepads], index : usize, state : State?) {
    if index >= MAX_GAMEPADS {
        return void
    }
    slot :: &pads.slots[index]
    if state is_some || slot.made_up {
        slot.state = state
        slot.made_up = state is_some
    }
}

/**
 * Keep what an update read of a place's pad, unless one that's made up is there.
 *
 * @param index The place; nothing is done past MAX_GAMEPADS.
 * @param state How the pad is; null for none.
 */
keep_state :: fn(pads : ptr[mut Gamepads], index : usize, state : State?) {
    if index < MAX_GAMEPADS && !pads.slots[index].made_up {
        pads.slots[index].state = state
    }
}

/** A button's bit if it's held, or 0. */
bit_if :: fn(held : bool, button : Button) -> u32 {
    return if held { button_bit(button) } else { 0 }
}
