/**
 * Markup for a retained UI (vendor:ui_retained): KDL 2.0 text (std:encoding/kdl) that says what surfaces have in them,
 * over the program's own data, and may be loaded again while the program runs.
 *
 *     template heading text {
 *         label $text class=heading
 *     }
 *     surface shop width=300 {
 *         heading "Gold: {gold}"
 *         for tool in=tools key="tool.id" {
 *             button "{tool.name}, {tool.price:.2}" id=buy enabled="gold >= tool.price" on-click="shop.buy(id: tool.id)"
 *         }
 *         label "Nothing to sell" visible="tools.count == 0"
 *     }
 *
 * - The program's data is a struct of its own, given to make: its fields are the names expressions start with, read
 *   through its type's description, so nothing's registered or copied (values.hsc, expressions.hsc).
 * - Everything's checked as it's loaded: elements, attributes, names, types, actions and their parameters, each with
 *   its line and column (Markup.issues). Markup with anything wrong changes nothing.
 * - Elements (declarations.hsc): surface, row, column, overlay, scroll, label, button, checkbox, text-input, image,
 *   spacer, dock-space, window, and view, a function the program registered. "for item in=list key=expression" has
 *   what's in it once for each element.
 * - "template name parameters.." is an element of the markup's own, with $parameter where it's to be, one given #null
 *   as if it weren't given, and children where what it's used with goes. "children footer" is a slot, which a use gives
 *   with "slot footer { .. }". import "controls.kdl" brings another file's templates (Markup.import_file).
 * - A surface in an element is attached to it, unless it's modal, and has the element's path before its id:
 *   "shop.bar.file.menu". So a menu, or a dialog, is a template, each of a "for"'s elements can have one, and a
 *   template or a "for" of surfaces can be outermost. ui_retained.register_surface_actions has the actions they need,
 *   like on-click="surface.toggle".
 *
 *       template menu text {
 *           button $text on-click="surface.toggle" {
 *               surface menu class=menu at-y=end visible=#false closes=#true closes-on-click=#true { children }
 *           }
 *       }
 *
 *   A template can't use itself, so a menu's levels are each written.
 * - "window id title=text" is a surface the user moves, sizes and docks. In a dock-space it starts docked: in the
 *   middle, or in the "dock" it's in, a part split off a side of what's left there. A dock in a dock splits that, and
 *   one with no windows takes no room. A window's id is as written, wherever it is.
 *
 *       dock-space {
 *           dock left size="25%" {
 *               window tools title=Tools
 *               dock down size="50%" { window layers title=Layers }
 *           }
 *           for file in=files key="file.name" { window document title="{file.name}" }
 *       }
 *
 *   The program enables ImGui's docking (ImGuiConfigFlags_DockingEnable). The user's layout is kept as the markup's
 *   loaded again, but for windows written in another dock than before; the action dock.reset puts all back.
 * - Attributes (attributes.hsc) are ui_retained.Spec's and Placement's, dashed: min-width, align-x, shift-y, padding.
 *   text, class, tooltip, icon, sizes, and what's dragged and dropped may have values in braces, like "{price:.2}";
 *   visible, enabled and checked are conditions; on-click, on-change, on-submit, on-close and on-drop are actions,
 *   whose parameters may use event.text and event.checked.
 * - drag=card makes an element one that can be dragged, and drag-value="{i}" is what it says of itself then; drop="card
 *   chip" is what can be dropped on one, and event.value is what that said:
 *
 *       for card i in=hand { image "{card.face}" drag=card drag-value="{i}" }
 *       row drop="{table.full ? '' : 'card'}" on-drop="table.play(index: to_int(event.value))"
 *
 * - The program's key bindings (vendor:ui_retained/bindings) are shown as they are now: key_of('game.roll') in an
 *   expression is an input's keys, a tooltip has after it the keys that do what the element's on-click does, and a
 *   button with keys=#true has them at its far end, as a menu's items do.
 * - image "die-{face}" shows an image the program gave the UI (ui_retained.set_image), fit=contain, cover or stretch,
 *   and a button has one before its text with icon="coin".
 * - script="shop.lua#greet" is a script that runs for as long as the element's there (vendor:ui_retained/scripts).
 * - Ids are as in ui_retained; an element without one is "label-1" and so on. One right in a "for" has the element's
 *   key after it: "buy.hammer".
 * - load again keeps the nodes that are still there (instances.hsc), and so what's scrolled, open and typed.
 * - Themes have files too (themes.hsc), which say how things move: time=0.15 on a style, and one for states=appearing,
 *   leaving or hovered that's faded, moved or larger.
 * - A program can have its files in it (embedded.hsc), loaded by load_embedded, and check them as it's compiled, so
 *   that a name that isn't there, or an action's parameter of the wrong type, fails the build with its file and line:
 *
 *       FILES :: EmbeddedFile.[.{name = "shop.kdl", data = #file_data("shop.kdl")}]
 *       #run check[Shop](FILES, "shop.kdl", "", set_up)
 *
 * - An action's call can be written as text, and text run as one (calls.hsc). origin_of and add_bindings say where a
 *   node was written, and what each of its attributes is worked out from (bindings.hsc).
 *
 * Each frame is refresh, then ui_retained.frame.
 */
package ui_retained_markup

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained is; vendor:ui_retained/markup/watch reads files. */
PACKAGE_TIER :: tiers.Tier.Allocating
