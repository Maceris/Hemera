package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (String, Format, Hash functions).
 *
 * Upstream's helpers that give a pointer into a text give a string here: the rest of the text from where the pointer
 * would point, so the offset is the text's count less the result's. One that gives NULL for nothing found gives
 * a string? that's null. One that's given a pointer into a text as well as its start (ImStrbol) is given the rest from
 * there in its place. A text that upstream reads to its zero terminator ends at the string's end, or at a zero byte
 * before it, as a terminator in a buffer would.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_STRING_PORTED :: true

// [SECTION] MISC HELPERS/UTILITIES (String, Format, Hash functions)

/**
 * A text's byte at an index, or 0 at its end and past it, as upstream reads a zero-terminated string. The port's own.
 */
str_char_at :: fn(text : string, at : usize) -> u8 {
    return if at < text.count { cast[u8](text[at]) } else { 0 }
}

/*
 * Consider using _stricmp/_strnicmp under Windows or strcasecmp/strncasecmp. We don't actually use either
 * ImStricmp/ImStrnicmp in the codebase any more.
 */
/**
 * Case insensitive compare.
 *
 * @return The first byte that differs, in str2 less in str1, as upstream's, both uppercased as ASCII; 0 when they're
 *     the same text.
 */
im_stricmp :: fn(str1 : string, str2 : string) -> i32 {
    at : usize = 0
    loop {
        d :: cast[i32](im_to_upper(str_char_at(str2, at))) - cast[i32](im_to_upper(str_char_at(str1, at)))
        if d != 0 || str_char_at(str1, at) == 0 {
            return d
        }
        at += 1
    }
}

/**
 * Case insensitive compare to a certain count.
 *
 * @return As im_stricmp, over at most count bytes; 0 when count is 0.
 */
im_strnicmp :: fn(str1 : string, str2 : string, count : usize) -> i32 {
    d : i32 = 0
    at : usize = 0
    loop {
        d = cast[i32](im_to_upper(str_char_at(str2, at))) - cast[i32](im_to_upper(str_char_at(str1, at)))
        if d != 0 || str_char_at(str1, at) == 0 {
            break
        }
        at += 1
    }
    while at < count
    return d
}

/**
 * Copy to a certain count and always zero terminate (strncpy doesn't).
 *
 * @param dst Where the text goes; upstream's char*, writable here.
 * @param src The text, copied up to count - 1 bytes or a zero byte in it, whichever comes first.
 * @param count The bytes of dst written, at most dst.count: the text, then zeros to the last, which is always one.
 *     Nothing is written when it's 0.
 */
im_strncpy :: fn(dst : mut u8[], src : string, count : usize) {
    n :: min(count, dst.count)
    if n < 1 {
        return void
    }
    // FIXME-OPT: strncpy not only doesn't guarantee 0-termination, it also always writes the whole array
    copying := true
    for i in 0..<n - 1 {
        c :: str_char_at(src, i)
        if c == 0 {
            copying = false
        }
        dst[i] = if copying { c } else { 0 }
    }
    dst[n - 1] = 0
}

/**
 * Duplicate a string.
 *
 * @return A copy from the context's allocator with a zero after it, as upstream's, count + 1 bytes, the caller's to
 *     give to free_array.
 */
im_strdup :: fn(g : ptr[mut ImGuiContext], str : string) -> mut u8[] {
    len :: str.count
    buf, error :: new_array(u8, len + 1)
    if error != null || buf.count < len + 1 {
        assert(false, "ImStrdup: out of memory")
        return buf
    }
    for i in 0..<len {
        buf[i] = cast[u8](str[i])
    }
    buf[len] = 0
    return buf
}

/**
 * Duplicate a chunk of memory.
 *
 * @return size bytes from the context's allocator, a copy of src's, the caller's to give back as
 *     free_array(view_of(cast[ptr[u8]](copy), size)); null for a size of 0.
 */
im_memdup :: fn(g : ptr[mut ImGuiContext], src : rawptr, size : usize) -> mut rawptr {
    dst, error :: new_array(u8, size)
    if error != null || dst.count == 0 {
        return null
    }
    intrinsics.mem_copy(cast[mut rawptr](&dst[0]), src, size)
    return cast[mut rawptr](&dst[0])
}

