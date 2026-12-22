package png_test

// Written by make_cases.py

KIND0_DEPTH1_PNG :: #file_data("images/kind0_depth1.png")
KIND0_DEPTH1_RGBA :: #file_data("images/kind0_depth1.rgba")
KIND0_DEPTH1_CLEAR_PNG :: #file_data("images/kind0_depth1_clear.png")
KIND0_DEPTH1_CLEAR_RGBA :: #file_data("images/kind0_depth1_clear.rgba")
KIND0_DEPTH2_PNG :: #file_data("images/kind0_depth2.png")
KIND0_DEPTH2_RGBA :: #file_data("images/kind0_depth2.rgba")
KIND0_DEPTH2_CLEAR_PNG :: #file_data("images/kind0_depth2_clear.png")
KIND0_DEPTH2_CLEAR_RGBA :: #file_data("images/kind0_depth2_clear.rgba")
KIND0_DEPTH4_PNG :: #file_data("images/kind0_depth4.png")
KIND0_DEPTH4_RGBA :: #file_data("images/kind0_depth4.rgba")
KIND0_DEPTH4_CLEAR_PNG :: #file_data("images/kind0_depth4_clear.png")
KIND0_DEPTH4_CLEAR_RGBA :: #file_data("images/kind0_depth4_clear.rgba")
KIND0_DEPTH8_PNG :: #file_data("images/kind0_depth8.png")
KIND0_DEPTH8_RGBA :: #file_data("images/kind0_depth8.rgba")
KIND0_DEPTH8_CLEAR_PNG :: #file_data("images/kind0_depth8_clear.png")
KIND0_DEPTH8_CLEAR_RGBA :: #file_data("images/kind0_depth8_clear.rgba")
KIND0_DEPTH16_PNG :: #file_data("images/kind0_depth16.png")
KIND0_DEPTH16_RGBA :: #file_data("images/kind0_depth16.rgba")
KIND0_DEPTH16_CLEAR_PNG :: #file_data("images/kind0_depth16_clear.png")
KIND0_DEPTH16_CLEAR_RGBA :: #file_data("images/kind0_depth16_clear.rgba")
KIND2_DEPTH8_PNG :: #file_data("images/kind2_depth8.png")
KIND2_DEPTH8_RGBA :: #file_data("images/kind2_depth8.rgba")
KIND2_DEPTH8_CLEAR_PNG :: #file_data("images/kind2_depth8_clear.png")
KIND2_DEPTH8_CLEAR_RGBA :: #file_data("images/kind2_depth8_clear.rgba")
KIND2_DEPTH16_PNG :: #file_data("images/kind2_depth16.png")
KIND2_DEPTH16_RGBA :: #file_data("images/kind2_depth16.rgba")
KIND2_DEPTH16_CLEAR_PNG :: #file_data("images/kind2_depth16_clear.png")
KIND2_DEPTH16_CLEAR_RGBA :: #file_data("images/kind2_depth16_clear.rgba")
KIND3_DEPTH1_PNG :: #file_data("images/kind3_depth1.png")
KIND3_DEPTH1_RGBA :: #file_data("images/kind3_depth1.rgba")
KIND3_DEPTH1_CLEAR_PNG :: #file_data("images/kind3_depth1_clear.png")
KIND3_DEPTH1_CLEAR_RGBA :: #file_data("images/kind3_depth1_clear.rgba")
KIND3_DEPTH2_PNG :: #file_data("images/kind3_depth2.png")
KIND3_DEPTH2_RGBA :: #file_data("images/kind3_depth2.rgba")
KIND3_DEPTH2_CLEAR_PNG :: #file_data("images/kind3_depth2_clear.png")
KIND3_DEPTH2_CLEAR_RGBA :: #file_data("images/kind3_depth2_clear.rgba")
KIND3_DEPTH4_PNG :: #file_data("images/kind3_depth4.png")
KIND3_DEPTH4_RGBA :: #file_data("images/kind3_depth4.rgba")
KIND3_DEPTH4_CLEAR_PNG :: #file_data("images/kind3_depth4_clear.png")
KIND3_DEPTH4_CLEAR_RGBA :: #file_data("images/kind3_depth4_clear.rgba")
KIND3_DEPTH8_PNG :: #file_data("images/kind3_depth8.png")
KIND3_DEPTH8_RGBA :: #file_data("images/kind3_depth8.rgba")
KIND3_DEPTH8_CLEAR_PNG :: #file_data("images/kind3_depth8_clear.png")
KIND3_DEPTH8_CLEAR_RGBA :: #file_data("images/kind3_depth8_clear.rgba")
KIND4_DEPTH8_PNG :: #file_data("images/kind4_depth8.png")
KIND4_DEPTH8_RGBA :: #file_data("images/kind4_depth8.rgba")
KIND4_DEPTH16_PNG :: #file_data("images/kind4_depth16.png")
KIND4_DEPTH16_RGBA :: #file_data("images/kind4_depth16.rgba")
KIND6_DEPTH8_PNG :: #file_data("images/kind6_depth8.png")
KIND6_DEPTH8_RGBA :: #file_data("images/kind6_depth8.rgba")
KIND6_DEPTH16_PNG :: #file_data("images/kind6_depth16.png")
KIND6_DEPTH16_RGBA :: #file_data("images/kind6_depth16.rgba")
CODES_PNG :: #file_data("images/codes.png")
CODES_RGBA :: #file_data("images/codes.rgba")
STORED_PNG :: #file_data("images/stored.png")
STORED_RGBA :: #file_data("images/stored.rgba")
FIXED_PNG :: #file_data("images/fixed.png")
FIXED_RGBA :: #file_data("images/fixed.rgba")
NO_REPEATS_PNG :: #file_data("images/no_repeats.png")
NO_REPEATS_RGBA :: #file_data("images/no_repeats.rgba")
PARTS_PNG :: #file_data("images/parts.png")
PARTS_RGBA :: #file_data("images/parts.rgba")
ONE_PNG :: #file_data("images/one.png")
ONE_RGBA :: #file_data("images/one.rgba")

