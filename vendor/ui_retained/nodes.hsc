package ui_retained

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import maps from "std:maps"
import strings from "std:strings"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"

/*
 * The tree: nodes in a pool, named from outside by handles. Everything that changes a node goes through a function
 * here, which marks the tree to be laid out again; between changes, a frame uses the places it has.
 */

/**
 * Names a node, for as long as it's kept: once the node's removed it finds nothing, for good. The zero value is none's.
 */
Handle :: struct {
    /** Its place in the pool. */
    index : u32,
    /** Which node of those that have had the place: 1 for the first; 0 is no node's. */
    generation : u32,
}

/** What a node is. */
NodeKind :: enum #backed_by(u8) {
    /** Holds others, in a row or a column. */
    Box,
    /** A box whose children scroll, up and down, when they're taller than it. Its height is to be other than fit. */
    Scroll,
    /** Text, wrapped to its width. */
    Label,
    /** Text to click: Clicked. */
    Button,
    /** A box to check, and text beside it: Changed, then checked says which. */
    Checkbox,
    /** A line of text to edit: Changed as it's edited, Submitted by Enter. */
    TextInput,
    /** Whatever a function of the program's submits, in the node's rectangle. */
    Immediate,
    /**
     * Where windows are docked: surfaces whose Placement.dock it is, and any others the user drops there, the
     * program's own ImGui windows too. set_dock_areas says how it's split to start with. ImGui's io.config_flags is to
     * have ImGuiConfigFlags_DockingEnable. Its size is to be other than fit.
     */
    DockSpace,
    /**
     * An image of the UI's (set_image), whose name is its text. Its size, where its spec says fit, is the image's, or
     * for one way that's fixed, what keeps the image's shape.
     */
    Image,
}

/**
 * Submits an Immediate node's content, each frame it's shown: called with ImGui's cursor at the rectangle's top left,
 * its ID stack at the node's ID and drawing clipped to the rectangle. It may use any of ImGui, balanced as ImGui asks,
 * and read the tree; it can't change it (add and remove refuse), but its events may be queued with emit.
 *
 * @param g The ImGui context.
 * @param ui The UI.
 * @param node The node.
 * @param user Spec.user.
 */
ImmediateFn :: alias fn(g : ptr[mut imgui.ImGuiContext], ui : ptr[mut Ui], node : Handle, user : rawptr)

/** How a node is made. Its strings are copied. Its pixels are those of a UI at a scale of 1 (set_scale). */
Spec :: struct {
    kind : NodeKind = .Box,
    /** A Label's, Button's or Checkbox's text, or what a TextInput starts with. UTF-8, shown as it is, "##" and all. */
    text : string,
    /** What a Button has before its text: an image's name (set_icon); empty for none. */
    icon : string,
    /** How an Image's put in its rectangle. */
    fit : ImageFit = .Contain,
    /** Its class, which the theme's rules know it by; empty for none. */
    class : string,
    /** Its width: fit, grow, fixed or percent, of std:ui/layout. */
    width : layout.Axis,
    /** Its height. */
    height : layout.Axis,
    /** Which way a Box's children go, or, for an Overlay, that they're on top of each other. A Scroll's go down. */
    direction : layout.Direction = .Column,
    /** Where a box's children sit across, with room left. */
    align_x : layout.Align = .Start,
    /** Where a box's children sit down, with room left. */
    align_y : layout.Align = .Start,
    /** Where it sits across in an Overlay; null for the box's align_x. */
    anchor_x : layout.Align?,
    /** Where it sits down in an Overlay; null for the box's align_y. */
    anchor_y : layout.Align?,
    /** Moved right from its anchor in an Overlay, in pixels. */
    shift_x : f32,
    /** Moved down from its anchor in an Overlay, in pixels. */
    shift_y : f32,
    /** Room inside its edges, left and right, in pixels; null for its look's. */
    padding_x : f32?,
    /** Room inside its edges, top and bottom, in pixels; null for its look's. */
    padding_y : f32?,
    /** Room between a box's children, in pixels; null for its look's. */
    gap : f32?,
    /** Whether it starts hidden: neither drawn nor given room. */
    hidden : bool,
    /** Whether it starts disabled, and everything in it. */
    disabled : bool,
    /** Whether a Checkbox starts checked. */
    checked : bool,
    /** The most bytes a TextInput's text may have. */
    capacity : usize = 255,
    /** An Immediate node's function. */
    immediate : ImmediateFn?,
    /** Given to immediate; it must outlive the node. */
    user : rawptr,
}

