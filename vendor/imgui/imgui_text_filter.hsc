package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiTextFilter
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_TEXT_FILTER_PORTED :: true

// [SECTION] ImGuiTextFilter

/** Helper: Parse and apply text filters e.g. 'aaa bbb -ccc'. ImGuiTextFilter::Draw. */
text_filter_draw :: fn(
    g : ptr[mut ImGuiContext],
    text_filter : ptr[mut ImGuiTextFilter],
    label : string = "Filter"
) -> bool {
    return text_filter_draw_with_hint(g, text_filter, label, "incl -excl")
}

/** Use set_next_item_width() manually if you want to use this. */
text_filter_draw_with_hint :: fn(
    g : ptr[mut ImGuiContext],
    text_filter : ptr[mut ImGuiTextFilter],
    label : string = "Filter",
    hint : string = "incl -excl"
) -> bool {
    value_changed :: input_text_with_hint(g, label, hint, text_filter.input_buf)
    if value_changed {
        text_filter_build(text_filter)
    }
    return value_changed
}

/**
 * The filter's text: input_buf up to its zero terminator, or all of it when it has none. The port's own.
 */
text_filter_text :: fn(text_filter : ptr[ImGuiTextFilter]) -> string {
    len : usize = 0
    for c in text_filter.input_buf {
        if c == 0 {
            break
        }
        len += 1
    }
    return string_of_bytes(text_filter.input_buf[0..<min(len, text_filter.input_buf.count)])
}

/**
 * Parse filter and split into a format optimal for PassFilter()
 *
 * Words are split by spaces and commas, blanks before them trimmed; a word in double quotes keeps its spaces and
 * commas, its quotes left out. A word after '-' excludes, and the rest include: a comma starts a new sequence of them
 * (OR), and words in one sequence must all match (AND).
 */
text_filter_build :: fn(text_filter : ptr[mut ImGuiTextFilter]) {
    array_resize(&text_filter.items, 0)
    text_filter.count_exclude = 0

    buf :: text_filter_text(text_filter)
    buf_e :: buf.count
    seq_start_idx : i32 = -1
    word_b : usize = 0
    loop {
        // Trim blanks
        loop {
            word_b += 1
        }
        while // FIXME: UTF-8 support
        word_b < buf_e && im_char_is_blank_a(cast[u8](buf[word_b]))
        is_excl :: word_b < buf_e && buf[word_b] == '-'
        if is_excl {
            word_b += 1
        }
        is_quote :: word_b < buf_e && buf[word_b] == '"'
        word_e : usize = 0
        if is_quote {
            // Parsing quotes. Omit storing leading/trailing quotes.
            word_b += 1
            match im_strchr_range(buf[min(word_b, buf_e)..], '"') {
                case Some(rest) => word_e = buf_e - rest.count
                case None => word_e = buf_e
            }
        }
        else {
            // Handle both ' ' and ',' separators.
            word_e = word_b
            loop {
                if buf[word_e] == ' ' || buf[word_e] == ',' {
                    break
                }
                word_e += 1
            }
            while word_e < buf_e
        }

        // Min length
        if word_e > word_b {
            // Add to list. The '-' is not stored in items but implicitly inferred using (n < count_exclude).
            item :: ImGuiTextFilterItem.{begin = cast[i32](word_b), len = cast[i32](word_e - word_b)}
            if is_excl {
                array_insert(&text_filter.items, cast[usize](text_filter.count_exclude), item)
                text_filter.count_exclude += 1
                if seq_start_idx != -1 {
                    seq_start_idx += 1
                }
            }
            else {
                if seq_start_idx == -1 {
                    seq_start_idx = cast[i32](text_filter.items.count)
                }
                array_add(&text_filter.items, item)
                start :: cast[usize](seq_start_idx)
                // Bounds: the sequence's start is one of the items, the one just added at the latest
                if start < text_filter.items.count {
                    text_filter.items[start].count_include += 1
                }
            }
        }

        // Next sequence
        if str_char_at(buf, word_e) == ',' {
            seq_start_idx = -1
        }
        word_b = word_e + 1
    }
    while word_b < buf_e
}

/**
 * FIXME: Could use a specialized ImStristr() + pre-convert our filter to uppercase.
 *
 * @param text The text tested; upstream's NULL is "".
 * @return Whether it passes: no item excluding it, and every item of some sequence of includes in it; true for a
 *     filter with no items, or only excluding ones.
 */
text_filter_pass_filter :: fn(text_filter : ptr[ImGuiTextFilter], text : string) -> bool {
    items :: text_filter.items
    if items.count == 0 {
        return true
    }
    buf :: text_filter_text(text_filter)

    // Filters are sorted so that '-' ones are always leading.
    seq : usize = 0
    seq_excl_end :: min(cast[usize](max(text_filter.count_exclude, 0)), items.count)
    for i in 0..<seq_excl_end {
        if im_stristr(text, text_filter_item_text(buf, &items[i])) != null {
            return false
        }
    }
    seq = seq_excl_end

    // Process includes
    seq_end :: items.count
    // When no inclusion are specified (only exclusions) we implicitly pass
    if seq == seq_end {
        return true
    }
    loop {
        seq_incl_end :: min(seq + cast[usize](max(items[seq].count_include, 0)), seq_end)
        assert(items[seq].count_include > 0, "ImGuiTextFilter: an include item that doesn't start a sequence")
        all_matched := true
        for i in seq..<seq_incl_end {
            if im_stristr(text, text_filter_item_text(buf, &items[i])) == null {
                all_matched = false
                break
            }
        }
        // All matched
        if all_matched {
            return true
        }
        // Try next
        seq = max(seq_incl_end, seq + 1)
    }
    while seq < seq_end
    return false
}

/** An item's text, from the filter's text it's an offset into. The port's own. */
text_filter_item_text :: fn(buf : string, item : ptr[ImGuiTextFilterItem]) -> string {
    begin :: min(cast[usize](max(item.begin, 0)), buf.count)
    end :: max(begin, min(begin + cast[usize](max(item.len, 0)), buf.count))
    return buf[begin..<end]
}