/** Every one of images/. */
CASES :: Case.[
    .{name = "kind0_depth1", png = KIND0_DEPTH1_PNG, rgba = KIND0_DEPTH1_RGBA, width = 13, height = 7},
    .{name = "kind0_depth1_clear", png = KIND0_DEPTH1_CLEAR_PNG, rgba = KIND0_DEPTH1_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind0_depth2", png = KIND0_DEPTH2_PNG, rgba = KIND0_DEPTH2_RGBA, width = 13, height = 7},
    .{name = "kind0_depth2_clear", png = KIND0_DEPTH2_CLEAR_PNG, rgba = KIND0_DEPTH2_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind0_depth4", png = KIND0_DEPTH4_PNG, rgba = KIND0_DEPTH4_RGBA, width = 13, height = 7},
    .{name = "kind0_depth4_clear", png = KIND0_DEPTH4_CLEAR_PNG, rgba = KIND0_DEPTH4_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind0_depth8", png = KIND0_DEPTH8_PNG, rgba = KIND0_DEPTH8_RGBA, width = 13, height = 7},
    .{name = "kind0_depth8_clear", png = KIND0_DEPTH8_CLEAR_PNG, rgba = KIND0_DEPTH8_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind0_depth16", png = KIND0_DEPTH16_PNG, rgba = KIND0_DEPTH16_RGBA, width = 13, height = 7},
    .{name = "kind0_depth16_clear", png = KIND0_DEPTH16_CLEAR_PNG, rgba = KIND0_DEPTH16_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind2_depth8", png = KIND2_DEPTH8_PNG, rgba = KIND2_DEPTH8_RGBA, width = 13, height = 7},
    .{name = "kind2_depth8_clear", png = KIND2_DEPTH8_CLEAR_PNG, rgba = KIND2_DEPTH8_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind2_depth16", png = KIND2_DEPTH16_PNG, rgba = KIND2_DEPTH16_RGBA, width = 13, height = 7},
    .{name = "kind2_depth16_clear", png = KIND2_DEPTH16_CLEAR_PNG, rgba = KIND2_DEPTH16_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind3_depth1", png = KIND3_DEPTH1_PNG, rgba = KIND3_DEPTH1_RGBA, width = 13, height = 7},
    .{name = "kind3_depth1_clear", png = KIND3_DEPTH1_CLEAR_PNG, rgba = KIND3_DEPTH1_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind3_depth2", png = KIND3_DEPTH2_PNG, rgba = KIND3_DEPTH2_RGBA, width = 13, height = 7},
    .{name = "kind3_depth2_clear", png = KIND3_DEPTH2_CLEAR_PNG, rgba = KIND3_DEPTH2_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind3_depth4", png = KIND3_DEPTH4_PNG, rgba = KIND3_DEPTH4_RGBA, width = 13, height = 7},
    .{name = "kind3_depth4_clear", png = KIND3_DEPTH4_CLEAR_PNG, rgba = KIND3_DEPTH4_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind3_depth8", png = KIND3_DEPTH8_PNG, rgba = KIND3_DEPTH8_RGBA, width = 13, height = 7},
    .{name = "kind3_depth8_clear", png = KIND3_DEPTH8_CLEAR_PNG, rgba = KIND3_DEPTH8_CLEAR_RGBA, width = 13, height = 7},
    .{name = "kind4_depth8", png = KIND4_DEPTH8_PNG, rgba = KIND4_DEPTH8_RGBA, width = 13, height = 7},
    .{name = "kind4_depth16", png = KIND4_DEPTH16_PNG, rgba = KIND4_DEPTH16_RGBA, width = 13, height = 7},
    .{name = "kind6_depth8", png = KIND6_DEPTH8_PNG, rgba = KIND6_DEPTH8_RGBA, width = 13, height = 7},
    .{name = "kind6_depth16", png = KIND6_DEPTH16_PNG, rgba = KIND6_DEPTH16_RGBA, width = 13, height = 7},
    .{name = "codes", png = CODES_PNG, rgba = CODES_RGBA, width = 60, height = 50},
    .{name = "stored", png = STORED_PNG, rgba = STORED_RGBA, width = 60, height = 50},
    .{name = "fixed", png = FIXED_PNG, rgba = FIXED_RGBA, width = 60, height = 50},
    .{name = "no_repeats", png = NO_REPEATS_PNG, rgba = NO_REPEATS_RGBA, width = 60, height = 50},
    .{name = "parts", png = PARTS_PNG, rgba = PARTS_RGBA, width = 60, height = 50},
    .{name = "one", png = ONE_PNG, rgba = ONE_RGBA, width = 1, height = 1}
]
