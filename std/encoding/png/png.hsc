package png

import runtime from "base:runtime"
import binary from "std:encoding/binary"
import zlib from "std:encoding/zlib"
import hashing from "std:hashing"

/** What every PNG starts with. */
SIGNATURE :: u8.[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]

/** A picture. */
Image :: struct {
    /** In pixels, at least 1 each. */
    width : usize,
    height : usize,
    /**
     * Four bytes a pixel: red, green, blue, and alpha, 0 for one that isn't seen and 255 for one nothing's seen
     * through, which the others aren't multiplied by. From the left, the top row first.
     */
    pixels : u8[..],
}

/** Free an image decode gave, or one with pixels of the caller's own from the same allocator. */
free_image :: fn(image : ptr[mut Image]) {
    runtime.array_free(&image.pixels)
    image.width = 0
    image.height = 0
}

/** Why bytes couldn't be read as a picture. */
DecodeError :: enum {
    /** They aren't a PNG's. */
    NotPng,
    /** They end too soon. */
    Truncated,
    /** They say what can't be, or a checksum isn't right. */
    Damaged,
    /** It has a chunk that can't be skipped and isn't known. */
    Unsupported,
    /** It has more pixels than was allowed. */
    TooLarge,
}

/** A row's byte, or 0 for one that's off its start. */
left_of :: fn(row : u8[], at : usize, step : usize) -> i32 {
    if at < step {
        return 0
    }
    from :: at - step
    return if from < row.count { cast[i32](row[from]) } else { 0 }
}

/** PNG's guess at a byte from those to its left, above it, and above that to its left: the nearest to a + b - c. */
paeth :: fn(a : i32, b : i32, c : i32) -> i32 {
    guess :: a + b - c
    from_a :: if guess > a { guess - a } else { a - guess }
    from_b :: if guess > b { guess - b } else { b - guess }
    from_c :: if guess > c { guess - c } else { c - guess }
    if from_a <= from_b && from_a <= from_c {
        return a
    }
    return if from_b <= from_c { b } else { c }
}

/** What a filter, 0 to 4, guesses a byte of a row is from those before it. */
guess_of :: fn(filter : u8, row : u8[], above : u8[], at : usize, step : usize) -> i32 {
    up :: left_of(above, at, 0)
    return match filter {
        case 1 => left_of(row, at, step)
        case 2 => up
        case 3 => (left_of(row, at, step) + up) / 2
        case 4 => paeth(left_of(row, at, step), up, left_of(above, at, step))
        case _ => 0
    }
}

// ---- Writing

/** Add a number, its highest byte first. */
add_u32 :: fn(into : ptr[mut u8[..]], value : u32) {
    for shift in u32.[24, 16, 8, 0] {
        runtime.array_add(into, cast[u8]((value >> shift) & 0xff))
    }
}

/** Add a chunk, its name four characters. */
add_chunk :: fn(into : ptr[mut u8[..]], name : string, data : u8[]) {
    add_u32(into, cast[u32](data.count))
    for byte in string_bytes(name) {
        runtime.array_add(into, byte)
    }
    runtime.array_reserve(into, into.count + data.count + 4)
    for byte in data {
        runtime.array_add(into, byte)
    }
    add_u32(into, hashing.crc32(data, hashing.crc32(string_bytes(name))))
}

/**
 * Write a picture as a PNG, with no alpha if nothing can be seen through.
 *
 * @param into Where the file's bytes are added, after what's there.
 * @param pixels The pixels, as Image.pixels are.
 * @param width How many pixels across: 1 to 2^24.
 * @param height How many down: 1 to 2^24.
 * @return Whether it was: not, with nothing added, when a size isn't one of those or pixels.count isn't
 *     width * height * 4.
 */