/**
 * What a surface is over, however they're clicked. In a layer, the last made or clicked is on top, but one that's
 * attached is over what it's attached to, and in its layer if that's higher.
 */
Layer :: enum #backed_by(u8) {
    /** Under the others, as for a game's HUD or a workspace. */
    Background,
    /** Between. */
    Normal,
    /** Over them, as for menus and tooltips; but under ImGui's own popups. */
    Front,
}

/** When a surface that isn't hidden is shown. */
Show :: enum #backed_by(u8) {
    /** Always. */
    Always,
    /**
     * Once the node it's attached to has been hovered for a while, or under the keyboard's or gamepad's cursor, until
     * it isn't: a tooltip. It's over every layer, never has the mouse or the keyboard, and is removed with its node.
     */
    Hovered,
}

/**
 * Where a surface goes, and over what: on the display, or attached to a node, as a menu is to its button. Attached, it
 * follows the node each frame, as that's moved and scrolled; it's kept on the display (layout.Float); it's shown only
 * while the node is, and not scrolled out of its scroll areas; and appearing takes the keyboard only if focus says. Its
 * Grow and Percent sizes are of the node's.
 */
Placement :: struct {
    /** Where it sits across the display, if it's narrower. */
    x : layout.Align = .Start,
    /** Where it sits down the display, if it's shorter. */
    y : layout.Align = .Start,
    /** What it's over. */
    layer : Layer = .Normal,
    /** The node it's attached to, of any other surface; none's for the display. x and y aren't used then. */
    attached : Handle,
    /**
     * For an attached one, which point of it goes on which of the node; to isn't used. For a window, its shift is from
     * where x and y put it.
     */
    float : layout.Float,
    /** When it's shown; Hovered is for an attached one alone. */
    show : Show = .Always,
    /** For Hovered, how long the node's to be hovered first, in seconds. */
    delay : f32 = 0.5,
    /**
     * Whether it closes by itself, as a menu does: it's hidden, and has a Closed event, by Escape if it was the last
     * opened, by a press of the mouse outside it and what's attached to it, or as the node it's attached to stops being
     * shown. A press on that node doesn't close it, so a menu's button can.
     */
    closes : bool,
    /**
     * Whether it closes, as closes says, when a button in it is clicked, as a menu does; and then so does the surface
     * it's attached to, if that has this too, and so on. A button something's attached to, but for a tooltip, opens
     * that instead, and closes nothing.
     */
    closes_clicked : bool,
    /**
     * Whether, while it's shown, it and what's attached to it alone have the mouse and the keyboard: a dialog. The
     * rest, the program's own ImGui windows too, is under a backdrop drawn as a Box of the class "backdrop". Modals
     * shown later are over it. Not for an attached one.
     */
    modal : bool,
    /**
     * For an attached one or a window, whether it takes the keyboard as it appears, as a menu should, and for a docked
     * window, is its area's open tab; others always do.
     */
    focus : bool,
    /**
     * Whether it's a window: with a title, its node's text, or its id if that's empty; and moved, sized, and docked in
     * dock spaces and other windows, by the user. Its place and its spec's size are only where it starts, and ImGui
     * keeps where it's put in its settings, by its id. closes gives it a button that hides it, with a Closed event;
     * Escape and presses outside it don't. Its layer is what it's over while it floats. It's not for one that's
     * attached or modal, and it's what the surface was made as: set_placement doesn't change it.
     */
    window : bool,
    /** For a window, the DockSpace it starts in, and is shown only while that is; none's to start by itself. */
    dock : Handle,
    /**
     * Which of the dock space's areas it starts in: set_dock_areas numbers them. If the user has moved the windows that
     * start there, it's with them.
     */
    dock_area : u32,
}

/** An event's action, as bound to a node. */
Binding :: struct {
    /** The action's index; NO_ACTION for none. */
    action : u32 = NO_ACTION,
    /** Its parameters, the node's copy; null for none, and while the action runs. */
    params : rawptr,
    /** Frees params. */
    free_params : (fn(params : rawptr))?,
    /** Works the parameters out as the event's dispatched, in a copy of the action's defaults; null to use params. */
    fill : ParamsFill?,
    /** Given to fill; it must outlive the binding. */
    fill_user : rawptr,
}

