/*
 * std:encoding/png and std:encoding/zlib: files of every colour type and depth that Python's zlib packed
 * (make_cases.py), what's damaged, cut short or too large, and anything written read back.
 */

package png_test

import runtime from "base:runtime"
import png from "std:encoding/png"
import zlib from "std:encoding/zlib"
import testing from "std:testing"

/** A file, and what it's a picture of. */
Case :: struct {
    name   : string,
    png    : u8[],
    rgba   : u8[],
    width  : usize,
    height : usize,
}

/** Whether two views have the same bytes. */
same :: fn(a : u8[], b : u8[]) -> bool {
    if a.count != b.count {
        return false
    }
    for byte, i in a {
        if i >= b.count || b[i] != byte {
            return false
        }
    }
    return true
}

/** Expect bytes not to be read, for a reason. */
expect_error :: fn(
    t : ptr[mut testing.T],
    bytes : u8[],
    error : png.DecodeError,
    why : string,
    location := #caller_location
) {
    match png.decode(bytes) {
        case Ok(image) => {
            made := image
            png.free_image(&made)
            testing.fail(t, why, location)
        }
        case Error(found) => testing.expect_eq(t, found, error, why, location)
    }
}

reads_every_kind #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for each in CASES {
        match png.decode(each.png) {
            case Ok(made) => {
                image := made
                testing.expect_eq(t, image.width, each.width, each.name)
                testing.expect_eq(t, image.height, each.height, each.name)
                testing.expect(t, same(image.pixels, each.rgba), each.name)
                png.free_image(&image)
            }
            case Error(error) => {
                testing.note(t, "%: %", each.name, error)
                testing.fail(t, "it reads")
            }
        }
    }
    return .Ok
}

writes_what_it_reads #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for each in CASES {
        file : u8[..]
        defer runtime.array_free(&file)
        testing.expect(t, png.encode(&file, each.rgba, each.width, each.height), each.name)
        image := testing.require_ok(t, png.decode(file), each.name)?
        testing.expect(t, same(image.pixels, each.rgba), each.name)
        png.free_image(&image)
    }
    file : u8[..]
    testing.expect(t, !png.encode(&file, u8.[1, 2, 3, 4], 1, 2), "too few pixels")
    testing.expect(t, !png.encode(&file, u8.[], 0, 5), "none")
    testing.expect_eq(t, file.count, 0, "with nothing added")
    return .Ok
}

/** Drawn pictures are small: a megabyte of a few rectangles. */
repeats_take_little #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    pixels : u8[..]
    defer runtime.array_free(&pixels)
    for i in 0..<cast[usize](512 * 512) {
        lit :: (i / 512 / 64 + i % 512 / 64) % 2 == 0
        for each in 0..<3 {
            runtime.array_add(&pixels, if lit { 200 } else { 30 })
        }
        runtime.array_add(&pixels, 255)
    }
    file : u8[..]
    defer runtime.array_free(&file)
    testing.expect(t, png.encode(&file, pixels, 512, 512), "it's written")
    testing.expect(t, file.count < 8000, "small")
    image := testing.require_ok(t, png.decode(file), "and read")?
    testing.expect(t, same(image.pixels, pixels), "the same")
    png.free_image(&image)
    return .Ok
}

damage_is_found #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_error(t, u8.[], .NotPng, "nothing")
    expect_error(t, string_bytes("GIF89a.........."), .NotPng, "another kind")
    file : u8[..]
    defer runtime.array_free(&file)
    for each in cast[usize](0)..<KIND6_DEPTH8_PNG.count {
        expect_error(t, KIND6_DEPTH8_PNG[0..<each], if each < 8 { .NotPng } else { .Truncated }, "cut short")
        // Every byte but the signature's is checked by a checksum, or is one, or a length
        runtime.array_reset(&file)
        for byte in KIND6_DEPTH8_PNG {
            runtime.array_add(&file, byte)
        }
        if each < file.count {
            file[each] = file[each] ~ 0x10
        }
        match png.decode(file) {
            case Ok(image) => {
                made := image
                png.free_image(&made)
                testing.fail(t, "a changed byte is found")
            }
            case Error => {}
        }
    }
    match png.decode(CODES_PNG, 60 * 50 - 1) {
        case Ok => testing.fail(t, "it's too large")
        case Error(error) => testing.expect_eq(t, error, .TooLarge, "a pixel too many")
    }
    image := testing.require_ok(t, png.decode(CODES_PNG, 60 * 50), "as many as may be")?
    png.free_image(&image)
    return .Ok
}

unpacks_no_more_than_the_limit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    zeroes : u8[..]
    defer runtime.array_free(&zeroes)
    runtime.array_resize(&zeroes, 100000)
    packed : u8[..]
    defer runtime.array_free(&packed)
    zlib.compress(zeroes, &packed)
    out : u8[..]
    defer runtime.array_free(&out)
    runtime.array_add(&out, 9)
    testing.expect(t, zlib.decompress(packed, &out, 99999) == zlib.DecodeError.TooLong, "one too few")
    testing.expect(t, out.count <= 100000, "it stops there")
    runtime.array_reset(&out)
    runtime.array_add(&out, 9)
    testing.expect(t, zlib.decompress(packed, &out, 100000) == null, "just enough")
    testing.expect_eq(t, out.count, 100001, "after what was there")
    // A repeat of what was there before isn't one: 78 01, a fixed block, a match of 3 from 1 back
    testing.expect(
        t,
        zlib.decompress(u8.[0x78, 0x01, 0x03, 0x02, 0x00, 0, 0, 0, 0], &out, 100) == zlib.DecodeError.Invalid,
        "nor can it start with one"
    )
    return .Ok
}

anything_reads_back #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    data : u8[..]
    defer runtime.array_free(&data)
    // Runs of few values, for repeats of every length and distance, and of any
    count :: cast[usize](testing.draw_below(source, 400))
    for each in 0..<count {
        value :: testing.draw[u8](source)
        length :: testing.draw_below(source, 300)
        few :: testing.draw_below(source, 4)
        for i in 0..<length {
            runtime.array_add(&data, if few > 0 { value & 3 } else { value + cast[u8](i & 0xff) * 7 })
        }
    }
    packed : u8[..]
    defer runtime.array_free(&packed)
    zlib.compress(data, &packed)
    out : u8[..]
    defer runtime.array_free(&out)
    testing.expect(t, zlib.decompress(packed, &out, data.count) == null, "it's read")
    testing.expect(t, same(out, data), "the same")
    return .Ok
}

anything_can_be_read #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    data : u8[..]
    defer runtime.array_free(&data)
    runtime.array_add(&data, 0x78)
    runtime.array_add(&data, 0x01)
    for each in 0..<testing.draw_below(source, 200) {
        runtime.array_add(&data, testing.draw[u8](source))
    }
    out : u8[..]
    defer runtime.array_free(&out)
    _ = zlib.decompress(data, &out, 5000)
    testing.expect(t, out.count <= 5000, "never past the limit")
    return .Ok
}