encode :: fn(into : ptr[mut u8[..]], pixels : u8[], width : usize, height : usize) -> bool {
    limit :: cast[usize](1) << 24
    if width == 0 || height == 0 || width > limit || height > limit || pixels.count != width * height * 4 {
        return false
    }
    opaque := true
    for byte, i in pixels {
        if i % 4 == 3 && byte != 255 {
            opaque = false
        }
    }
    for byte in SIGNATURE {
        runtime.array_add(into, byte)
    }
    header : u8[13]
    binary.write_if_fits(header, 0, cast[u32be](width))
    binary.write_if_fits(header, 4, cast[u32be](height))
    header[8] = 8
    header[9] = if opaque { 2 } else { 6 }
    add_chunk(into, "IHDR", header)
    step : usize = if opaque { 3 } else { 4 }
    raw : u8[..]
    defer runtime.array_free(&raw)
    runtime.array_reserve(&raw, height * (width * step + 1))
    row : u8[..]
    defer runtime.array_free(&row)
    above : u8[..]
    defer runtime.array_free(&above)
    runtime.array_resize(&above, width * step)
    for y in 0..<height {
        runtime.array_reset(&row)
        from :: y * width * 4
        for i in from..<from + width * 4 {
            if i < pixels.count && (!opaque || i % 4 != 3) {
                runtime.array_add(&row, pixels[i])
            }
        }
        // The filter that leaves the least, taking what it leaves as signed, as PNG's authors suggest
        best : u8 = 0
        least : u64 = 0
        for filter in u8.[0, 1, 2, 3, 4] {
            total : u64 = 0
            for byte, i in row {
                left :: cast[u64]((cast[i32](byte) - guess_of(filter, row, above, i, step)) & 0xff)
                total += if left < 128 { left } else { 256 - left }
            }
            if filter == 0 || total < least {
                best = filter
                least = total
            }
        }
        runtime.array_add(&raw, best)
        for byte, i in row {
            runtime.array_add(&raw, cast[u8]((cast[i32](byte) - guess_of(best, row, above, i, step)) & 0xff))
        }
        swapped :: above
        above = row
        row = swapped
    }
    packed : u8[..]
    defer runtime.array_free(&packed)
    zlib.compress(raw, &packed)
    add_chunk(into, "IDAT", packed)
    add_chunk(into, "IEND", u8.[])
    return true
}

// ---- Reading

/** How a file's pixels are. */
Header :: struct {
    width : usize,
    height : usize,
    /** Bits a sample: 1, 2, 4, 8 or 16. */
    depth : usize,
    /** 0 grey, 2 colour, 3 of the palette, 4 grey and alpha, 6 colour and alpha. */
    kind : u8,
    /** Samples a pixel. */
    samples : usize,
    /** Whether its pixels are in seven passes (PASSES), rather than one. */
    interlaced : bool,
}

/** One of the pictures a file's pixels are in, every so many pixels of the whole. */
Pass :: struct {
    /** The first pixel's place. */
    x : usize,
    y : usize,
    /** How far apart they are, 1 or more. */
    across : usize,
    down : usize,
}

/** An interlaced file's passes, in order: Adam7. */
PASSES :: Pass.[
    .{x = 0, y = 0, across = 8, down = 8},
    .{x = 4, y = 0, across = 8, down = 8},
    .{x = 0, y = 4, across = 4, down = 8},
    .{x = 2, y = 0, across = 4, down = 4},
    .{x = 0, y = 2, across = 2, down = 4},
    .{x = 1, y = 0, across = 2, down = 2},
    .{x = 0, y = 1, across = 1, down = 2}
]

/** The one pass of a file that isn't interlaced. */
WHOLE :: Pass.[.{x = 0, y = 0, across = 1, down = 1}]

/** How many pixels a pass has of size, from first on, each apart from the last. */
pass_size :: fn(size : usize, first : usize, apart : usize) -> usize {
    return if size <= first { 0 } else { (size - first + max(apart, 1) - 1) / max(apart, 1) }
}

/** The bytes of a row of a file's pixels, width of them, without its filter. */
row_bytes :: fn(header : ptr[Header], width : usize) -> usize {
    return (width * header.samples * header.depth + 7) / 8
}

/** What gives a file's pixels their colours. */
Colours :: struct {
    /** The palette, and how many it has. */
    palette : u8[768],
    count : usize,
    /** The palette's alphas. */
    alphas : u8[256],
    /** Whether one colour, or grey, can't be seen, and its samples. */
    has_clear : bool,
    clear : u32[3],
}

/** Read an IHDR's data. */
read_header :: fn(data : u8[], max_pixels : usize) -> Result[Header, DecodeError] {
    if data.count != 13 {
        return .Error(.Damaged)
    }
    header := Header.{
        width = cast[usize](binary.read_or_zero[u32be](data, 0)),
        height = cast[usize](binary.read_or_zero[u32be](data, 4)),
        depth = cast[usize](data[8]),
        kind = data[9],
    }
    if header.width == 0 || header.height == 0 || header.width > 0x7fff_ffff || header.height > 0x7fff_ffff {
        return .Error(.Damaged)
    }
    deep :: header.depth == 8 || header.depth == 16
    shallow :: header.depth == 1 || header.depth == 2 || header.depth == 4
    right :: match header.kind {
        case 0 => deep || shallow
        case 2 => deep
        case 3 => header.depth == 8 || shallow
        case 4 => deep
        case 6 => deep
        case _ => false
    }
    if !right || data[10] != 0 || data[11] != 0 || data[12] > 1 {
        return .Error(.Damaged)
    }
    if header.width > max_pixels / header.height {
        return .Error(.TooLarge)
    }
    header.samples = samples_of(header.kind)
    header.interlaced = data[12] == 1
    return .Ok(header)
}