/** A node, as the pool keeps it: read it through get, change it with the functions below. */
Node :: struct {
    /** Which node of those that have had this place; see Handle. */
    generation : u32,
    /** Whether it's a node now, not a free place. */
    alive : bool,
    /** Its parent; NO_NODE for a surface. */
    parent : u32 = NO_NODE,
    /** Its first child, or NO_NODE. For a free place, the next free one. */
    first : u32 = NO_NODE,
    /** Its last child, or NO_NODE. */
    last : u32 = NO_NODE,
    /** Its next sibling, or NO_NODE. */
    next : u32 = NO_NODE,
    /** How deep it is: 0 for a surface. */
    depth : u32,
    /** Its id. */
    id : string,
    /** Its path of ids, hashed as ImGui hashes nested IDs: its ImGui ID. */
    imgui_id : imgui.ImGuiID,
    /** What it was made with, but text, icon, class and what follows, which are the node's own. */
    spec : Spec,
    /** Its text; for a TextInput, unused: text_of reads edit. */
    text : string,
    /** What a Button has at its far end: set_hint. */
    hint : string,
    /** A Button's image's name: set_icon. */
    icon : string,
    /** Its class. */
    class : string,
    /** Whether it's hidden, itself. */
    hidden : bool,
    /** Whether it's disabled, itself. */
    disabled : bool,
    /** Whether it's checked. */
    checked : bool,
    /** A TextInput's text, '\0' after it: capacity + 1 bytes. */
    edit : mut u8[],
    /** Whether edit was set, so ImGui, if it's editing it, is to take it over. */
    reload : bool,
    /** What each event does, by EventKind. */
    bindings : Binding[EVENT_KINDS],
    /** A surface's place. */
    placement : Placement,
    /** A DockSpace's own; null for the rest. */
    dock : ptr[mut Dock]?,
    /** Whether a window's to be put in the area it starts in, wherever it is. */
    put_back : bool,
    /** Whether a window's to be brought to the front. */
    raise : bool,
    // ---- Laid out
    /** The size ImGui last gave a window's content, in pixels; 0 until it's been submitted. */
    window_size : imgui.ImVec2,
    /** For a surface, when it was shown, counting up; 0 while it isn't. */
    opened : u64,
    /** For a modal that's shown, how many are up to it: 1 for the first shown. */
    modal : u32,
    /** For a tooltip, how long its node's been hovered, in seconds. */
    hovered_for : f32,
    /** Whether it's in an Overlay, so nodes after it may be over it. */
    overlaid : bool,
    /** Whether it's shown: laid out, as neither it nor any node it's in is hidden. */
    shown : bool,
    /** How it looks in no state, in the display's pixels, its spec's padding and gap over the theme's. */
    look : Look,
    /** Its left edge, in pixels from its surface's; inside a Scroll, as if that weren't scrolled. */
    x : f32,
    /** Its top edge, as x. */
    y : f32,
    /** Its width. */
    w : f32,
    /** Its height. */
    h : f32,
    /** A Scroll's content's height, in pixels. */
    content_h : f32,
    /** Room kept for a Scroll's scroll bar. */
    bar : f32,
    // ---- Submitted
    /** Its rectangle on the display last frame, as scrolled: left, top, right, bottom. */
    rect : imgui.ImRect,
    /** What states it was in last frame; States_Leaving too for what's in one that's leaving. */
    states : States,
    /** Its motion; null until it first has one. */
    motion : ptr[mut Motion]?,
    /** How it was drawn last frame, besides its colours: what its look and its motion come to. */
    pose : Pose,
    /** Whether it's drawn over its surface's edges, not clipped to them, as its pose has moved it. */
    lifted : bool,
    /** The last of the UI's frames it was drawn in; 0 for none. */
    drawn : u64,
    /** What it is when it's dragged, like "card"; empty for not to be. */
    drag : string,
    /** What it says of itself then; empty for its id. */
    drag_value : string,
    /** The kinds of what can be dropped on it, spaces between. */
    drop : string,
    /** Whether it's hidden but still shown, on its way out (States_Leaving). */
    leaving : bool,
}

/** No node: an index past every node's. */
NO_NODE : u32 : 0xffff_ffff
/** The deepest a node may be under its surface. */
MAX_DEPTH :: 64

/** Why the tree wasn't changed. */
TreeError :: enum {
    /** The handle's node is gone. */
    NO_NODE,
    /** An id is empty, or has something but letters, digits, '_', '-', '.' and non-ASCII characters. */
    BAD_ID,
    /** A sibling has the id. */
    DUPLICATE_ID,
    /** The parent can't have children: only a Box and a Scroll can. */
    NOT_A_BOX,
    /** It'd be more than MAX_DEPTH deep. */
    TOO_DEEP,
    /** The frame's being submitted: an Immediate node's function can't change the tree, only emit an event. */
    SUBMITTING,
}

