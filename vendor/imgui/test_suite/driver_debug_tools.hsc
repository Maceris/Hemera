package imgui_test_suite

/*
 * The debug tools agent's driver notes: what the driver lacks that the debug tools' tests found.
 */

/**
 * Whether item_open_all and item_close_all act on items: false while gather_items_id copies each item's record when
 * the item is added, before ItemInfo reports its Openable and Opened status, so item_act finds nothing to open or
 * close. Taking the engine's record after the gathered frame fixes that, but then item_close_all really closes, and
 * the tests that click a path below closed nodes (testengine_ref_auto_open, demo_cov_metrics, perf_demo_all) need the
 * driver to open a reference's parents as upstream's does; and item_open_all has to act on each item once, or the
 * demo's menus and arrow-only tree nodes are clicked again in every pass and it never ends.
 */
DRIVER_ITEM_ACTION_ALL_PORTED :: false
