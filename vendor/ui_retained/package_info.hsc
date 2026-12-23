/**
 * A retained-mode UI drawn through Dear ImGui (vendor:imgui): a program builds a tree of nodes once and changes it as
 * its state changes, and each frame lays the tree out (std:ui/layout) and submits it as ImGui items, so docking,
 * navigation, text editing and ImGui's own tools work on it, and heavy custom widgets go inside it as Immediate nodes.
 *
 * - Nodes (nodes.hsc) are named by Handles, which outlive what they name and then find nothing. A node's id is unique
 *   among its siblings; its path of ids is its ImGui ID and what tests find it by (selectors.hsc).
 * - Each root node is a surface, a window of its own: placed on the display, or attached to a node as a menu is to its
 *   button, in one of three layers (Placement). It may be modal, close by itself as a menu does, or be shown by
 *   hovering as a tooltip is (layers.hsc).
 * - A surface may instead be a window with a title, that the user moves, sizes and docks: into a DockSpace node, which
 *   set_dock_areas splits to start with, or into another window (docking.hsc). ImGui's settings keep where they're put.
 * - What a user does is data (events.hsc): an Event queued while the frame's submitted, and dispatched after it to the
 *   action bound to it, so an action may change the tree, even remove the node it came from.
 * - Nodes can be dragged and dropped on others, by the mouse, the keyboard or a gamepad (dragging.hsc).
 * - Actions (actions.hsc) are registered once by name with a typed struct of parameters; buttons, markup, key bindings
 *   and tests all call the same ones. The package has a few of its own (surface_actions.hsc).
 * - How it looks is a Theme (theme.hsc): colours by name, and styles by kind, class and state. Nothing's inherited from
 *   a parent. Images are the program's textures, by name (images.hsc). A look may change over
 *   time, and nodes be moved, turned, scaled and faded without laying anything out (motion.hsc). One factor scales it
 *   all, for any display (scale.hsc).
 * - A tree can also be written in files, over the program's own data, and loaded again as they're edited:
 *   vendor:ui_retained/markup.
 * - Lua scripts can call its actions, change its nodes, and wait for what a user does: vendor:ui_retained/scripts.
 * - Keys, mouse buttons and a pad's can run its actions too, from a file, and players can change them:
 *   vendor:ui_retained/bindings.
 * - Tools over a program's UI, each a UI of its own (add_tool): an inspector, vendor:ui_retained/inspector, and a
 *   palette to run any action by its name, vendor:ui_retained/palette. What's done can be recorded and run again:
 *   vendor:ui_retained/recording.
 * - Tests drive it as a user would, vendor:ui_retained/automation, and compare how it looks with pictures,
 *   vendor:ui_retained/automation/pictures.
 *
 * frame does a frame's work, between imgui.new_frame and imgui.render. A frame that changes nothing allocates nothing.
 */
package ui_retained

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:imgui is. */
PACKAGE_TIER :: tiers.Tier.Allocating