/** How many samples a pixel of a kind has. */
samples_of :: fn(kind : u8) -> usize {
    return match kind {
        case 2 => 3
        case 4 => 2
        case 6 => 4
        case _ => 1
    }
}

/** A sample of a row, as it's written. */
sample_at :: fn(row : u8[], index : usize, depth : usize) -> u32 {
    if depth == 16 {
        return cast[u32](binary.read_or_zero[u16be](row, index * 2))
    }
    bit :: index * depth
    byte :: bit / 8
    if byte >= row.count {
        return 0
    }
    shift :: 8 - depth - bit % 8
    return (cast[u32](row[byte]) >> cast[u32](shift)) & ((cast[u32](1) << cast[u32](depth)) - 1)
}

/** A sample as a byte: of more bits, the highest; of fewer, spread from 0 to 255. */
as_byte :: fn(sample : u32, depth : usize) -> u8 {
    return match depth {
        case 16 => cast[u8]((sample >> 8) & 0xff)
        case 8 => cast[u8](sample & 0xff)
        case 4 => cast[u8]((sample * 17) & 0xff)
        case 2 => cast[u8]((sample * 85) & 0xff)
        case _ => cast[u8]((sample * 255) & 0xff)
    }
}

/**
 * Put a pass's row of pixels where they go.
 *
 * @param into All of the picture's bytes, as Image.pixels.
 * @param row The row's bytes, unfiltered.
 * @param width How many pixels it has.
 * @param from Where the first goes, in pixels from the picture's first.
 * @param apart How far apart they go.
 */
put_row :: fn(
    into : mut u8[],
    row : u8[],
    header : ptr[Header],
    colours : ptr[Colours],
    width : usize,
    from : usize,
    apart : usize
) -> DecodeError? {
    for x in 0..<width {
        samples : u32[4]
        for &sample, i in samples {
            if i < header.samples {
                sample^ = sample_at(row, x * header.samples + i, header.depth)
            }
        }
        pixel : u8[4]
        pixel[3] = 255
        if header.kind == 3 {
            which :: cast[usize](samples[0])
            if which >= colours.count || which >= 256 {
                return DecodeError.Damaged
            }
            for part in 0..<cast[usize](3) {
                pixel[part] = colours.palette[which * 3 + part]
            }
            pixel[3] = colours.alphas[which]
        }
        else {
            colour :: header.kind & 2 != 0
            clear := colours.has_clear
            for part in 0..<cast[usize](3) {
                sample :: if colour { samples[part] } else { samples[0] }
                clear = clear && sample == colours.clear[part]
                pixel[part] = as_byte(sample, header.depth)
            }
            if header.kind & 4 != 0 {
                pixel[3] = as_byte(if colour { samples[3] } else { samples[1] }, header.depth)
            }
            else if clear {
                pixel[3] = 0
            }
        }
        at :: (from + x * apart) * 4
        if at < into.count && at + 4 <= into.count {
            for byte, part in pixel {
                into[at + part] = byte
            }
        }
    }
    return null
}

/** Read a tRNS's data: what of a picture without alpha can be seen through. */
read_clear :: fn(data : u8[], header : ptr[Header], colours : ptr[mut Colours]) -> bool {
    if header.kind == 3 {
        if data.count > colours.count {
            return false
        }
        for alpha, i in data {
            if i < colours.alphas.count {
                colours.alphas[i] = alpha
            }
        }
        return true
    }
    // Kinds with alpha have none, and it can't be known which is right
    if header.kind & 4 != 0 || data.count != header.samples * 2 {
        return false
    }
    colours.has_clear = true
    for &part, i in colours.clear {
        at :: if header.kind == 2 { i * 2 } else { 0 }
        part^ = cast[u32](binary.read_or_zero[u16be](data, at))
    }
    return true
}

/** Whether four bytes are a chunk's name. */
is_named :: fn(bytes : u8[], name : string) -> bool {
    for byte, i in string_bytes(name) {
        if i >= bytes.count || bytes[i] != byte {
            return false
        }
    }
    return true
}

/**
 * Read a PNG.
 *
 * @param bytes The file's.
 * @param max_pixels The most pixels it may have, as a small file can say it's a huge picture: 2^26 unless said, which
 *     take 256 MiB.
 * @return The picture, for free_image, or why it can't be read.
 */
