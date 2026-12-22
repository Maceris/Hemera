package kdl

import runtime from "base:runtime"
import hex from "std:encoding/hex"
import math from "std:math"
import strings from "std:strings"

/**
 * Give the number one of KDL's keywords stands for.
 *
 * @param word The keyword, its # included.
 * @return Infinity for #inf, its negative for #-inf and a NaN for #nan; null for anything else.
 */
keyword_number :: fn(word : string) -> f64? {
    if strings.equal(word, "#inf") {
        return math.infinity_64()
    }
    if strings.equal(word, "#-inf") {
        return -math.infinity_64()
    }
    if strings.equal(word, "#nan") {
        return math.nan_64()
    }
    return null
}

/**
 * Read a number: decimal, with a fraction and an exponent or without, or 0x, 0o or 0b and digits in 16, 8 or 2.
 *
 * @param parser The parser, at a digit or a sign and a digit, left after the number.
 * @param value Where it goes, its text a copy without any + before it and any _.
 * @return Whether it was read, and what follows couldn't be more of it.
 */
read_number :: fn(parser : ptr[mut Parser], value : ptr[mut Value]) -> bool {
    start :: parser.at
    runtime.array_reset(parser.scratch)
    if next_is(parser, '-') && !take_byte(parser) {
        return false
    }
    if next_is(parser, '+') {
        parser.at += 1
    }
    radix : u64 = 10
    if next_are(parser, '0', 'x') {
        radix = 16
    }
    else if next_are(parser, '0', 'o') {
        radix = 8
    }
    else if next_are(parser, '0', 'b') {
        radix = 2
    }
    if radix != 10 {
        if !take_byte(parser) || !take_byte(parser) || !take_digits(parser, radix, start) {
            return false
        }
    }
    else {
        if !take_digits(parser, 10, start) {
            return false
        }
        if next_is(parser, '.') && (!take_byte(parser) || !take_digits(parser, 10, start)) {
            return false
        }
        if next_is(parser, 'e') || next_is(parser, 'E') {
            if !take_byte(parser) {
                return false
            }
            if (next_is(parser, '+') || next_is(parser, '-')) && !take_byte(parser) {
                return false
            }
            if !take_digits(parser, 10, start) {
                return false
            }
        }
    }
    end :: parser.at
    if !skip_identifier(parser) {
        return false
    }
    if parser.at > end {
        return fail(parser, .InvalidNumber, start)
    }
    value.kind = .Number
    if !copy_out(parser, parser.scratch^, &value.text) {
        return false
    }
    value.number = nearest_64(value.text)
    return true
}

/**
 * Add the next byte to the parser's scratch, and step past it.
 *
 * @param parser The parser, at an ASCII character.
 * @return Whether there was the memory.
 */
take_byte :: fn(parser : ptr[mut Parser]) -> bool {
    if runtime.array_try_add(parser.scratch, byte_at(parser.text, parser.at)) != null {
        return fail(parser, .OutOfMemory, 0)
    }
    parser.at += 1
    return true
}

/**
 * Add digits to the parser's scratch, and step past them and any _ after the first.
 *
 * @param parser The parser, left at the first byte that's neither.
 * @param radix What the digits are in: 2, 8, 10 or 16.
 * @param start Where the number starts, for InvalidNumber.
 * @return Whether a digit came first, and there was the memory.
 */
take_digits :: fn(parser : ptr[mut Parser], radix : u64, start : usize) -> bool {
    taken := false
    loop {
        byte :: byte_at(parser.text, parser.at)
        if cast[u64](hex.digit_value(byte) or_else 16) < radix {
            if !take_byte(parser) {
                return false
            }
            taken = true
        }
        else if !taken {
            return fail(parser, .InvalidNumber, start)
        }
        else if byte == cast[u8]('_') {
            parser.at += 1
        }
        else {
            return true
        }
    }
}

/**
 * Give the f64 nearest a number.
 *
 * @param text The number, as Value.text holds one read from digits.
 * @return The nearest f64, ties to even: ±infinity past the largest, ±0 below the least subnormal's half.
 */
nearest_64 :: fn(text : string) -> f64 {
    negative, radix, digits :: split_number(text)
    if radix == 10 {
        // What parse_64 reads has every decimal number KDL does
        return math.parse_64(text) or_else 0.0
    }
    bits : u64 : if radix == 16 { 4 } else if radix == 8 { 3 } else { 1 }
    // The first 61 bits or more, then how many digits' bits are past them, and whether any of those is set
    leading : u64 = 0
    shift : u64 = 0
    more := false
    for byte in string_bytes(digits) {
        digit :: cast[u64](hex.digit_value(byte) or_else 0)
        if (leading >> (64 - bits)) == 0 && shift == 0 {
            leading = (leading << bits) | digit
        }
        else {
            shift += bits
            more = more || digit != 0
        }
    }
    // The bits past an f64's 53 decide how it's rounded, once, so any more that are set are kept as the lowest
    result := cast[f64](leading | (if more { cast[u64](1) } else { cast[u64](0) }))
    if shift > 1023 {
        result = math.infinity_64()
    }
    else {
        result *= bit_cast[f64]((shift + 1023) << 52)
    }
    return if negative { -result } else { result }
}