/**
 * Copy in provided buffer, recreate buffer if needed.
 *
 * @param dst A buffer from im_strdup or this, or empty: freed and replaced when the text and its zero don't fit.
 * @param p_dst_size dst's size where it's kept apart from it, updated when dst is replaced; null to take dst.count,
 *     upstream's ImStrlen(dst) + 1 as dst is always a whole buffer here.
 * @param str The text.
 * @return The buffer holding str and a zero after it: dst, or a new one from the context's allocator.
 */
im_strdupcpy :: fn(g : ptr[mut ImGuiContext], dst : mut u8[], p_dst_size : ptr[mut usize]?, str : string) -> mut u8[] {
    dst_buf_size :: match p_dst_size {
        case Some(p) => p^
        case None => dst.count
    }
    src_size :: str.count + 1
    buf := dst
    if dst_buf_size < src_size || dst.count < src_size {
        free_array(dst)
        made, error :: new_array(u8, src_size)
        if error != null {
            assert(false, "ImStrdupcpy: out of memory")
        }
        buf = made
        match p_dst_size {
            case Some(p) => p^ = src_size
            case None => {}
        }
    }
    // Bounds: buf holds the text and its zero, as its size was checked or it was made so
    if buf.count < src_size {
        return buf
    }
    for i in 0..<str.count {
        buf[i] = cast[u8](str[i])
    }
    buf[str.count] = 0
    return buf
}

/**
 * Find first occurrence of 'c' in string range.
 *
 * @return The rest of str from c's first occurrence, or null when it has none.
 */
im_strchr_range :: fn(str : string, c : u8) -> string? {
    for byte, i in str {
        if cast[u8](byte) == c {
            return str[i..]
        }
    }
    return null
}

/**
 * Computer string length (ImWchar string)
 *
 * @param str The characters; upstream's zero-terminated pointer, a view here.
 * @return How many come before the first 0, or all of them when there's none.
 */
im_strlen_w :: fn(str : u32[]) -> i32 {
    // return (int)wcslen((const wchar_t*)str);  // FIXME-OPT: Could use this when wchar_t are 16-bit
    n : i32 = 0
    for c in str {
        if c == 0 {
            break
        }
        n += 1
    }
    return n
}

// Find end-of-line. Return pointer will point to either first \n, either str_end.
/**
 * End end-of-line
 *
 * @return The rest of str from its first '\n', or the empty rest at its end when it has none.
 */
im_streol_range :: fn(str : string) -> string {
    return im_strchr_range(str, '\n') or_else str[str.count..]
}

/**
 * Find beginning-of-line
 *
 * @param buf_mid_line The rest of buf_begin from somewhere in it, as the port gives upstream's pointer: its last
 *     buf_mid_line.count bytes.
 * @param buf_begin The whole text, from its start.
 * @return The rest of buf_begin from the start of the line buf_mid_line is in: just after the '\n' before it, or the
 *     whole text.
 */
im_strbol :: fn(buf_mid_line : string, buf_begin : string) -> string {
    assert(buf_mid_line.count <= buf_begin.count, "ImStrbol: buf_mid_line isn't in buf_begin")
    at := buf_begin.count - min(buf_mid_line.count, buf_begin.count)
    loop {
        // Bounds: at is above 0 and at most buf_begin.count throughout, which the checks don't carry
        if at - 1 >= buf_begin.count || buf_begin[at - 1] == '\n' {
            break
        }
        at -= 1
    }
    while at > 0
    return buf_begin[min(at, buf_begin.count)..]
}

/**
 * Find a substring in a string range.
 *
 * @param haystack The text searched.
 * @param needle The text looked for, compared without case as ASCII; upstream's needle_end of NULL, to its
 *     terminator, is the whole string.
 * @return The rest of haystack from needle's first occurrence, or null when there's none, as for an empty needle.
 */
im_stristr :: fn(haystack : string, needle : string) -> string? {
    un0 :: im_to_upper(str_char_at(needle, 0))
    for at in 0..<haystack.count {
        if im_to_upper(cast[u8](haystack[at])) == un0 {
            b : usize = 1
            a := at + 1
            loop {
                if im_to_upper(str_char_at(haystack, a)) != im_to_upper(str_char_at(needle, b)) {
                    break
                }
                a += 1
                b += 1
            }
            while b < needle.count
            if b == needle.count {
                return haystack[at..]
            }
        }
    }
    return null
}