/** A retained UI. The zero value is an empty one with no theme and no actions; make gives one. */
Ui :: struct {
    /** The pool. */
    nodes : Node[..],
    /** The first free place, or NO_NODE. */
    free : u32 = NO_NODE,
    /** The surfaces, in the order they were made. */
    surfaces : u32[..],
    /** The DockSpaces. */
    dock_spaces : u32[..],
    /** Whether it's been said that ImGui's docking isn't enabled. */
    dock_warned : bool,
    /** What its lengths and text are times: set_scale. */
    scale : f32 = 1,
    /** How nodes look; call invalidate after changing it. */
    theme : Theme,
    /** The images nodes and the theme show, by name: set_image. */
    images : maps.HashMap[string, Image, maps.hash_string],
    /** The actions events are dispatched to; null until set, and it must outlive the UI. */
    actions : ptr[mut Actions]?,
    /** The last frame's events, and those emitted since. */
    events : Event[..],
    /** Says which keys do what, to show; null for none. vendor:ui_retained/bindings sets it. */
    keys : KeysFn?,
    /** Given to keys. */
    keys_user : rawptr,
    /** Told of each event before its action runs: watch_events adds them. */
    watchers : Watcher[..],
    /** Asked whether to hold an event's action; null for a UI that isn't being debugged. */
    hold : HoldFn?,
    /** Asked whether to hold an action a script's about to run; null for none. */
    hold_call : HoldCallFn?,
    /** Given to hold and hold_call. */
    hold_user : rawptr,
    /**
     * Whether its windows are kept over every other's but ImGui's popups, for a tool over a program's own UI. Its frame
     * is to be after the program's.
     */
    on_top : bool,
    /** The UIs whose surfaces may have the keyboard while this one has a modal up: tools over it (add_tool). */
    tools : ptr[mut Ui][..],
    /** The ImGui window that dims what's behind a modal: its own for each UI in a context, with a space in it. */
    backdrop : string = BACKDROP,
    /** How many of events have been dispatched: they go when the next frame starts. */
    dispatched : usize,
    /** Whether something changed since the tree was laid out. */
    dirty : bool = true,
    /** The surfaces shown, an attached one after the one it's attached to: the order they're laid out and submitted. */
    shown_surfaces : u32[..],
    /** How many surfaces have been shown, ever: Node.opened's count. */
    openings : u64,
    /** How many modals are shown. */
    modals : u32,
    /** Whether a popup of ImGui's was open when the last frame ended. */
    popup_open : bool,
    /** The windows submitted, as they were ordered: order_windows' own. */
    ranked : RankedWindow[..],
    /** How often it's been laid out, for tests and tools. */
    layouts : u64,
    /** How many frames there have been, and one. */
    frames : u64 = 1,
    /** How long the last frame was, in seconds: ImGui's io.delta_time. */
    step : f32,
    /** Whether anything was on its way to another look in the last frame, so the next is to be drawn too. */
    moving : bool,
    /**
     * Whether nothing's to move or fade: each change is at once, for players who'd rather, and for tests that compare
     * pictures. set_pose still does as it's asked.
     */
    still : bool,
    /** What's being dragged (dragging.hsc). */
    drag : Drag,
    /** How many nodes on their way out what's being submitted is in. */
    inert : u32,
    /** Whether nodes are being submitted. */
    submitting : bool,
    /** What the last layout was for: the display's size. */
    display : imgui.ImVec2,
    /** What the last layout was for: ImGui's font size. */
    font_size : f32,
    /** What the last layout was for: ImGui's font. */
    font : ptr[mut imgui.ImFont]?,
    /** What the last layout was for: how wide a scroll bar is, in the display's pixels. */
    bar : f32,
    /** The layout's nodes. */
    tree : layout.Tree,
    /** The pool index of each of the layout's nodes. */
    order : u32[..],
    /** What a bad index is read and written as. */
    spare : Node,
}

/** An empty UI with the default theme; free it with free_ui. Keep it where it is while a frame runs. */
make :: fn(actions #escaping : ptr[mut Actions]? = null) -> Ui {
    return Ui.{actions = actions, theme = default_theme()}
}

/** Free a UI, its nodes and its theme; not its actions. */
free_ui :: fn(ui : ptr[mut Ui]) {
    for index in cast[u32](0)..<cast[u32](ui.nodes.count) {
        if node_at(ui, index).alive {
            free_node(ui, index)
        }
    }
    runtime.array_free(&ui.nodes)
    runtime.array_free(&ui.surfaces)
    runtime.array_free(&ui.dock_spaces)
    runtime.array_free(&ui.events)
    runtime.array_free(&ui.watchers)
    runtime.array_free(&ui.tools)
    runtime.array_free(&ui.order)
    runtime.array_free(&ui.shown_surfaces)
    runtime.array_free(&ui.ranked)
    layout.free_tree(&ui.tree)
    free_theme(&ui.theme)
    free_images(ui)
}

