package imgui_test_suite

/**
 * Whether the driver drives menus and tab bars as the tests that use them expect. False until context_input.hsc and
 * context_items.hsc do these, which the tests gated on it need:
 * - menu_action finds each item after the first in its menu's popup, "###Menu_00", "###Menu_01" and on by depth, as
 *   BeginPopupMenuEx names them, rather than in "//$FOCUSED": a sub-menu opened by hovering takes focus, and a click
 *   on a menu gives it back to the window the menu is in (set_focus_id), so the focused window is often not the menu.
 * - menu_action moves onto an item that's already open without focusing its window (focusing the window under an open
 *   menu closes the menu), and its .Hover hovers the last item instead of clicking it.
 * - mouse_move runs a frame after the one the mouse arrived in, so hovered_id_previous_frame is the item, and what
 *   hovering opens or closes has happened.
 * - tab_close hovers the tab first: an unselected tab's close button exists only while it's hovered.
 * - Moving to a tab the tab bar scrolled out of view scrolls it back in (ScrollToTabItem).
 * - A path through another window's menu bar, "##MainMenuBar/Menu 1", finds the menu under that window's "##MenuBar".
 * - After key_press(Alt) the menu layer's first item is the nav ID: the nav init request Alt makes is resolved in the
 *   next frame's NavUpdate, a frame after key_up returns (nav_menu_alt_key, inputs_owner_single_mod).
 * - Items of a menu bar clipped by a narrow window, and items covered by another window, are reachable without
 *   bringing the window to the front (testengine_hover_*).
 * Some tests here also fail on window_move and window_resize, and nav_menu_close on a Left key in a hovered sub-menu,
 * for reasons not traced.
 */
DRIVER_MENUS_PORTED :: false
