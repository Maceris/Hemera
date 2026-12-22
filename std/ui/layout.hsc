package ui

import runtime from "base:runtime"
import fonts from "std:fonts"
import layout from "std:ui/layout"

/* A frame's layout: its nodes given to std/ui/layout, which places them, its text measured here in the UI's faces. */

/** The most lines one text has; past them, the rest isn't laid out. */
MAX_LINES :: 4096

/** The faces a frame's text is in, for its layout and drawing. */
Faces :: struct #scoped {
    /** The proportional face. */
    sans : fonts.Font,
    /** The monospaced face. */
    mono : fonts.Font,
}

/** A UI's faces, as make read them; a face whose bytes weren't a font is empty, its text measured as nothing. */
faces_of :: fn(ui : ptr[Ui]) -> Faces {
    return Faces.{sans = fonts.font_of(&ui.sans), mono = fonts.font_of(&ui.mono)}
}

/** The face a style's in. */
face :: fn(faces : ptr[Faces], style : TextStyle) -> ptr[fonts.Font] {
    return if style.mono { &faces.mono } else { &faces.sans }
}

/** What measuring a frame's text needs. */
Measuring :: struct #scoped {
    /** The UI, its nodes at the layout's indexes. */
    ui : ptr[mut Ui],
    /** Its faces. */
    faces : ptr[Faces],
    /** The lines of the text measured last, kept for their memory. */
    lines : ptr[mut fonts.Line[..]],
}

/** Lay out the frame's tree: every node's place and size. */
lay_out :: fn(ui : ptr[mut Ui]) {
    faces :: faces_of(ui)
    lines : fonts.Line[..]
    defer runtime.array_free(&lines)
    layout.clear(&ui.tree)
    for each in ui.nodes {
        _ = layout.add(
            &ui.tree,
            each.parent,
            layout.Node.{
                width = each.box.width,
                height = each.box.height,
                direction = each.box.direction,
                padding_x = each.box.padding_x,
                padding_y = each.box.padding_y,
                gap = each.box.gap,
                align_x = each.box.align_x,
                align_y = each.box.align_y,
                measured = each.is_text,
                scrolls = each.scrolls,
                scroll = if each.scrolls { kept_of(ui, each.id).scroll } else { cast[f32](0) },
            }
        )
    }
    measuring := Measuring.{ui = ui, faces = &faces, lines = &lines}
    layout.lay_out(&ui.tree, layout.Measurer.{data = &measuring, width = text_width, height = text_height})
    for index in cast[u32](0)..<cast[u32](ui.nodes.count) {
        placed :: layout.node(&ui.tree, index)
        made :: node(ui, index)
        made.x = placed.x
        made.y = placed.y
        made.w = placed.w
        made.h = placed.h
        made.content_h = placed.content_h
    }
}

/** What a text node wants across: unwrapped, its longest line; at the least, its longest word if it wraps. */
text_width :: fn(data : rawptr, index : u32) -> layout.Width {
    measuring :: cast[ptr[mut Measuring]](data)
    ui :: measuring.ui
    made :: node(ui, index)
    style :: resolved(ui, made.style)
    font :: face(measuring.faces, style)
    text :: text_of(ui.text[0..<ui.text.count], made.text_start, made.text_count)
    want := cast[f32](0)
    runtime.array_reset(measuring.lines)
    fonts.wrap(font, style.size, text, 1.0e9, measuring.lines)
    for line in measuring.lines^ {
        want = max(line.width, want)
    }
    return layout.Width.{want = want, least = if style.wrap { longest_word(font, style.size, text) } else { want }}
}

/** How tall a text node is, wrapped to a width if its style wraps. */
text_height :: fn(data : rawptr, index : u32, width : f32) -> f32 {
    measuring :: cast[ptr[mut Measuring]](data)
    ui :: measuring.ui
    made :: node(ui, index)
    style :: resolved(ui, made.style)
    font :: face(measuring.faces, style)
    text :: text_of(ui.text[0..<ui.text.count], made.text_start, made.text_count)
    runtime.array_reset(measuring.lines)
    // Half a pixel over, so rounding never wraps a line that fits exactly
    fonts.wrap(font, style.size, text, if style.wrap { width + 0.5 } else { cast[f32](1.0e9) }, measuring.lines)
    count :: if measuring.lines.count > 0 { measuring.lines.count } else { cast[usize](1) }
    height :: if font.units_per_em == 0 { style.size * 1.4 } else { fonts.line_height(font, style.size) }
    return cast[f32](count) * height
}

/** The widest word of text, at a size: the narrowest its wrapping can make it. */
longest_word :: fn(font : ptr[fonts.Font], size : f32, text : u8[]) -> f32 {
    longest := cast[f32](0)
    start := cast[usize](0)
    for i in cast[usize](0)..<text.count + 1 {
        // At the end, a space or a line break; the text's indexed only once it's known not to be the end
        breaks :: i >= text.count || text[i] == cast[u8](' ') || text[i] == cast[u8]('\n')
        if breaks {
            if i > start && i <= text.count {
                width :: fonts.measure(font, size, text[start..<i])
                longest = max(width, longest)
            }
            start = i + 1
        }
    }
    return longest
}