/** Have the tree laid out again next frame, after changing something no function here changes, like the theme. */
invalidate :: fn(ui : ptr[mut Ui]) {
    ui.dirty = true
}

/** A node by its place; for a bad one, a scratch node whose writes are lost. Good until the next node's added. */
node_at :: fn(ui : ptr[mut Ui], index : u32) -> ptr[mut Node] {
    at :: cast[usize](index)
    if at < ui.nodes.count {
        return &ui.nodes[at]
    }
    ui.spare = Node.{}
    return &ui.spare
}

/** The place of a handle's node, or NO_NODE if it's gone. */
index_of :: fn(ui : ptr[Ui], handle : Handle) -> u32 {
    at :: cast[usize](handle.index)
    if at < ui.nodes.count && ui.nodes[at].alive && ui.nodes[at].generation == handle.generation {
        return handle.index
    }
    return NO_NODE
}

/** The handle of the node at a place; none's for a bad one. */
handle_of :: fn(ui : ptr[Ui], index : u32) -> Handle {
    at :: cast[usize](index)
    if at < ui.nodes.count && ui.nodes[at].alive {
        return Handle.{index = index, generation = ui.nodes[at].generation}
    }
    return Handle.{}
}

/** A handle's node, to read; null if it's gone. Good until a node's added or the UI's freed. */
get :: fn(ui : ptr[Ui], handle : Handle) -> ptr[Node]? {
    at :: cast[usize](handle.index)
    if at < ui.nodes.count && ui.nodes[at].alive && ui.nodes[at].generation == handle.generation {
        return &ui.nodes[at]
    }
    return null
}

/** Whether an id can be a node's: what can't be mistaken for the paths, selectors and ID syntax ids go in. */
is_id :: fn(id : string) -> bool {
    for byte in string_bytes(id) {
        if !(is_alphanumeric(byte) || byte == '_' || byte == '-' || byte == '.' || byte >= 0x80) {
            return false
        }
    }
    return id.count > 0
}

/**
 * Add a surface: a tree of its own on the display, as an ImGui window without decoration. Its size is its spec's: grow
 * for the whole display, fit for its content's.
 *
 * @param ui The UI.
 * @param id Its id, unique among surfaces, and among the program's ImGui windows' names.
 * @param placement Where it goes. Surfaces are over those made before them, until one's clicked.
 * @param spec The box: Box or Scroll; with no class, "surface", or for a window, "window", whose title is its text.
 * @return Its handle.
 * @error NOT_A_BOX The spec's kind isn't Box or Scroll.
 * @error BAD_ID The id is empty or has a character ids can't.
 * @error DUPLICATE_ID Another surface has the id.
 * @error SUBMITTING An Immediate node's function is running.
 */
add_surface :: fn(
    ui : ptr[mut Ui],
    id : string,
    placement : Placement = Placement.{},
    spec #escaping : Spec = Spec.{}
) -> Result[Handle, TreeError] {
    if !holds_children(spec.kind) {
        return .Error(.NOT_A_BOX)
    }
    index :: new_node(ui, NO_NODE, id, spec)?
    made :: node_at(ui, index)
    made.placement = placement
    if made.class.count == 0 {
        made.class = copy_text(if placement.window { "window" } else { "surface" })
    }
    runtime.array_add(&ui.surfaces, index)
    return .Ok(handle_of(ui, index))
}

/**
 * Add a node after its parent's other children.
 *
 * @param ui The UI.
 * @param parent A Box or a Scroll.
 * @param id Its id, unique among its siblings: part of its ImGui ID and of selectors.
 * @param spec What it is.
 * @return Its handle.
 * @error NO_NODE The parent is gone.
 * @error NOT_A_BOX The parent can't have children.
 * @error BAD_ID The id is empty or has a character ids can't.
 * @error DUPLICATE_ID A sibling has the id.
 * @error TOO_DEEP It would be more than MAX_DEPTH deep.
 * @error SUBMITTING An Immediate node's function is running.
 */
add :: fn(
    ui : ptr[mut Ui],
    parent : Handle,
    id : string,
    spec #escaping : Spec = Spec.{}
) -> Result[Handle, TreeError] {
    above :: index_of(ui, parent)
    if above == NO_NODE {
        return .Error(.NO_NODE)
    }
    if !holds_children(node_at(ui, above).spec.kind) {
        return .Error(.NOT_A_BOX)
    }
    index :: new_node(ui, above, id, spec)?
    return .Ok(handle_of(ui, index))
}

