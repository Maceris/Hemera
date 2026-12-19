package imgui

/*
 * From Dear ImGui's imgui_draw.cpp, its sections Default font data (ProggyClean.ttf) and Default font data
 * (ProggyForever-Regular-minimal.ttf): the two fonts upstream embeds, ProggyClean for AddFontDefaultBitmap and the
 * minimal ProggyForever for AddFontDefaultVector. The fonts are under the MIT license, each with its own copyright,
 * in fonts/LICENSE.txt.
 *
 * Upstream embeds each font as a C array of its bytes compressed with stb_compress (binary_to_compressed_c), since C
 * can't embed a file, and its Decompression code section unpacks them; here the .ttf files in fonts/ are embedded as
 * they are, decoded from upstream's arrays byte for byte, so the Decompression code section isn't ported.
 */

// [SECTION] Default font data (ProggyClean.ttf)

/*
 * MIT License / Copyright (c) 2004, 2005 Tristan Grimmer
 * Download and more information at https://github.com/bluescan/proggyfonts
 */

/** ProggyClean.ttf, 41208 bytes: upstream's proggy_clean_ttf, decompressed. */
PROGGY_CLEAN_TTF :: #file_data("fonts/ProggyClean.ttf")

// [SECTION] Default font data (ProggyForever-Regular-minimal.ttf)

/*
 * Based on ProggyForever: https://github.com/ocornut/proggyforever
 * MIT license / Copyright (c) 2026 Disco Hello, Copyright (c) 2019,2023 Tristan Grimmer
 */

/** ProggyForever-Regular-minimal.ttf, 18556 bytes: upstream's proggy_forever_minimal_ttf, decompressed. */
PROGGY_FOREVER_MINIMAL_TTF :: #file_data("fonts/ProggyForever-Regular-minimal.ttf")