/*
 * Trim str by offsetting contents when there's leading data + writing a \0 at the trailing position. We use this in
 * situation where the cost is negligible.
 */
/**
 * Remove leading and trailing blanks from a buffer.
 *
 * @param str A zero-terminated text in a buffer, or one that fills it; upstream's char*, writable here. The text left
 *     starts it, zero-terminated where there's room for the zero.
 */
im_str_trim_blanks :: fn(str : mut u8[]) {
    p : usize = 0
    // Leading blanks
    loop {
        p += 1
    }
    while p < str.count && (str[p] == ' ' || str[p] == '\t')
    p_start :: p
    // Find end of string
    loop {
        p += 1
    }
    while p < str.count && str[p] != 0
    // Trailing blanks
    loop {
        p -= 1
    }
    while p > p_start && p - 1 < str.count && (str[p - 1] == ' ' || str[p - 1] == '\t')
    // Copy memory if we had leading blanks
    len :: p - p_start
    if p_start != 0 {
        for i in 0..<len {
            if p_start + i < str.count && i < str.count {
                str[i] = str[p_start + i]
            }
        }
    }
    // Zero terminate
    if len < str.count {
        str[len] = 0
    }
}

/**
 * Find first non-blank character.
 *
 * @return The rest of str from its first byte that isn't a space or a tab; the empty rest at its end when there's
 *     none.
 */
im_str_skip_blank :: fn(str : string) -> string {
    for c, i in str {
        if c != ' ' && c != '\t' {
            return str[i..]
        }
    }
    return str[str.count..]
}

/*
 * ImFormatString and ImFormatStringV aren't ported: Hemera's format strings and std's text_buffer.append_format do
 * what they do (README, Writing the Code).
 */

/*
 * FIXME: Should rework API toward allowing multiple in-flight temp buffers (easier and safer for caller)
 * by making the caller acquire a temp buffer token, with either explicit or destructor release, e.g.
 *  ImGuiTempBufferToken token;
 *  ImFormatStringToTempBuffer(token, ...);
 */
/**
 * ImFormatStringToTempBuffer and ImFormatStringToTempBufferV: format text into g.temp_buffer. Upstream gives its
 * start and end through out parameters; a string here, both at once.
 *
 * @param format_string A format string in Hemera's syntax (docs/format_strings.md). "%" with a string value isn't
 *     formatted, as upstream skips formatting for "%s": the value is given back as it is. Upstream's other shortcut,
 *     "%.*s", has no counterpart, as a precision is written in the format.
 * @param args The values.
 * @return The text: in g.temp_buffer, good until the next call, cut short where the buffer is full; or the string
 *     value itself, for "%".
 */
im_format_string_to_temp_buffer :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) -> string {
    if format_string == "%" && args.count == 1 && args[0].type == string {
        // Skip formatting when using "%s"
        return cast[ptr[string]](args[0].data)^
    }
    buf := text_buffer.make(g.temp_buffer)
    // Upstream's ImFormatStringV leaves room for a terminator, which a string doesn't need
    text_buffer.append_format(&buf, format_string, args)
    // The text, as the buffer's own memory rather than through the local text buffer
    return string_of_bytes(g.temp_buffer[0..<min(buf.count, g.temp_buffer.count)])
}

// Upstream's static: static const ImU32 GCrc32LookupTable[256] =

/*
 * Known size hash
 * It is ok to call ImHashData on a string with known length but the ### operator won't be supported.
 * FIXME-OPT: Replace with e.g. FNV1a hash? CRC32 pretty much randomly access 1KB. Need to do proper measurements.
 */
/**
 * ImHashData: bytes of known length, mixed into a seed; "###" isn't special.
 *
 * @param data The bytes.
 * @param seed The ID they're inside of, 0 for none.
 * @return The ID.
 */
im_hash_data :: fn(data : u8[], seed : ImGuiID) -> ImGuiID {
    crc := ~seed
    for byte in data {
        crc = crc32_step(crc, byte)
    }
    return ~crc
}

/*
 * Zero-terminated string hash, with support for ### to reset back to seed value.
 * e.g. "label###id" outputs the same hash as "id" (and "label" is generally displayed by the UI functions)
 * FIXME-OPT: Replace with e.g. FNV1a hash? CRC32 pretty much randomly access 1KB. Need to do proper measurements.
 */