/** Whether nodes of a kind can have children. */
holds_children :: fn(kind : NodeKind) -> bool {
    return kind == .Box || kind == .Scroll
}

/** Make a node and link it under its parent, or give why not. */
new_node :: fn(ui : ptr[mut Ui], parent : u32, id : string, spec #escaping : Spec) -> Result[u32, TreeError] {
    if ui.submitting {
        return .Error(.SUBMITTING)
    }
    if !is_id(id) {
        return .Error(.BAD_ID)
    }
    if child_named(ui, parent, id) != NO_NODE {
        return .Error(.DUPLICATE_ID)
    }
    depth :: if parent == NO_NODE { cast[u32](0) } else { node_at(ui, parent).depth + 1 }
    if depth > MAX_DEPTH {
        return .Error(.TOO_DEEP)
    }
    index := ui.free
    generation : u32 = 1
    if index == NO_NODE {
        index = cast[u32](ui.nodes.count)
        runtime.array_add(&ui.nodes, Node.{})
    }
    else {
        ui.free = node_at(ui, index).first
        generation = node_at(ui, index).generation
    }
    seed :: if parent == NO_NODE { cast[imgui.ImGuiID](0) } else { node_at(ui, parent).imgui_id }
    made :: node_at(ui, index)
    made^ = Node.{
        generation = generation,
        alive = true,
        parent = parent,
        depth = depth,
        id = copy_text(id),
        imgui_id = imgui.im_hash_str(id, seed),
        spec = spec,
        icon = copy_text(spec.icon),
        class = copy_text(spec.class),
        hidden = spec.hidden,
        disabled = spec.disabled,
        checked = spec.checked,
    }
    // The node's own copies are what's read; the caller's go
    made.spec.text = ""
    made.spec.icon = ""
    made.spec.class = ""
    if spec.kind == .TextInput {
        room, failure :: new_array(u8, spec.capacity + 1)
        if failure is_some {
            context.assertion_handler(#source_location, "out of memory")
        }
        made.edit = room
        set_edit(made, spec.text)
    }
    else {
        made.text = copy_text(spec.text)
    }
    if spec.kind == .DockSpace {
        made.dock = new(Dock)
        runtime.array_add(&ui.dock_spaces, index)
    }
    if parent != NO_NODE {
        above :: node_at(ui, parent)
        if above.last == NO_NODE {
            above.first = index
        }
        else {
            node_at(ui, above.last).next = index
        }
        above.last = index
    }
    ui.dirty = true
    return .Ok(index)
}

/** A parent's child by its id, or a surface by its with NO_NODE; NO_NODE if there's none. */
child_named :: fn(ui : ptr[mut Ui], parent : u32, id : string) -> u32 {
    if parent == NO_NODE {
        for index in ui.surfaces {
            if strings.equal(node_at(ui, index).id, id) {
                return index
            }
        }
        return NO_NODE
    }
    child := node_at(ui, parent).first
    loop {
        if child == NO_NODE || strings.equal(node_at(ui, child).id, id) {
            break
        }
        child = node_at(ui, child).next
    }
    return child
}

/**
 * Remove a node and everything in it: their handles find nothing from now on.
 *
 * @error NO_NODE The node is gone already.
 * @error SUBMITTING An Immediate node's function is running.
 */
remove :: fn(ui : ptr[mut Ui], handle : Handle) -> Result[void, TreeError] {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return .Error(.NO_NODE)
    }
    if ui.submitting {
        return .Error(.SUBMITTING)
    }
    unlink(ui, index)
    free_tree_from(ui, index)
    ui.dirty = true
    return .Ok
}

/**
 * Remove everything in a node, keeping it.
 *
 * @error NO_NODE The node is gone.
 * @error SUBMITTING An Immediate node's function is running.
 */
remove_children :: fn(ui : ptr[mut Ui], handle : Handle) -> Result[void, TreeError] {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return .Error(.NO_NODE)
    }
    if ui.submitting {
        return .Error(.SUBMITTING)
    }
    free_children(ui, index)
    ui.dirty = true
    return .Ok
}

