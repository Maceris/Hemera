/**
 * Lua scripts for a retained UI (vendor:ui_retained): they call the program's actions, read its data, change nodes and
 * wait, for a click or a week, without a thread or a callback.
 *
 *     -- shop.lua
 *     function greet()
 *         ui.set_text("shop/said", "Welcome!")
 *         await(ui.after(2))
 *         if await(ui.ask("confirm")) == "yes" then
 *             shop.buy{id = data.tools[1].id}
 *         end
 *     end
 *
 *     made :: ui_retained_scripts.make(&ui, &shop) or_return ..
 *     _ = ui_retained_scripts.set_source(made, "shop.lua", text)
 *     _ = ui_retained_scripts.start(made, "shop.lua#greet")
 *     // Each frame, after ui_retained.frame
 *     ui_retained_scripts.update(made, g.io.delta_time)
 *
 * # What's here
 *
 * - Scripts (scripts.hsc): the sources by name, and the scripts running. "shop.lua" runs the file; "shop.lua#name" runs
 *   it from its label name, or if it has none, runs it and then its function name. Each has globals of its own, a
 *   budget for each frame, and the memory they share is capped.
 * - What a script has: Lua's safe libraries, print, await and token (vendor:lua/host's env.hsc), and
 *   - an action "area.verb" as area.verb{parameter = value}; one without a dot is in actions (globals.hsc);
 *   - data, the program's own struct, read-only and as it is now, its lists counting from 1 (data.hsc);
 *   - ui, to look at nodes, change them and wait for them, by selector (interface.hsc, waits.hsc);
 *   - ui.pressed("game.roll"), to wait for a key of the program's bindings (vendor:ui_retained/bindings), and ui.keys;
 *   - self, the selector of the node it's a script of, if it is.
 * - connect lets markup (vendor:ui_retained/markup) have script="shop.lua#row", which runs while its node's there.
 * - vendor:ui_retained/scripts/watch loads sources from files as they change; vendor:ui_retained/scripts/automation
 *   runs tests written in Lua.
 *
 * Scripts are kept in memory only: they end with the program.
 */
package ui_retained_scripts

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained and vendor:lua/host are. */
PACKAGE_TIER :: tiers.Tier.Allocating