/**
 * ImHashStr: a label mixed into a seed; "###" restarts from the seed, so "Label###id" and "Other###id" are one ID.
 *
 * @param label The label, UTF-8; a Hemera string knows its length, so upstream's zero-terminated form isn't needed.
 * @param seed The ID it's inside of, 0 for none.
 * @return The ID.
 */
im_hash_str :: fn(label : string, seed : ImGuiID) -> ImGuiID {
    text :: string_bytes(label)
    start :: ~seed
    crc := start
    at := cast[usize](0)
    loop {
        c :: text[at]
        at += 1
        if c == '#' && at + 1 < text.count && text[at] == '#' && text[at + 1] == '#' {
            crc = start
            at += 2
            continue
        }
        crc = crc32_step(crc, c)
    }
    while at < text.count
    return ~crc
}

/*
 * Skip to the "###" marker if any. We don't skip past to match the behavior of GetID()
 * FIXME-OPT: This is not designed to be optimal. Use with care.
 */
/**
 * ImHashSkipUncontributingPrefix: what of a label goes into its ID.
 *
 * @return The rest of label after its last "###", or all of it when it has none.
 */
im_hash_skip_uncontributing_prefix :: fn(label : string) -> string {
    result : usize = 0
    for c, i in label {
        if c == '#' && str_char_at(label, i + 1) == '#' && str_char_at(label, i + 2) == '#' {
            result = i + 3
        }
    }
    return label[min(result, label.count)..]
}