/** Take a node out of its parent's children, or the surfaces. */
unlink :: fn(ui : ptr[mut Ui], index : u32) {
    parent :: node_at(ui, index).parent
    if parent == NO_NODE {
        for each, i in ui.surfaces {
            if each == index {
                runtime.array_remove(&ui.surfaces, i)
                break
            }
        }
        return void
    }
    next :: node_at(ui, index).next
    before := NO_NODE
    child := node_at(ui, parent).first
    loop {
        if child == index || child == NO_NODE {
            break
        }
        before = child
        child = node_at(ui, child).next
    }
    if before == NO_NODE {
        node_at(ui, parent).first = next
    }
    else {
        node_at(ui, before).next = next
    }
    if node_at(ui, parent).last == index {
        node_at(ui, parent).last = before
    }
}

/** Free a node's children, and theirs. */
free_children :: fn(ui : ptr[mut Ui], index : u32) {
    child := node_at(ui, index).first
    loop {
        if child == NO_NODE {
            break
        }
        next :: node_at(ui, child).next
        free_tree_from(ui, child)
        child = next
    }
    node_at(ui, index).first = NO_NODE
    node_at(ui, index).last = NO_NODE
}

/** Free a node and everything in it; its links from outside are its caller's to cut. No deeper than MAX_DEPTH. */
free_tree_from :: fn(ui : ptr[mut Ui], index : u32) {
    free_children(ui, index)
    free_node(ui, index)
    place :: node_at(ui, index)
    generation :: place.generation
    // A place whose generations are used up is left empty, so an old handle never finds a new node
    place^ = Node.{generation = generation}
    if generation != 0xffff_ffff {
        place.generation = generation + 1
        place.first = ui.free
        ui.free = index
    }
}

/** Free what a node owns. */
free_node :: fn(ui : ptr[mut Ui], index : u32) {
    made :: node_at(ui, index)
    free_text(made.id)
    free_text(made.text)
    free_text(made.hint)
    free_text(made.icon)
    free_text(made.class)
    free_array(made.edit)
    free_text(made.drag)
    free_text(made.drag_value)
    free_text(made.drop)
    match made.motion {
        case Some(motion) => free(motion)
        case None => {}
    }
    made.motion = null
    if made.dock is_some {
        free_dock(made)
        for each, i in ui.dock_spaces {
            if each == index {
                runtime.array_remove(&ui.dock_spaces, i)
                break
            }
        }
    }
    for &binding in made.bindings {
        free_binding(binding)
    }
}

// ---- Changing a node

/**
 * Change a node's text, with no event.
 *
 * @param ui The UI.
 * @param handle The node.
 * @param text The text, copied. A TextInput's is cut at its capacity, between characters, and replaces what's being
 *     typed in it.
 * @return False if the node's gone.
 */
set_text :: fn(ui : ptr[mut Ui], handle : Handle, text : string) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    if made.spec.kind == .TextInput {
        set_edit(made, text)
        made.reload = true
        return true
    }
    if !strings.equal(made.text, text) {
        // Copied before the old one's freed: text may be part of it
        copied :: copy_text(text)
        free_text(made.text)
        made.text = copied
        ui.dirty = true
    }
    return true
}

/**
 * Have a Button show something at its far end, fainter, like the keys that do what it does: its text is then at its
 * near end, as a menu's items are. Any other node keeps it but doesn't show it.
 *
 * @param ui The UI.
 * @param handle The node.
 * @param text What to show, copied; empty for nothing.
 * @return False if the node's gone.
 */
set_hint :: fn(ui : ptr[mut Ui], handle : Handle, text : string) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    if !strings.equal(made.hint, text) {
        copied :: copy_text(text)
        free_text(made.hint)
        made.hint = copied
        ui.dirty = true
    }
    return true
}

/** A node's text, a TextInput's as edited; empty if the node's gone. Good until it's changed. */
text_of :: fn(ui : ptr[Ui], handle : Handle) -> string {
    made :: get(ui, handle) or_return ""
    if made.spec.kind != .TextInput {
        return made.text
    }
    for byte, i in made.edit {
        if byte == 0 {
            return string_of_bytes(made.edit[0..<i])
        }
    }
    return ""
}

/** Write a TextInput's text, cut to its room between characters. */
set_edit :: fn(made : ptr[mut Node], text : string) {
    bytes :: string_bytes(text)
    if made.edit.count == 0 {
        return void
    }
    count := min(bytes.count, made.edit.count - 1)
    // Not in the middle of a character: its later bytes are 10xxxxxx
    loop {
        if count == 0 || count >= bytes.count || (bytes[count] & 0xC0) != 0x80 {
            break
        }
        count -= 1
    }
    for &byte, i in made.edit {
        byte^ = if i < count && i < bytes.count { bytes[i] } else { cast[u8](0) }
    }
}

/**
 * Show or hide a node; hidden, it and everything in it take no room, once it's left, if the theme has it do so
 * (States_Leaving). False if it's gone.
 */