decode :: fn(bytes : u8[], max_pixels : usize = 0x400_0000) -> Result[Image, DecodeError] {
    for byte, i in SIGNATURE {
        if i >= bytes.count || bytes[i] != byte {
            return .Error(.NotPng)
        }
    }
    packed : u8[..]
    defer runtime.array_free(&packed)
    header : Header
    colours : Colours
    for &alpha in colours.alphas {
        alpha^ = 255
    }
    reader := binary.reader(bytes)
    _ = binary.reader_skip(&reader, SIGNATURE.count)
    ended := false
    loop {
        if ended {
            break
        }
        length :: cast[u32](binary.reader_take[u32be](&reader) or_return .Error(.Truncated))
        name :: binary.reader_take_bytes(&reader, 4) or_return .Error(.Truncated)
        if length > 0x7fff_ffff {
            return .Error(.Damaged)
        }
        data :: binary.reader_take_bytes(&reader, cast[usize](length)) or_return .Error(.Truncated)
        checksum :: cast[u32](binary.reader_take[u32be](&reader) or_return .Error(.Truncated))
        if checksum != hashing.crc32(data, hashing.crc32(name)) {
            return .Error(.Damaged)
        }
        if is_named(name, "IHDR") {
            if header.width != 0 {
                return .Error(.Damaged)
            }
            header = read_header(data, max_pixels)?
            continue
        }
        if header.width == 0 {
            return .Error(.Damaged)
        }
        if is_named(name, "IDAT") {
            runtime.array_reserve(&packed, packed.count + data.count)
            for byte in data {
                runtime.array_add(&packed, byte)
            }
        }
        else if is_named(name, "PLTE") {
            if data.count == 0 || data.count > colours.palette.count || data.count % 3 != 0 {
                return .Error(.Damaged)
            }
            for byte, i in data {
                if i < colours.palette.count {
                    colours.palette[i] = byte
                }
            }
            colours.count = data.count / 3
        }
        else if is_named(name, "tRNS") {
            if !read_clear(data, &header, &colours) {
                return .Error(.Damaged)
            }
        }
        else if is_named(name, "IEND") {
            ended = true
        }
        else if name.count > 0 && name[0] & 0x20 == 0 {
            // Its first letter's a capital: one that can't be skipped
            return .Error(.Unsupported)
        }
    }
    passes :: if header.interlaced { PASSES[..] } else { WHOLE[..] }
    total : usize = 0
    for &pass in passes {
        // One with no pixels has no rows, not even their filters
        width :: pass_size(header.width, pass.x, pass.across)
        if width > 0 {
            total += pass_size(header.height, pass.y, pass.down) * (row_bytes(&header, width) + 1)
        }
    }
    raw : u8[..]
    defer runtime.array_free(&raw)
    match zlib.decompress(packed, &raw, total) {
        case Some(error) => return .Error(if error == .Truncated { .Truncated } else { .Damaged })
        case None => {}
    }
    if raw.count != total {
        return .Error(.Truncated)
    }
    image := Image.{width = header.width, height = header.height}
    runtime.array_resize(&image.pixels, header.width * header.height * 4)
    step :: if header.samples * header.depth < 8 { cast[usize](1) } else { header.samples * header.depth / 8 }
    row : u8[..]
    defer runtime.array_free(&row)
    above : u8[..]
    defer runtime.array_free(&above)
    start : usize = 0
    for &pass in passes {
        width :: pass_size(header.width, pass.x, pass.across)
        if width == 0 {
            continue
        }
        line :: row_bytes(&header, width)
        // Each pass starts as if there were a row of zeros above it
        runtime.array_reset(&above)
        runtime.array_resize(&above, line)
        for y in 0..<pass_size(header.height, pass.y, pass.down) {
            filter :: if start < raw.count { raw[start] } else { 5 }
            if filter > 4 {
                free_image(&image)
                return .Error(.Damaged)
            }
            runtime.array_reset(&row)
            for i in 0..<line {
                at :: start + 1 + i
                if at < raw.count {
                    left :: raw[at]
                    byte :: cast[u8]((cast[i32](left) + guess_of(filter, row, above, i, step)) & 0xff)
                    runtime.array_add(&row, byte)
                }
            }
            from :: (pass.y + y * pass.down) * header.width + pass.x
            match put_row(image.pixels, row, &header, &colours, width, from, pass.across) {
                case Some(error) => {
                    free_image(&image)
                    return .Error(error)
                }
                case None => {}
            }
            start += line + 1
            swapped :: above
            above = row
            row = swapped
        }
    }
    return .Ok(image)
}