/** GCrc32LookupTable: CRC32c, as SSE 4.2's crc32 instructions compute it, so IDs match upstream's. */
GCrc32LookupTable :: u32.[
    0x00000000, 0xF26B8303, 0xE13B70F7, 0x1350F3F4, 0xC79A971F, 0x35F1141C, 0x26A1E7E8, 0xD4CA64EB,
    0x8AD958CF, 0x78B2DBCC, 0x6BE22838, 0x9989AB3B, 0x4D43CFD0, 0xBF284CD3, 0xAC78BF27, 0x5E133C24,
    0x105EC76F, 0xE235446C, 0xF165B798, 0x030E349B, 0xD7C45070, 0x25AFD373, 0x36FF2087, 0xC494A384,
    0x9A879FA0, 0x68EC1CA3, 0x7BBCEF57, 0x89D76C54, 0x5D1D08BF, 0xAF768BBC, 0xBC267848, 0x4E4DFB4B,
    0x20BD8EDE, 0xD2D60DDD, 0xC186FE29, 0x33ED7D2A, 0xE72719C1, 0x154C9AC2, 0x061C6936, 0xF477EA35,
    0xAA64D611, 0x580F5512, 0x4B5FA6E6, 0xB93425E5, 0x6DFE410E, 0x9F95C20D, 0x8CC531F9, 0x7EAEB2FA,
    0x30E349B1, 0xC288CAB2, 0xD1D83946, 0x23B3BA45, 0xF779DEAE, 0x05125DAD, 0x1642AE59, 0xE4292D5A,
    0xBA3A117E, 0x4851927D, 0x5B016189, 0xA96AE28A, 0x7DA08661, 0x8FCB0562, 0x9C9BF696, 0x6EF07595,
    0x417B1DBC, 0xB3109EBF, 0xA0406D4B, 0x522BEE48, 0x86E18AA3, 0x748A09A0, 0x67DAFA54, 0x95B17957,
    0xCBA24573, 0x39C9C670, 0x2A993584, 0xD8F2B687, 0x0C38D26C, 0xFE53516F, 0xED03A29B, 0x1F682198,
    0x5125DAD3, 0xA34E59D0, 0xB01EAA24, 0x42752927, 0x96BF4DCC, 0x64D4CECF, 0x77843D3B, 0x85EFBE38,
    0xDBFC821C, 0x2997011F, 0x3AC7F2EB, 0xC8AC71E8, 0x1C661503, 0xEE0D9600, 0xFD5D65F4, 0x0F36E6F7,
    0x61C69362, 0x93AD1061, 0x80FDE395, 0x72966096, 0xA65C047D, 0x5437877E, 0x4767748A, 0xB50CF789,
    0xEB1FCBAD, 0x197448AE, 0x0A24BB5A, 0xF84F3859, 0x2C855CB2, 0xDEEEDFB1, 0xCDBE2C45, 0x3FD5AF46,
    0x7198540D, 0x83F3D70E, 0x90A324FA, 0x62C8A7F9, 0xB602C312, 0x44694011, 0x5739B3E5, 0xA55230E6,
    0xFB410CC2, 0x092A8FC1, 0x1A7A7C35, 0xE811FF36, 0x3CDB9BDD, 0xCEB018DE, 0xDDE0EB2A, 0x2F8B6829,
    0x82F63B78, 0x709DB87B, 0x63CD4B8F, 0x91A6C88C, 0x456CAC67, 0xB7072F64, 0xA457DC90, 0x563C5F93,
    0x082F63B7, 0xFA44E0B4, 0xE9141340, 0x1B7F9043, 0xCFB5F4A8, 0x3DDE77AB, 0x2E8E845F, 0xDCE5075C,
    0x92A8FC17, 0x60C37F14, 0x73938CE0, 0x81F80FE3, 0x55326B08, 0xA759E80B, 0xB4091BFF, 0x466298FC,
    0x1871A4D8, 0xEA1A27DB, 0xF94AD42F, 0x0B21572C, 0xDFEB33C7, 0x2D80B0C4, 0x3ED04330, 0xCCBBC033,
    0xA24BB5A6, 0x502036A5, 0x4370C551, 0xB11B4652, 0x65D122B9, 0x97BAA1BA, 0x84EA524E, 0x7681D14D,
    0x2892ED69, 0xDAF96E6A, 0xC9A99D9E, 0x3BC21E9D, 0xEF087A76, 0x1D63F975, 0x0E330A81, 0xFC588982,
    0xB21572C9, 0x407EF1CA, 0x532E023E, 0xA145813D, 0x758FE5D6, 0x87E466D5, 0x94B49521, 0x66DF1622,
    0x38CC2A06, 0xCAA7A905, 0xD9F75AF1, 0x2B9CD9F2, 0xFF56BD19, 0x0D3D3E1A, 0x1E6DCDEE, 0xEC064EED,
    0xC38D26C4, 0x31E6A5C7, 0x22B65633, 0xD0DDD530, 0x0417B1DB, 0xF67C32D8, 0xE52CC12C, 0x1747422F,
    0x49547E0B, 0xBB3FFD08, 0xA86F0EFC, 0x5A048DFF, 0x8ECEE914, 0x7CA56A17, 0x6FF599E3, 0x9D9E1AE0,
    0xD3D3E1AB, 0x21B862A8, 0x32E8915C, 0xC083125F, 0x144976B4, 0xE622F5B7, 0xF5720643, 0x07198540,
    0x590AB964, 0xAB613A67, 0xB831C993, 0x4A5A4A90, 0x9E902E7B, 0x6CFBAD78, 0x7FAB5E8C, 0x8DC0DD8F,
    0xE330A81A, 0x115B2B19, 0x020BD8ED, 0xF0605BEE, 0x24AA3F05, 0xD6C1BC06, 0xC5914FF2, 0x37FACCF1,
    0x69E9F0D5, 0x9B8273D6, 0x88D28022, 0x7AB90321, 0xAE7367CA, 0x5C18E4C9, 0x4F48173D, 0xBD23943E,
    0xF36E6F75, 0x0105EC76, 0x12551F82, 0xE03E9C81, 0x34F4F86A, 0xC69F7B69, 0xD5CF889D, 0x27A40B9E,
    0x79B737BA, 0x8BDCB4B9, 0x988C474D, 0x6AE7C44E, 0xBE2DA0A5, 0x4C4623A6, 0x5F16D052, 0xAD7D5351
]

/** One byte into a running CRC. */
crc32_step :: fn(crc : u32, byte : u8) -> u32 {
    // Upstream's (crc & 0xFF) ^ c: two values at most 255 give one at most 255
    return (crc >> 8) ~ GCrc32LookupTable[(crc & 0xFF) ~ cast[u32](byte)]
}

/** ImHashData over an int's four bytes, as GetID(int) and PushID(int) hash, little-endian as upstream's targets are. */
hash_int :: fn(n : i32, seed : ImGuiID) -> ImGuiID {
    bits :: bit_cast[u32](n)
    bytes :: u8.[
        cast[u8](bits & 0xFF),
        cast[u8]((bits >> 8) & 0xFF),
        cast[u8]((bits >> 16) & 0xFF),
        cast[u8](bits >> 24)
    ]
    return im_hash_data(bytes, seed)
}