set_hidden :: fn(ui : ptr[mut Ui], handle : Handle, hidden : bool) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    if made.hidden != hidden {
        if hidden {
            hide(ui, index)
        }
        else {
            made.hidden = false
            made.leaving = false
            ui.dirty = true
        }
    }
    return true
}

/** Disable or enable a node and everything in it. False if it's gone. */
set_disabled :: fn(ui : ptr[mut Ui], handle : Handle, disabled : bool) -> bool {
    index :: index_of(ui, handle)
    node_at(ui, index).disabled = disabled
    return index != NO_NODE
}

/** Check or uncheck a Checkbox, with no event. False if it's gone. */
set_checked :: fn(ui : ptr[mut Ui], handle : Handle, checked : bool) -> bool {
    index :: index_of(ui, handle)
    node_at(ui, index).checked = checked
    return index != NO_NODE
}

/** Change a node's class; copied. False if it's gone. */
set_class :: fn(ui : ptr[mut Ui], handle : Handle, class : string) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    if !strings.equal(made.class, class) {
        copied :: copy_text(class)
        was :: node_look(ui, made, made.states)
        free_text(made.class)
        made.class = copied
        if made.motion is_none && made.drawn == ui.frames && node_look(ui, made, made.states).time > 0 {
            // It changes from how it is, which nothing else remembers
            motion :: motion_of(ui, made)
            motion.shown = was
            motion.to = was
        }
        ui.dirty = true
    }
    return true
}

/**
 * Change how a node's laid out: its spec's sizes, direction, alignment, anchors, shifts, padding, gap and fit, and an
 * Immediate node's function and user. The spec's other fields aren't used.
 *
 * @param ui The UI.
 * @param handle The node.
 * @param spec What it's to be laid out as.
 * @return False if it's gone.
 */
set_spec :: fn(ui : ptr[mut Ui], handle : Handle, spec #escaping : Spec) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    kept :: made.spec
    made.spec = spec
    made.spec.kind = kept.kind
    made.spec.capacity = kept.capacity
    made.spec.text = ""
    made.spec.icon = ""
    made.spec.class = ""
    ui.dirty = true
    return true
}

/**
 * Move a node among its siblings, which it stays one of.
 *
 * @param ui The UI.
 * @param handle The node; not a surface.
 * @param after The sibling it's to come after; none's to be first.
 * @return Ok if it's there, moved or not.
 * @error NO_NODE The node or the sibling is gone, they've different parents, they're the same one, or it's a surface.
 * @error SUBMITTING An Immediate node's function is running.
 */
move_after :: fn(ui : ptr[mut Ui], handle : Handle, after : Handle) -> Result[void, TreeError] {
    index :: index_of(ui, handle)
    before :: index_of(ui, after)
    if ui.submitting {
        return .Error(.SUBMITTING)
    }
    parent :: node_at(ui, index).parent
    if index == NO_NODE || parent == NO_NODE {
        return .Error(.NO_NODE)
    }
    if before == NO_NODE {
        if after.generation != 0 {
            return .Error(.NO_NODE)
        }
        if node_at(ui, parent).first == index {
            return .Ok
        }
        unlink(ui, index)
        node_at(ui, index).next = node_at(ui, parent).first
        node_at(ui, parent).first = index
    }
    else {
        if before == index || node_at(ui, before).parent != parent {
            return .Error(.NO_NODE)
        }
        if node_at(ui, before).next == index {
            return .Ok
        }
        unlink(ui, index)
        next :: node_at(ui, before).next
        node_at(ui, index).next = next
        node_at(ui, before).next = index
        if next == NO_NODE {
            node_at(ui, parent).last = index
        }
    }
    ui.dirty = true
    return .Ok
}

/**
 * Change where a surface goes, but not whether it's a window; one given another dock or
 * area is put there. False if it's gone, or isn't a surface.
 */
set_placement :: fn(ui : ptr[mut Ui], handle : Handle, placement : Placement) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE || node_at(ui, index).parent != NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    window :: made.placement.window
    was :: made.placement.dock
    if window && was.generation != 0 {
        same :: was.index == placement.dock.index && was.generation == placement.dock.generation
        made.put_back = made.put_back || !same || made.placement.dock_area != placement.dock_area
    }
    made.placement = placement
    made.placement.window = window
    ui.dirty = true
    return true
}

/** Change how a node's sized. False if it's gone. */
set_size :: fn(ui : ptr[mut Ui], handle : Handle, width : layout.Axis, height : layout.Axis) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    made.spec.width = width
    made.spec.height = height
    ui.dirty = true
    return true
}
