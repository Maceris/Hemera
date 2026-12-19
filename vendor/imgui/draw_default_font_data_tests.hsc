package imgui

import fonts from "std:fonts"
import strings from "std:strings"
import testing from "std:testing"

/*
 * The default fonts' data: each font opens with std/fonts, kept or not, has a glyph for every printable ASCII
 * character, and each of those glyphs' outlines reads, with contours for all but the space.
 */

/** Check a default font: opened, its printable ASCII glyphs found, and their outlines read. */
check_default_font :: fn(t : ptr[mut testing.T], data #escaping : u8[], name : string) -> testing.Outcome {
    opened :: fonts.open(data)
    testing.require(t, opened != null, strings.format("% opens", name) or_else name)?
    kept :: fonts.open_kept(data)
    testing.require(t, kept != null, strings.format("% opens to keep", name) or_else name)?
    kept_font :: kept or_else fonts.KeptFont.{}
    font :: fonts.font_of(&kept_font)
    testing.expect(t, font.units_per_em != 0, "it has units per em")
    testing.expect(t, font.ascender > 0 && font.descender < 0, "it has an ascender and a descender")
    outline := fonts.Outline.{}
    defer fonts.free_outline(&outline)
    for point in cast[u32](0x20)..=cast[u32](0x7e) {
        glyph :: fonts.glyph_index(&font, point)
        if glyph == 0 {
            testing.note(t, strings.format("% has no glyph for U+%{04X}", name, point) or_else "")
            testing.fail(t, "a printable ASCII character has no glyph")
            continue
        }
        testing.expect(t, fonts.advance(&font, glyph) > 0, "each glyph has an advance")
        fonts.clear(&outline)
        if !fonts.glyph_outline(&font, glyph, &outline) {
            testing.note(t, strings.format("% couldn't read the outline of U+%{04X}", name, point) or_else "")
            testing.fail(t, "an outline isn't read")
            continue
        }
        if point != 0x20 && outline.verbs.count == 0 {
            testing.note(t, strings.format("% has an empty outline for U+%{04X}", name, point) or_else "")
            testing.fail(t, "a printable character other than space has no contours")
        }
    }
    return .Ok
}

opens_proggy_clean #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, PROGGY_CLEAN_TTF.count, cast[usize](41208), "ProggyClean.ttf is upstream's size")
    return check_default_font(t, PROGGY_CLEAN_TTF[0..<PROGGY_CLEAN_TTF.count], "ProggyClean.ttf")
}

opens_proggy_forever_minimal #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(
        t,
        PROGGY_FOREVER_MINIMAL_TTF.count,
        cast[usize](18556),
        "ProggyForever-Regular-minimal.ttf is upstream's size"
    )
    return check_default_font(
        t,
        PROGGY_FOREVER_MINIMAL_TTF[0..<PROGGY_FOREVER_MINIMAL_TTF.count],
        "ProggyForever-Regular-minimal.ttf"
    )
}
